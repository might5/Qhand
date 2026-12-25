//! 局域网直连：两台设备在同一个网段里时不经过服务器、也不经过中转，直接连起来。
//!
//! 发现（谁在网段里、在哪个地址）见 [`crate::discover`]；这里只管连上之后的会话：
//!
//! 1. 被控端用 [`LanHost`] 在局域网里开一个 QUIC 端口（证书每次启动临时生成，见 [`crate::direct::tls`]）；
//! 2. 控制端 [`dial`] 连过去，开一条引导流（[`LanLink::boot`]）：只有一条流、装的是端到端握手的第一条消息
//!    （[`crate::secure::initiate`]）和本端选的会话 ID；
//! 3. 被控端把它包成 [`Incoming`] 交给平台的 `session`（`crate::host::serve`），之后和中转上的会话完全一样：
//!    让不让这个控制端进来由平台的 [`Gate`](crate::secure::Gate) 决定（配对码、配对过的控制端）；
//! 4. 控制端 [`crate::controller::ControllerService::connect_lan`] 在连接上做完握手、开好通道。
//!
//! 和直连（[`crate::direct`]）的区别：直连是"中转之外再加一条路"，候选地址经服务器交换、TLS 只认交换来的那个指纹；
//! 这里没有服务器，地址来自发现或用户手输，两端的身份由**同一套端到端握手**确认（静态密钥 + 配对码），
//! 所以 TLS 证书不做固定（[`client_config`]，谁出示都接受，照样校验握手签名）：真正的身份核对在 TLS 之上那一层。
//! 会话数据和中转一样是端到端加密的，中间人既看不到内容也冒充不了任何一边。
//!
//! 没有控制码：局域网上没有服务器发号，配对用被控端托盘里的配对码（[`Incoming::code`] 是 0）。

use std::collections::HashMap;
use std::future::Future;
use std::net::{Ipv4Addr, SocketAddr};
use std::pin::Pin;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use qhand_proto::discovery::LAN_ALPN;
use qhand_proto::session::ByeReason;
use qhand_proto::signal::Peer;
use anyhow::{Context, Result, bail};
use quinn::crypto::rustls::{QuicClientConfig, QuicServerConfig};
use quinn::{
    ClientConfig, Connection, Endpoint, EndpointConfig, RecvStream, SendStream, ServerConfig,
};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::CryptoProvider;
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use tokio::sync::watch;
use tracing::debug;

use crate::direct::tls::{self, Cert};
use crate::host::Incoming;
use crate::lanes::Router;
use crate::tasks::OwnedTask;

/// 连局域网设备最多等这么久（同网段，通常几毫秒）
const DIAL_TIMEOUT: Duration = Duration::from_secs(10);
/// 被控端等控制端把引导流送完最多这么久（连上之后什么事都不做的连接会被丢掉）
const BOOT_TIMEOUT: Duration = Duration::from_secs(10);
/// 引导流里最多这么多字节（端到端握手的第一条消息远小于这个数）
const BOOT_MAX: usize = 4096;

/// 引导流的内容：会话 ID（`u64` 小端）、第一条消息的长度（`u32` 小端）、第一条消息
const BOOT_HEAD: usize = 12;

/// 一个新控制端连进来了：交给平台的 `session`（和 `crate::host::run` 的 `session` 一样）
pub type Session = Arc<dyn Fn(Incoming) -> BoxFuture + Send + Sync>;

type BoxFuture = Pin<Box<dyn Future<Output = ()> + Send>>;

/// 控制端连上了的一台局域网设备
pub struct LanLink {
    conn: Connection,
    router: Arc<Router>,
    boot: SendStream,
    /// endpoint 和通道分派的任务要活到会话结束（丢掉它们连接就断了）
    _endpoint: Endpoint,
    _router: OwnedTask<()>,
}

impl LanLink {
    /// 连上之后的两端、这条连接上的通道分派（被控端开的流从这里来）
    pub fn conn(&self) -> &Connection {
        &self.conn
    }

