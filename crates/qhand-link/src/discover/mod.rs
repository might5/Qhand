//! 局域网发现：不需要服务器，同一局域网里的 Qhand 互相看见对方。
//!
//! 两条通道说同一件事，看见的设备进同一张表（按指纹去重，见 [`filter`]）：
//!
//! | 通道 | 文件 | 干什么 | 什么时候用 |
//! |---|---|---|---|
//! | mDNS | [`advertise`] / [`browse`] | 注册、浏览 `_qhand._tcp` | 主通道。Apple 设备、Windows、Linux 都有 Bonjour 实现，路由器一般不挡 |
//! | UDP 广播 | [`broadcast`] | 向 `48015` 广播、监听 | 兜底。mDNS 被挡掉（访客网络、虚拟网卡、某些企业路由器）时还能看见 |
//!
//! # 从哪块网卡发（设置里的 `lan_iface`，见 [`iface`]）
//!
//! 默认所有网卡都发：哪块能用就在哪块上喊，插拔网线、换 Wi-Fi 都不用管。指定一块之后
//! 广播只从它发（[`broadcast`] 的目的地址只留它的定向广播地址）、mDNS 只报它的地址
//! （[`advertise`] 的 `ips`），免得对面拿到另一块（虚拟网卡、回环）的地址连不上。
//! 收不受影响：端口绑在 `0.0.0.0` 上，哪块网卡来的都收。
//!
//! # 档位（设置里的 `lan_discovery`，见 [`LanDiscovery`]）
//!
//! * `off`：两条通道都不开，一个字节都不发；
//! * `receive-only`：只浏览 mDNS、只收广播，不注册、不发广播——能看见别人，别人看不见本机；
//! * `full`（默认）：两条通道都开。
//!
//! 档位可以随时改（[`Discover::set_mode`] 或者换一个 `watch` 的 [`LanDiscovery`]），改了马上生效：
//! 从 `full` 换到别的，注册的 mDNS 实例当场注销（发 `goodbye`），广播也停。
//!
//! # 发现之外的事
//!
//! 这里只负责"谁在、在哪里、能不能连"。连上去之后的端到端握手、配对、会话都在 [`crate::lan`]：
//! 发现报文里没有控制码、没有密钥，看见设备不等于能连它。
//!
//! # 线程
//!
//! 一个后台任务（[`Discover::start`] 返回的句柄 drop 掉就停），mDNS 的收发在
//! `mdns-sd` 自己的线程里，这里只等它的事件。

mod advertise;
mod broadcast;
mod browse;
mod filter;
mod iface;

use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr};
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use qhand_proto::discovery::{LanDiscovery, LanMsg, LanPeer, clamp_name};
use tokio::sync::{Notify, watch};
use tracing::{debug, info, warn};

pub use advertise::caps;
pub use browse::Found;
pub use filter::{PEER_TIMEOUT, fingerprint, hex, parse_hex};
pub use iface::{Iface, list as ifaces};

use crate::tasks::OwnedTask;

/// 多久广播一次自己：够快（别人 3 秒内看见），又不至于吵（一个包几十字节）
const ANNOUNCE_EVERY: Duration = Duration::from_secs(3);

/// 关掉档位之后多久醒一次：这时不发广播、表也清空了，实际什么都等不到，
/// 睡久一点让手机别每 3 秒被叫醒一次（改档位、催刷新都会立刻叫醒它）
const IDLE_EVERY: Duration = Duration::from_secs(3600);

/// 本机网卡地址缓存多久重新读一次：插拔网卡、换网之后要跟上（不常变，30 秒足够）
const LOCAL_EVERY: Duration = Duration::from_secs(30);

