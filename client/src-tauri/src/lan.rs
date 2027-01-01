//! 局域网：发现同一个网段里的设备、手工地址，以及被控端开的那个局域网入口（见 [`qhand_proto::discovery`]）。
//!
//! * 发现只有一份（[`shared`]）：连接页的"局域网设备"、被控端公告自己都用它；
//! * 档位跟着 `config.toml` 的 `lan_discovery` 走（见 [`crate::config::watch_lan_discovery`]），
//!   设置里一改马上生效，不用重新启动；
//! * 局域网入口（[`qhand_link::host::lan`]）跟着被控端一起启停，端口默认固定
//!   （`config.toml` 的 `lan_port`，见 [`crate::config::lan_port`]）：对方不用等广播，
//!   手输 `本机地址:端口` 就能连进来（[`share`] 给出这个地址）；
//!   开出来之后同样交给发现层公告（见 [`serve`]）。

use std::net::SocketAddr;
use std::sync::atomic::{AtomicU16, Ordering};
use std::sync::{Arc, LazyLock};

use qhand_link::discover::Discover;
use qhand_link::host::lan::LanServe;
use qhand_link::lan::Session;
use qhand_link::tasks::OwnedTask;
use qhand_proto::discovery::LanDiscovery;
use serde::Serialize;
use tracing::info;

use crate::config;

/// 全局的那一份发现：第一次用到时开起来（之后一直活着，档位变了它自己停、自己开）
static SHARED: LazyLock<Arc<Discover>> = LazyLock::new(|| {
    let (name, os) = crate::sysinfo::host_identity();
    // 本机的身份：被控端的那一把（控制端认的就是它，见 `host::gate`）；还没有就临时用一把，
    // 别人看到的指纹会变，不影响连（连的时候照样要配对）。
    //
    // 先读 `[host] pubkey` 这份明文：Windows 机器级安装时被控端在 SYSTEM 的系统服务里，私钥是 SYSTEM 的
    // DPAPI 封的，界面进程解不开——只认私钥的话界面会退化成临时身份，列表里"把自己排掉"就失效了
    let host = config::host_security();
    let public = host
        .public
        .or_else(|| {
            host.key
                .map(|k| *qhand_link::secure::Identity::from_private(k).public())
        })
        .unwrap_or_else(|| *qhand_link::secure::Identity::generate().public());
    let discover = Discover::start(qhand_link::discover::Options {
        public,
        name,
        os,
        port: 0,
        mode: config::watch_lan_discovery(),
        // 只从设置里挑的那块网卡广播（没挑就全部）
        iface: config::lan_iface(),
    });
    Arc::new(discover)
});

/// 在 tokio runtime 里跑一段同步代码：界面线程（tauri 的 setup、菜单回调、同步命令）里没有 runtime，
/// 而发现层、局域网入口起跑都要它。已经在 runtime 里就直接跑，不再套一层。
pub fn in_runtime<T: Send>(f: impl FnOnce() -> T + Send) -> T {
    match tokio::runtime::Handle::try_current() {
        Ok(_) => f(),
        Err(_) => tauri::async_runtime::block_on(async move { f() }),
    }
}

/// 全局的发现
pub fn shared() -> Arc<Discover> {
    Arc::clone(&SHARED)
}

/// 局域网里现在看得见的一台设备（连接页列出来的）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Device {
    /// 本机看到的指纹（头 8 字节的小写十六进制，16 个字符）：和"我的设备"里的 hostKey 前 16 位对得上就是配对过的
    pub id: String,
    pub name: String,
    pub os: String,
    /// 连它用这个地址
    pub addr: String,
    /// 这台设备现在能被连（被控端在跑）；`false`：看得见但连不了
    pub accepting: bool,
    /// 已经被别人控制着
    pub busy: bool,
}

/// 局域网里的设备（按名字排好）
pub fn devices() -> Vec<Device> {
    let discover = shared();
    let me = discover.me();
    discover
        .peers()
        .into_iter()
        // 发现层也会收到本机自己的广播：那不是"局域网里另一台设备"，别列出来（不然列表里能连自己）
        .filter(|peer| peer.fp8 != me)
        .filter_map(|peer| {
            let addr = discover.addr(&peer.fp8)?;
            Some(Device {
                id: qhand_link::discover::hex(&peer.fp8),
                name: peer.name,
                os: peer.os,
                addr: addr.to_string(),
                accepting: peer.port != 0,
                busy: peer.caps & qhand_proto::discovery::FEATURE_BUSY != 0,
            })
        })
        .collect()
}

/// 让所有人马上报一次（打开连接页、点"刷新"）
pub fn refresh() {
    shared().refresh();
}

/// 找一台设备的地址：`id` 是 [`Device::id`]，也可以是用户手输的 `IP` 或 `IP:端口`
pub fn resolve(id: &str) -> Option<SocketAddr> {
    let text = id.trim();
    // 手输的地址：`192.168.1.5:60000`、`[fe80::1]:60000`
    if let Ok(addr) = text.parse::<SocketAddr>() {
        return Some(addr);
    }
    // 只写了 IP、没写端口：补上默认端口。对方的局域网入口默认就开在这个端口上（见 [`crate::config::lan_port`]），
    // 所以"IP + 配对码"这样只输 IP 也能连上（对方没开"被发现"时就靠这条路）
    if let Ok(ip) = text.parse::<std::net::IpAddr>() {
        let port = match config::lan_port() {
            0 => config::DEFAULT_LAN_PORT,
            port => port,
        };
        return Some(SocketAddr::new(ip, port));
    }
    // 发现里看见的那台
    let fp8 = qhand_link::discover::parse_hex(text)?;
    shared().addr(&fp8)
}