    pub fn router(&self) -> &Arc<Router> {
        &self.router
    }

    /// 会话要一直活着的东西（见 [`Keep`]）：连接本身、endpoint、通道分派
    pub fn into_keep(self) -> Keep {
        Keep {
            _endpoint: self._endpoint,
            _router: self._router,
        }
    }

    /// 把端到端握手的第一条消息交给被控端：它按这个决定放不放行（见模块说明第 3 步）
    pub async fn boot(&mut self, session_id: u64, init: &[u8]) -> Result<()> {
        if init.len() > BOOT_MAX {
            bail!(
                "the handshake's first message is too big for the LAN: {}",
                init.len()
            );
        }
        let mut buf = Vec::with_capacity(BOOT_HEAD + init.len());
        buf.extend_from_slice(&session_id.to_le_bytes());
        buf.extend_from_slice(&(init.len() as u32).to_le_bytes());
        buf.extend_from_slice(init);
        self.boot
            .write_all(&buf)
            .await
            .context("can't send the handshake to the LAN peer")?;
        self.boot
            .finish()
            .context("can't finish the LAN boot stream")?;
        Ok(())
    }
}

/// 控制端：连一台局域网设备（地址来自发现或用户手输），开好引导流和通道分派。
///
/// 连上之后要接着 [`LanLink::boot`]，再在 [`LanLink::router`] 上做完端到端握手
/// （[`crate::controller::link::establish_lan`]）。
pub async fn dial(addr: SocketAddr) -> Result<LanLink> {
    let (socket, _punch, runtime) =
        crate::direct::bind(addr).context("can't create a UDP socket")?;
    let mut endpoint =
        Endpoint::new_with_abstract_socket(EndpointConfig::default(), None, socket, runtime)
            .context("can't create a QUIC endpoint")?;
    endpoint.set_default_client_config(client_config()?);
    let connecting = endpoint.connect(addr, SERVER_NAME)?;
    let conn = tokio::time::timeout(DIAL_TIMEOUT, connecting)
        .await
        .with_context(|| format!("timed out connecting to {addr}"))?
        .with_context(|| format!("can't connect to {addr}"))?;
    debug!(%addr, "connected to a LAN peer");
    let boot = conn
        .open_uni()
        .await
        .context("can't open the LAN boot stream")?;
    let (router, task) = Router::start(&conn);
    Ok(LanLink {
        conn,
        router,
        boot,
        _endpoint: endpoint,
        _router: task,
    })
}

/// 局域网会话要一直活着的东西：丢掉它们连接就断了（见 [`crate::controller::ControllerService::connect_lan`]）
pub struct Keep {
    /// QUIC 的 endpoint：丢掉它连接就断了，所以只在这里存着、不读
    pub(crate) _endpoint: Endpoint,
    /// 通道分派的任务：同上
    pub(crate) _router: OwnedTask<()>,
}

/// 被控端在局域网里开着的那个端口
pub struct LanHost {
    port: u16,
    /// 每个连进来的控制端一个开关：本机用户能只断开其中一个（[`LanHost::kick`]），
    /// 也能一次全断（[`LanHost::kick_all`]）。键是会话 ID（控制端在引导流里选的）
    kicks: Arc<Mutex<HashMap<u64, Arc<watch::Sender<ByeReason>>>>>,
    _endpoint: Endpoint,
    _task: OwnedTask<()>,
}

/// 开 [`LanHost`] 要的东西
pub struct Options {
    /// 有新控制端连进来（和 `crate::host::run` 的 `session` 一样：开始一个会话）
    pub session: Session,
    /// 要听的端口（0：交给系统挑）。配置里默认是固定的那个，好让别人手输 `ip:端口` 直接连
    pub port: u16,
}