/// 启动发现要的东西
pub struct Options {
    /// 本机的身份公钥：指纹由它算（不是秘密，见 [`fingerprint`]）
    pub public: [u8; 32],
    /// 设备名（本机名称，和连上之后对方看到的一样）
    pub name: String,
    /// 操作系统（只用于展示）
    pub os: String,
    /// 本机 QUIC 监听的 UDP 端口：别人连它就打这个端口
    pub port: u16,
    /// 当前档位（外部改这个 watch 的值，发现跟着关/开）
    pub mode: watch::Receiver<LanDiscovery>,
    /// 只从这块网卡发（接口名，见 [`ifaces`]）；`None`：所有能用的网卡都发。
    /// 跑起来之后改它用 [`Discover::set_iface`]（马上生效）
    pub iface: Option<String>,
}

/// 局域网发现
pub struct Discover {
    inner: Arc<Inner>,
    /// 起跑任务：在 tokio runtime 外面 `start` 的话先空着（界面线程里第一次用到发现层就是这种情况），
    /// 等第一次在 runtime 里被调用时补上（见 [`Discover::ensure`]）
    task: Mutex<Option<OwnedTask<()>>>,
    /// 还没起跑时留着的档位（起跑要用）
    pending: Mutex<Option<watch::Receiver<LanDiscovery>>>,
}

struct Inner {
    /// 本机的指纹
    me: [u8; 8],
    /// 本机在其他设备那儿长什么样（`port` 会随被控端端口开关变化，见 [`Discover::set_port`]）
    peer: Mutex<LanPeer>,
    /// 能力位图（[`caps`]）：被控端在线、正在被控制。变化时重新注册
    caps: AtomicU8,
    /// 看见的设备
    table: Mutex<HashMap<[u8; 8], filter::Entry>>,
    /// 表变了通知界面（`Vec<LanPeer>`：按名字排好的）
    changes: watch::Sender<Vec<LanPeer>>,
    /// 有人在催"现在就报一次"
    ask: Notify,
    /// 当前档位（给主循环用；外部改的是 [`Options::mode`]）
    mode: Mutex<LanDiscovery>,
    /// 只从这块网卡发（见 [`Options::iface`]）
    iface: Mutex<Option<String>>,
    /// 有人在改"从哪块网卡发"：叫醒主循环，按新网卡重开两条通道
    iface_changed: Notify,
    /// 本机网卡地址（认"这条广播其实是本机自己发的"用，见 [`Inner::is_local`]）
    local: Mutex<LocalIps>,
}

/// 本机网卡地址，连同读到它的时刻
struct LocalIps {
    at: std::time::Instant,
    ips: Vec<IpAddr>,
}

impl LocalIps {
    fn read() -> Self {
        Self {
            at: std::time::Instant::now(),
            ips: machine_ips(),
        }
    }
}

impl Discover {
    /// 开起来（档位是 `off` 时什么也不做，但保留了句柄：改档位马上活）
    pub fn start(opts: Options) -> Self {
        let me = fingerprint(&opts.public);
        let mode = *opts.mode.borrow();
        let (changes, _) = watch::channel(Vec::new());
        let inner = Arc::new(Inner {
            me,
            peer: Mutex::new(LanPeer {
                fp8: me,
                name: clamp_name(&opts.name),
                os: opts.os.clone(),
                port: opts.port,
                caps: 0,
            }),
            caps: AtomicU8::new(0),
            table: Mutex::new(HashMap::new()),
            changes,
            ask: Notify::new(),
            mode: Mutex::new(mode),
            iface: Mutex::new(opts.iface.clone()),
            iface_changed: Notify::new(),
            local: Mutex::new(LocalIps::read()),
        });
        let running = Arc::clone(&inner);
        let mode = opts.mode;
        // 起跑要 tokio runtime：界面线程里（比如 tauri 的 setup）第一次用到发现层时没有，
        // 那时先不起跑，等第一次在 runtime 里被调用（见 `ensure`）
        let (task, pending) = match tokio::runtime::Handle::try_current() {
            Ok(_) => (Some(spawn_run(running, mode)), None),
            Err(_) => (None, Some(mode)),
        };
        Self {
            inner,
            task: Mutex::new(task),
            pending: Mutex::new(pending),
        }
    }