/// 被控端的局域网入口（跟着被控端一起启停）：档位不是 `off` 就听端口（`receive-only` 也听），
/// 端口默认固定，开出来之后交给发现层公告
pub struct Lan {
    /// 断开所有控制端时局域网上连着的也要断（见 [`Lan::kick_all`]）
    pub serve: Arc<LanServe>,
    /// 入口自己那个任务：丢掉它就关了
    _task: OwnedTask<()>,
    /// 把端口变化告诉发现层的任务
    _sync: OwnedTask<()>,
}

impl Lan {
    pub fn kick_all(&self, reason: qhand_proto::session::ByeReason) {
        let serve = Arc::clone(&self.serve);
        in_runtime(move || {
            tokio::spawn(async move { serve.kick_all(reason).await });
        });
    }

    /// 只断开这一个控制端：局域网上那条若是它，只断它；中转上那条、别的控制端都不受影响
    pub fn kick(&self, session_id: u64, reason: qhand_proto::session::ByeReason) {
        let serve = Arc::clone(&self.serve);
        in_runtime(move || {
            tokio::spawn(async move {
                serve.kick(session_id, reason).await;
            });
        });
    }
}

/// 本机局域网入口现在真正听的端口（0：没在听）。连接页显示"本机地址"用它，
/// 端口被占用退回随机端口时也只说真话（见 [`share`]）
static LIVE_PORT: AtomicU16 = AtomicU16::new(0);

/// 本机的局域网地址（`ip:端口`）：连接页显示出来，让别人手输（被控端没开时按配置的端口给，
/// 对方照着手输，等本机开了被控端就能连上）
pub fn share() -> Option<String> {
    let ip = qhand_link::discover::local_ipv4()?;
    let live = LIVE_PORT.load(Ordering::Relaxed);
    let port = match live {
        0 => config::lan_port(),
        port => port,
    };
    (port != 0).then(|| format!("{ip}:{port}"))
}

/// 开起来：跟着档位开、关，端口交给发现层公告
pub fn serve(session: Session) -> Lan {
    let mode = config::watch_lan_discovery();
    let port = config::watch_lan_port();
    let (serve, task) = LanServe::start(session, mode, port);
    let discover = shared();
    let mut ports = serve.ports();
    let sync = OwnedTask(tokio::spawn(async move {
        loop {
            let port = *ports.borrow_and_update();
            LIVE_PORT.store(port.unwrap_or(0), Ordering::Relaxed);
            discover.set_port(port.unwrap_or(0));
            discover.set_caps(port.is_some(), false);
            if ports.changed().await.is_err() {
                break;
            }
        }
    }));
    Lan {
        serve,
        _task: task,
        _sync: sync,
    }
}

/// 一块网卡（设置里「只从这块网卡广播」的候选项）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Iface {
    /// 接口名（`en0`、`eth0`、Windows 的网卡名）：设置里存的就是它
    pub name: String,
    /// 这块网卡现在的 IPv4 地址
    pub ip: String,
    /// 定向广播地址；掩码不正常时是 `null`
    pub broadcast: Option<String>,
    /// 现在能不能用来广播（不是回环、不是 169.254、网卡是起着的）
    pub usable: bool,
    /// 设置里选的正是这一块
    pub selected: bool,
}

/// 本机的网卡（能用的排前面）：设置页那个下拉的选项。
///
/// 设置里选过的那块被拔掉了也照样返回（`selected` 为真、`usable` 为假），界面能说清"它不在了"
pub fn ifaces() -> Vec<Iface> {
    let selected = iface();
    qhand_link::discover::ifaces()
        .into_iter()
        .map(|i| Iface {
            selected: selected.as_deref() == Some(i.name.as_str()),
            name: i.name,
            ip: i.ip.to_string(),
            broadcast: i.broadcast.map(|b| b.to_string()),
            usable: i.usable,
        })
        .collect()
}

/// 现在只从哪块网卡广播（`None`：所有能用的网卡都发）
pub fn iface() -> Option<String> {
    config::lan_iface()
}

/// 换网卡：写进 `config.toml`，正在跑的发现马上跟着换（广播目的地址重算、mDNS 重新注册）。
/// `None`：所有能用的网卡都发
pub fn set_iface(iface: Option<&str>) -> anyhow::Result<()> {
    let next = iface
        .map(str::trim)
        .filter(|name| !name.is_empty())
        .map(str::to_string);
    if config::lan_iface() == next {
        // 文件里已经是它了：也照样同步一次发现层（例如进程刚起来、发现还没读到）
        shared().set_iface(next);
        return Ok(());
    }
    config::save_lan_iface(next.as_deref())?;
    shared().set_iface(next.clone());
    info!(?next, "LAN broadcast interface changed");
    Ok(())
}

/// 当前档位（设置页开关的初值）
pub fn mode() -> LanDiscovery {
    config::lan_discovery()
}

/// 换个档位：写进 `config.toml`，发现和局域网入口马上跟着换
pub fn set_mode(mode: LanDiscovery) -> anyhow::Result<()> {
    let before = config::lan_discovery();
    if before == mode {
        return Ok(());
    }
    config::save_lan_discovery(mode)?;
    info!(?mode, "LAN discovery changed");
    Ok(())
}

/// 本机的指纹（`id` 里的那种 16 个字符）：连接页拿它把"本机"从列表里排掉
pub fn me() -> String {
    qhand_link::discover::hex(&shared().me())
}