impl LanHost {
    /// 在 [`Options::port`] 上开起来（0 时由系统挑）：端口固定的时候，别人不靠广播、手输
    /// `ip:端口` 也能连进来；固定端口被占用时退回随机端口，广播那条路照常（见 [`LanHost::port`]）。
    pub fn start(opts: Options) -> Result<Self> {
        let cert = Cert::generate()?;
        let cfg = server_config(&cert)?;
        // 先按配置的端口起；被别的程序占了（或者系统不让听）就退回随机端口，至少广播那条路还在
        let bound = match opts.port {
            0 => None,
            port => match crate::direct::bind_at(port) {
                Ok(bound) => Some(bound),
                Err(e) => {
                    tracing::warn!(
                        port,
                        "can't listen on the configured LAN port ({e}); using a random one"
                    );
                    None
                }
            },
        };
        let (socket, _punch, runtime) = match bound {
            Some(bound) => bound,
            None => crate::direct::bind((Ipv4Addr::UNSPECIFIED, 0).into())
                .context("can't create a UDP socket")?,
        };
        let endpoint = Endpoint::new_with_abstract_socket(
            EndpointConfig::default(),
            Some(cfg),
            socket,
            runtime,
        )
        .context("can't create a LAN QUIC endpoint")?;
        let port = endpoint
            .local_addr()
            .context("can't read the LAN endpoint's address")?
            .port();
        let kicks: Arc<Mutex<HashMap<u64, Arc<watch::Sender<ByeReason>>>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let session = opts.session;
        let kicked = Arc::clone(&kicks);
        let accepting = endpoint.clone();
        let task = OwnedTask(tokio::spawn(async move {
            while let Some(incoming) = accepting.accept().await {
                let session = session.clone();
                let kicks = Arc::clone(&kicked);
                tokio::spawn(async move {
                    match incoming.await {
                        Ok(conn) => {
                            if let Err(e) = one(conn, session, kicks).await {
                                debug!("a LAN connection ended: {e:#}");
                            }
                        }
                        Err(e) => debug!("a LAN connection failed to start: {e}"),
                    }
                });
            }
        }));
        Ok(Self {
            port,
            kicks,
            _endpoint: endpoint,
            _task: task,
        })
    }

    /// 发现层要公告出去的端口
    pub fn port(&self) -> u16 {
        self.port
    }

    /// 本机用户断开了所有控制端（托盘菜单）：局域网上的会话也一样断开
    pub fn kick_all(&self, reason: ByeReason) {
        for kick in self.kicks.lock().unwrap().values() {
            kick.send_replace(reason);
        }
    }

    /// 本机用户只断开这一个控制端：别的（包括中转上那条）不受影响。返回是否找到了这个会话
    pub fn kick(&self, session_id: u64, reason: ByeReason) -> bool {
        let kicks = self.kicks.lock().unwrap();
        let Some(kick) = kicks.get(&session_id) else {
            return false;
        };
        kick.send_replace(reason);
        true
    }
}

/// 一个连进来的控制端：读它的引导流，包成 [`Incoming`] 交给平台
async fn one(
    conn: Connection,
    session: Session,
    kicks: Arc<Mutex<HashMap<u64, Arc<watch::Sender<ByeReason>>>>>,
) -> Result<()> {
    let (session_id, init) = boot_in(&conn).await?;
    let peer = Peer {
        name: String::new(),
        ip: conn.remote_address().ip(),
    };
    let (router, task) = Router::start(&conn);
    // 这个会话自己的开关：登记进去，本机用户才断得掉它（见 [`LanHost::kick`]）；
    // 会话结束时摘掉，免得留下一个断不掉的死开关
    let (kick, kick_rx) = watch::channel(ByeReason::Kicked);
    let kick = Arc::new(kick);
    kicks.lock().unwrap().insert(session_id, Arc::clone(&kick));
    let inc = Incoming {
        session_id,
        init,
        // 局域网上没有服务器发号：配对用被控端托盘里的配对码（见模块说明）
        code: 0,
        peer,
        // 本机用户断开时（[`LanHost::kick`] / [`LanHost::kick_all`]）会话照常发 Bye 然后结束
        kick: kick_rx,
        // 局域网直连就是这条路本身，没有打洞、没有中转
        direct: None,
        file_limit: None,
        conn,
        router,
    };
    // 通道分派的任务活到这个会话结束
    let _router = task;
    session(inc).await;
    // 只摘自己：同一个会话 ID 万一被另一个控制端撞上，别把它的开关也摘了
    let mut kicks = kicks.lock().unwrap();
    if matches!(kicks.get(&session_id), Some(k) if Arc::ptr_eq(k, &kick)) {
        kicks.remove(&session_id);
    }
    Ok(())
}