    /// 不在 tokio runtime 里 `start` 过的话，在这里补一次起跑。每个对外的方法开头都调它，
    /// 所以调用方不用关心自己在不在 runtime 里
    fn ensure(&self) {
        if self.pending.lock().map(|p| p.is_none()).unwrap_or(true) {
            return;
        }
        if tokio::runtime::Handle::try_current().is_err() {
            return;
        }
        let taken = self.pending.lock().expect("pending poisoned").take();
        if let Some(mode) = taken {
            *self.task.lock().expect("task poisoned") =
                Some(spawn_run(Arc::clone(&self.inner), mode));
        }
    }

    /// 本机指纹（头 8 字节）
    pub fn me(&self) -> [u8; 8] {
        self.ensure();
        self.inner.me
    }

    /// 现在看见的设备（按名字排好）
    pub fn peers(&self) -> Vec<LanPeer> {
        self.ensure();
        self.inner.snapshot()
    }

    /// 表变了会收到新的一份（界面订阅这个）
    pub fn changes(&self) -> watch::Receiver<Vec<LanPeer>> {
        self.ensure();
        self.inner.changes.subscribe()
    }

    /// 设备的地址（连它用这个）；没看见它时 `None`
    pub fn addr(&self, fp8: &[u8; 8]) -> Option<std::net::SocketAddr> {
        self.ensure();
        self.inner
            .table
            .lock()
            .expect("peer table poisoned")
            .get(fp8)
            .map(|e| e.addr)
    }

    /// 本机 QUIC 监听的端口变了（局域网入口按档位开关，端口跟着开、跟着关；`0` 表示现在不听）：
    /// 重新注册，别人看到的马上变
    pub fn set_port(&self, port: u16) {
        self.ensure();
        let changed = {
            let mut peer = self.inner.peer.lock().expect("peer poisoned");
            let changed = peer.port != port;
            peer.port = port;
            changed
        };
        if changed {
            self.inner.ask.notify_one();
        }
    }

    /// 本机的能力变了（被控端上线 / 下线、开始被控制 / 结束）：重新注册，别人看到的马上变
    pub fn set_caps(&self, serving: bool, busy: bool) {
        self.ensure();
        self.inner
            .caps
            .store(caps(serving, busy), Ordering::Relaxed);
    }

    /// 让所有人马上报一次（打开连接面板、点"刷新"）：不用等下一个广播周期
    pub fn refresh(&self) {
        self.ensure();
        self.inner.ask.notify_one();
    }

    /// 换档位（设置里切换时调用；改完一两秒内生效）
    pub fn set_mode(&self, mode: LanDiscovery) {
        self.ensure();
        *self.inner.mode.lock().expect("mode poisoned") = mode;
        self.inner.ask.notify_one();
    }

    /// 换"从哪块网卡发"（设置里选网卡时调用；`None`：所有能用的网卡都发）。
    ///
    /// 改完马上生效：广播的目的地址重算、mDNS 用新网卡的地址重新注册（旧的注销掉）。
    /// 挑的名字在这台机器上不存在时不报错——网卡拔了、名字对不上都算，界面上会标出来
    pub fn set_iface(&self, iface: Option<String>) {
        self.ensure();
        let changed = {
            let mut now = self.inner.iface.lock().expect("iface poisoned");
            let changed = *now != iface;
            *now = iface;
            changed
        };
        if changed {
            self.inner.iface_changed.notify_one();
        }
    }

    /// 现在只从哪块网卡发（`None`：全部）
    pub fn iface(&self) -> Option<String> {
        self.ensure();
        self.inner.iface.lock().expect("iface poisoned").clone()
    }

    /// 停掉（句柄 drop 也会停）
    pub fn stop(self) {
        if let Ok(mut task) = self.task.lock() {
            drop(task.take());
        }
    }
}

impl Inner {
    /// 这个地址是不是本机自己的网卡地址：是的话，这条"邻居"其实是本机自己在报自己
    ///
    /// 只靠指纹认（[`Discover::me`]）不够稳：同一台机器上可能有两个 Qhand 进程，各自的身份密钥
    /// 归各自账户保护（Windows 上机器级安装就是这样：被控端在 SYSTEM 的系统服务里，界面在用户账户里，
    /// DPAPI 互相解不开），指纹对不上，本机就跑到"局域网里另一台设备"里去了。地址是唯一能跨进程认出来的。
    fn is_local(&self, ip: IpAddr) -> bool {
        let mut local = self.local.lock().expect("local addrs poisoned");
        if local.at.elapsed() > LOCAL_EVERY {
            *local = LocalIps::read();
        }
        local.ips.contains(&ip)
    }

    fn snapshot(&self) -> Vec<LanPeer> {
        let table = self.table.lock().expect("peer table poisoned");
        let mut out: Vec<LanPeer> = table
            .values()
            .filter(|e| !e.is_me(&self.me))
            .map(|e| e.peer.clone())
            .collect();
        out.sort_by(|a, b| a.name.cmp(&b.name).then(a.fp8.cmp(&b.fp8)));
        out
    }

    /// 表变了就通知界面（只在真的变了时发，界面不用跟着刷）
    fn publish(&self) {
        let peers = self.snapshot();
        let changed = {
            let old = self.changes.borrow();
            *old != peers
        };
        if changed {
            self.changes.send_replace(peers);
        }
    }

    /// 本机现在长什么样（`port` 会被 [`Discover::set_port`] 改）
    fn peer(&self) -> LanPeer {
        self.peer.lock().expect("peer poisoned").clone()
    }

    /// 本机现在该广播什么
    fn announce(&self) -> Option<LanMsg> {
        let mut peer = self.peer();
        // 端口没人听（被控端的局域网入口关着）：报出去也没人连得上，不如不报
        if peer.port == 0 {
            return None;
        }
        peer.caps = self.caps.load(Ordering::Relaxed);
        Some(LanMsg::Announce(peer))
    }
}

/// 正在跑的两条通道。档位一改就整体重建：`adv` 的 drop 会注销 mDNS 实例（发 `goodbye`），
/// `browser`、`udp` 的 drop 会关掉对应的 socket 和线程
#[derive(Default)]
struct Channels {
    adv: Option<advertise::Advertiser>,
    browser: Option<browse::Browser>,
    udp: Option<broadcast::Broadcast>,
}

/// 起跑主循环（[`Discover::start`]、[`Discover::ensure`] 共用）
fn spawn_run(inner: Arc<Inner>, mode: watch::Receiver<LanDiscovery>) -> OwnedTask<()> {
    OwnedTask(tokio::spawn(async move { run(inner, mode).await }))
}