/// 读控制端送来的引导流（连上之后的第一条流）
async fn boot_in(conn: &Connection) -> Result<(u64, Vec<u8>)> {
    let mut recv = tokio::time::timeout(BOOT_TIMEOUT, conn.accept_uni())
        .await
        .context("the LAN peer didn't say who it is")?
        .context("the LAN peer disconnected")?;
    read_boot(&mut recv).await
}

async fn read_boot(recv: &mut RecvStream) -> Result<(u64, Vec<u8>)> {
    let buf = tokio::time::timeout(BOOT_TIMEOUT, recv.read_to_end(BOOT_HEAD + BOOT_MAX))
        .await
        .context("the LAN peer didn't finish its handshake")?
        .context("can't read the LAN peer's handshake")?;
    if buf.len() < BOOT_HEAD {
        bail!("the LAN peer sent a truncated handshake ({})", buf.len());
    }
    let session_id = u64::from_le_bytes(buf[0..8].try_into().unwrap());
    let len = u32::from_le_bytes(buf[8..12].try_into().unwrap()) as usize;
    if len > BOOT_MAX || buf.len() < BOOT_HEAD + len {
        bail!(
            "the LAN peer sent a bad handshake ({} bytes, said {len})",
            buf.len()
        );
    }
    Ok((session_id, buf[BOOT_HEAD..BOOT_HEAD + len].to_vec()))
}

/// 控制端连局域网设备用的服务器名（证书里就是它，不过谁也不看它：身份在端到端握手里认）
const SERVER_NAME: &str = "qhand";

fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

/// 被控端：接受控制端连过来的局域网连接。不要求客户端证书（是谁在端到端握手里认，见模块说明）
fn server_config(cert: &Cert) -> Result<ServerConfig> {
    let provider = provider();
    let mut tls = rustls::ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .with_no_client_auth()
        .with_single_cert(vec![cert.der().clone()], cert.key().into())
        .context("bad LAN certificate")?;
    tls.alpn_protocols = vec![LAN_ALPN.to_vec()];
    tls.max_early_data_size = 0;
    let mut cfg = ServerConfig::with_crypto(Arc::new(QuicServerConfig::try_from(tls)?));
    cfg.transport_config(Arc::new(tls::transport()));
    Ok(cfg)
}

/// 控制端：连局域网设备。证书不做固定（地址来自发现或手输，事先没有对方的指纹可认），
/// 照样校验 TLS 1.3 的握手签名；对端到底是谁由端到端握手确认（见模块说明）
fn client_config() -> Result<ClientConfig> {
    let provider = provider();
    let mut tls = rustls::ClientConfig::builder_with_provider(provider.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(AnyServer { provider }))
        .with_no_client_auth();
    tls.alpn_protocols = vec![LAN_ALPN.to_vec()];
    let mut cfg = ClientConfig::new(Arc::new(QuicClientConfig::try_from(tls)?));
    cfg.transport_config(Arc::new(tls::transport()));
    Ok(cfg)
}

/// 任何服务器证书都接受（照样校验握手签名）：身份在端到端握手里认，见模块说明
#[derive(Debug)]
struct AnyServer {
    provider: Arc<CryptoProvider>,
}

impl ServerCertVerifier for AnyServer {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        _: &[u8],
        _: &CertificateDer<'_>,
        _: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        Err(rustls::Error::General("TLS 1.2 isn't used".into()))
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}