/// 主循环：按档位开关两条通道，收、发、清理
async fn run(inner: Arc<Inner>, mut mode: watch::Receiver<LanDiscovery>) {
    let mut applied: Option<LanDiscovery> = None;
    let mut applied_caps: u8 = 0xff;
    let mut applied_port: u16 = 0;
    let mut applied_iface: Option<String> = None;
    let mut ch = Channels::default();
    let mut buf = vec![0u8; broadcast::BUF];
    // 下一次周期唤醒的时刻（广播 + 清超时）：进循环先跑一次，之后按档位和表里有没有东西定
    let mut next_tick = tokio::time::Instant::now();

    loop {
        // ── 按档位、按能力，决定开什么、关什么 ──
        let want = *inner.mode.lock().expect("mode poisoned");
        let iface_now = inner.iface.lock().expect("iface poisoned").clone();
        let iface_swapped = applied_iface != iface_now;
        let caps_now = inner.caps.load(Ordering::Relaxed);
        let port_now = inner.peer().port;
        // 不听端口了（端口 0）就等于不对外广告：别人连过来也没人接
        if applied != Some(want)
            || iface_swapped
            || (want.advertising() && (applied_caps != caps_now || applied_port != port_now))
        {
            if applied != Some(want) {
                info!(mode = want.as_str(), "lan discovery mode");
                ch = Channels::default();
            }
            if iface_swapped {
                // 换网卡：广播 socket 的目的地址要重算，mDNS 注册的地址也要换一份
                debug!(?iface_now, "lan discovery: broadcast interface");
                ch.adv = None;
                ch.udp = None;
            }
            if want.browsing() {
                if ch.browser.is_none() {
                    match browse::Browser::start() {
                        Ok(b) => ch.browser = Some(b),
                        Err(err) => warn!(%err, "lan discovery: mDNS browse unavailable"),
                    }
                }
                if ch.udp.is_none() {
                    match broadcast::Broadcast::bind(iface_now.as_deref()).await {
                        Ok(u) => ch.udp = Some(u),
                        Err(err) => warn!(%err, "lan discovery: UDP broadcast unavailable"),
                    }
                }
            }
            // 端口、名字、能力变了都要重新注册（TXT 是注册时定下的）
            ch.adv = if want.advertising() && port_now != 0 {
                let peer = inner.peer();
                match advertise::Advertiser::start(&peer, &local_addrs(iface_now.as_deref()), caps_now)
                {
                    Ok(a) => Some(a),
                    Err(err) => {
                        warn!(%err, "lan discovery: mDNS advertise unavailable");
                        None
                    }
                }
            } else {
                None
            };
            applied = Some(want);
            applied_caps = caps_now;
            applied_port = port_now;
            applied_iface = iface_now;
            // 刚换了档位：从这一刻起重新按广播周期转（原来是 Off 在长睡，恢复要马上生效）
            next_tick = tokio::time::Instant::now() + ANNOUNCE_EVERY;
            if !want.browsing() {
                // 关掉了：表清空，界面也不该再显示局域网设备
                inner.table.lock().expect("peer table poisoned").clear();
            }
            inner.publish();
        }

        // ── 等事件 ──
        tokio::select! {
            // 改档位
            changed = mode.changed() => {
                if changed.is_ok() {
                    let next = *mode.borrow_and_update();
                    *inner.mode.lock().expect("mode poisoned") = next;
                } else {
                    // 外部不再持有发送端：停掉（调用方已经没了）
                    debug!("lan discovery: mode watch closed");
                    return;
                }
            }
            // 有人催：马上报一次
            _ = inner.ask.notified() => {
                if let (Some(udp), Some(msg)) = (&ch.udp, inner.announce()) {
                    if applied.is_some_and(|m| m.advertising()) {
                        udp.send(&msg.encode()).await;
                    }
                }
            }
            // 换了"从哪块网卡发"：回循环顶上按新网卡重开两条通道
            _ = inner.iface_changed.notified() => {}
            // 周期：报自己 + 清理超时的
            _ = tokio::time::sleep_until(next_tick) => {
                if let (Some(udp), Some(msg), Some(m)) = (&ch.udp, inner.announce(), applied) {
                    if m.advertising() {
                        udp.send(&msg.encode()).await;
                    }
                }
                let removed = {
                    let mut table = inner.table.lock().expect("peer table poisoned");
                    let removed = filter::expire(&mut table, PEER_TIMEOUT);
                    (removed, table.is_empty())
                };
                if removed.0 > 0 {
                    inner.publish();
                }
                // 没什么可等的时候就长睡（见 `IDLE_EVERY`）：表里还有人要超时、或者正要广播才按 3 秒转
                let busy = applied.is_some_and(|m| m.advertising()) || !removed.1;
                next_tick = tokio::time::Instant::now() + if busy { ANNOUNCE_EVERY } else { IDLE_EVERY };
            }
            // mDNS 看见的
            found = next_mdns(&ch.browser) => {
                if let Some(found) = found {
                    handle(inner.as_ref(), found);
                }
            }
            // 广播收到的
            got = next_udp(&ch.udp, &mut buf) => {
                if let Some((n, from)) = got {
                    handle_udp(inner.as_ref(), &buf[..n], from);
                }
            }
        }
    }
}

/// 等 mDNS 的下一件事（没开浏览器就一直等）
async fn next_mdns(browser: &Option<browse::Browser>) -> Option<Found> {
    match browser {
        Some(b) => b.next().await,
        None => std::future::pending().await,
    }
}

/// 等广播的下一个包（没开广播就一直等）
async fn next_udp(
    udp: &Option<broadcast::Broadcast>,
    buf: &mut [u8],
) -> Option<(usize, std::net::SocketAddr)> {
    match udp {
        Some(u) => u.recv(buf).await.ok(),
        None => std::future::pending().await,
    }
}

/// 并一条 mDNS 看见的设备
fn handle(inner: &Inner, found: Found) {
    match found {
        Found::Up(peer, addr) => {
            // 本机自己的广播（同一台机器上的另一个进程）：地址是本机网卡，不进表
            if inner.is_local(addr.ip()) {
                debug!(?addr, "lan discovery: ignoring a peer on this machine");
                return;
            }
            let merged = {
                let mut table = inner.table.lock().expect("peer table poisoned");
                filter::merge(&mut table, *peer, addr, true, false)
            };
            if merged != filter::Merged::Same {
                inner.publish();
            }
        }
        Found::Down(fp8) => {
            let removed = {
                let mut table = inner.table.lock().expect("peer table poisoned");
                // 广播通道也还看得见它的话先留着（两条通道互相兜底）
                match table.get_mut(&fp8) {
                    Some(entry) if entry.udp => {
                        entry.mdns = false;
                        false
                    }
                    Some(_) => table.remove(&fp8).is_some(),
                    None => false,
                }
            };
            if removed {
                inner.publish();
            }
        }
    }
}

/// 并一条广播看见的设备
fn handle_udp(inner: &Inner, packet: &[u8], from: std::net::SocketAddr) {
    let Some(msg) = LanMsg::decode(packet) else {
        return;
    };
    match msg {
        LanMsg::Announce(mut peer) => {
            if peer.fp8 == inner.me {
                return; // 自己的广播从别的接口绕回来了
            }
            // 同一台机器上的另一个进程（Windows 系统服务里的被控端）：指纹可能对不上，但地址是同一个
            if inner.is_local(from.ip()) {
                debug!(from = %from, "lan discovery: ignoring a broadcast from this machine");
                return;
            }
            // 端口用报文里报的（它自己知道自己的 QUIC 端口），地址用包的来源地址
            peer.name = clamp_name(&peer.name);
            let addr = std::net::SocketAddr::new(from.ip(), peer.port);
            let merged = {
                let mut table = inner.table.lock().expect("peer table poisoned");
                filter::merge(&mut table, peer, addr, false, true)
            };
            if merged != filter::Merged::Same {
                inner.publish();
            }
        }
        LanMsg::Ask => {
            // 别人在问"都有谁"：马上报一次（只看不发的档位不回）
            if inner.mode.lock().expect("mode poisoned").advertising()
                && inner.caps.load(Ordering::Relaxed) & qhand_proto::discovery::FEATURE_HOST != 0
            {
                inner.ask.notify_one();
            }
        }
        LanMsg::Bye { fp8 } => {
            if fp8 == inner.me {
                return;
            }
            let removed = inner
                .table
                .lock()
                .expect("peer table poisoned")
                .remove(&fp8)
                .is_some();
            if removed {
                inner.publish();
            }
        }
    }
}

/// 本机的 IPv4 地址（mDNS 注册时报出去，别人解析记录就能直接连）。
///
/// 设置了「从哪块网卡发」就只报那一块的地址（见 [`iface`]）：对面拿到的就是广播出来的那块，
/// 不会拿到虚拟网卡、回环这类连不上的地址
fn local_addrs(only: Option<&str>) -> Vec<IpAddr> {
    iface::addrs(only)
}

/// 本机所有网卡的地址（V4 + V6，跳过回环和链路本地）：用来认"这条广播是本机自己发的"（见 [`Inner::is_local`]）。
/// 和 [`local_addrs`] 不同，这里不挑，全都要——少一个就会把本机的一条广播当成邻居
fn machine_ips() -> Vec<IpAddr> {
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    let mut out: Vec<IpAddr> = Vec::new();
    for iface in ifaces {
        let ip = match iface.addr {
            if_addrs::IfAddr::V4(v4) if !v4.ip.is_loopback() && !v4.ip.is_link_local() => {
                IpAddr::V4(v4.ip)
            }
            if_addrs::IfAddr::V6(v6)
                if !v6.ip.is_loopback() && !(v6.ip.segments()[0] & 0xffc0 == 0xfe80) =>
            {
                IpAddr::V6(v6.ip)
            }
            _ => continue,
        };
        if !out.contains(&ip) {
            out.push(ip);
        }
    }
    out
}

/// 本机在局域网里的地址（界面拿它显示"本机地址：192.168.x.x:端口"，好让别人手输）。
///
/// 有多个网卡时挑最像"家里 / 办公室那个"的：跳过回环和链路本地（169.254），
/// 再让 docker / 虚拟机 / VPN 这些虚拟网卡排在后面。
pub fn local_ipv4() -> Option<Ipv4Addr> {
    let ifaces = if_addrs::get_if_addrs().ok()?;
    let mut best: Option<(bool, Ipv4Addr)> = None;
    for iface in ifaces {
        let if_addrs::IfAddr::V4(v4) = iface.addr else {
            continue;
        };
        if v4.ip.is_loopback() || v4.ip.is_link_local() {
            continue;
        }
        let name = iface.name.to_ascii_lowercase();
        let virtual_iface = ["docker", "veth", "br-", "vmnet", "vbox", "utun", "tun", "tap"]
            .iter()
            .any(|k| name.starts_with(k));
        // 真网卡优先；都是真网卡时取第一个
        match best {
            Some((false, _)) if virtual_iface => {}
            _ => best = Some((virtual_iface, v4.ip)),
        }
    }
    best.map(|(_, ip)| ip)
}

/// 报一次"我走了"（正常退出时调用；拿不到通道就算了，别人等 20 秒超时也一样）。
/// `iface`：只从这块网卡发（见 [`Options::iface`]），和平时广播的那个选择一致
pub async fn goodbye(mode: LanDiscovery, me: [u8; 8], iface: Option<&str>) {
    if !mode.advertising() {
        return;
    }
    if let Ok(udp) = broadcast::Broadcast::bind(iface).await {
        udp.send(&LanMsg::Bye { fp8: me }.encode()).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fingerprints_are_stable_and_distinct() {
        let a = fingerprint(&[7u8; 32]);
        assert_eq!(a, fingerprint(&[7u8; 32]));
        assert_ne!(a, fingerprint(&[8u8; 32]));
        assert_eq!(parse_hex(&hex(&a)), Some(a));
        assert_eq!(parse_hex("zz"), None);
    }

    #[test]
    fn announce_packets_round_trip() {
        let peer = LanPeer {
            fp8: [1, 2, 3, 4, 5, 6, 7, 8],
            name: "书房 Mac".into(),
            os: "macos".into(),
            port: 4433,
            caps: qhand_proto::discovery::FEATURE_HOST,
        };
        let bytes = LanMsg::Announce(peer.clone()).encode();
        assert_eq!(&bytes[..4], &qhand_proto::discovery::DISCOVERY_MAGIC);
        match LanMsg::decode(&bytes) {
            Some(LanMsg::Announce(got)) => assert_eq!(got, peer),
            other => panic!("unexpected {other:?}"),
        }
        // 魔数不对、版本不对、截断，都不认
        let mut bad = bytes.clone();
        bad[0] = b'X';
        assert!(LanMsg::decode(&bad).is_none());
        let mut bad = bytes.clone();
        bad[4] = 99;
        assert!(LanMsg::decode(&bad).is_none());
        assert!(LanMsg::decode(&bytes[..bytes.len() - 2]).is_none());
    }

    #[test]
    fn names_are_clamped_on_char_boundary() {
        let long = "设".repeat(100);
        let clamped = clamp_name(&long);
        assert!(clamped.len() <= qhand_proto::discovery::MAX_NAME);
        assert!(long.starts_with(&clamped));
    }
}
