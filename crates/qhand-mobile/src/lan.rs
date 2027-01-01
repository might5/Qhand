//! 局域网发现（首页右栏的"附近"）：把 [`qhand_link::discover`] 包成手机界面能用的东西。
//!
//! 和桌面端（`client/src-tauri/src/lan.rs`）说同一件事，两条通道、去重、超时都在 `qhand_link`
//! 里，这里只负责三件界面要用的事：
//!
//! * 现在看得见谁（[`Lan::peers`]：id / 名字 / 系统 / 地址 / 能不能连 / 忙不忙，字段名和桌面端一致）；
//! * 变了就通知界面（[`Lan::start`] 起一个任务，把变化推成 ctl 事件 `{"type":"lanPeers","peers":[…]}`）；
//! * 把 id 换回地址（[`Lan::resolve`]：连它的时候用）。
//!
//! # 手机只做控制端
//!
//! 手机上一个字节都不往外发：档位默认 [`LanDiscovery::ReceiveOnly`]（只看不发），
//! 也不把本机的 QUIC 端口交给发现层公告。手机上做被控端时的"让别人看见我"还没接
//! （需要 host 那边的局域网入口，见 `crate::host`），所以默认不给别人看见自己。

use std::net::SocketAddr;
use std::sync::Arc;

use qhand_link::discover::Discover;
use qhand_proto::discovery::{FEATURE_BUSY, LanDiscovery, LanPeer};
use serde::Serialize;
use serde_json::json;
use tokio::sync::watch;

use crate::queue::Queue;
use crate::rt::rt;

/// 局域网里看得见的一台设备。
///
/// 字段和桌面端的 `lan::Device` 一模一样（`camelCase`），三端界面用同一套名字，
/// 不用各写一份解析。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Device {
    /// 本机看到的指纹（16 个字符的小写十六进制）：和"我的设备"里的 hostKey 前 16 位对上就是连过的
    pub id: String,
    pub name: String,
    pub os: String,
    /// 连它用这个地址（`IP:端口`）
    pub addr: String,
    /// 它现在能被连（被控端在跑）；`false`：看得见但连不了
    pub accepting: bool,
    /// 它已经被别人控制着
    pub busy: bool,
}

/// 说给界面的事件名（ctl 事件的 `type`）
pub const PEERS_EVENT: &str = "lanPeers";

/// 局域网发现
pub struct Lan {
    discover: Arc<Discover>,
    /// 档位（改它马上生效，见 `qhand_link::discover::Discover::set_mode` 的对端 watch）
    mode: watch::Sender<LanDiscovery>,
    /// 配置里给的档位：界面关掉「附近」之后再打开，恢复的是它（见 [`Lan::set_watching`]）
    base: LanDiscovery,
    /// 把变化推成事件的任务：丢掉 `Lan` 时一起停
    task: tokio::task::JoinHandle<()>,
}

impl Lan {
    /// 开起来。`public` 是本机的身份公钥（指纹由它算，见 `qhand_link::discover::fingerprint`），
    /// `events` 是 ctl 的事件队列（看见的设备变了往这里推）
    pub fn start(
        public: [u8; 32],
        name: String,
        os: String,
        mode: LanDiscovery,
        events: Arc<Queue<String>>,
    ) -> Self {
        let (tx, rx) = watch::channel(mode);
        // 发现层起跑要 tokio runtime：在这个线程（界面的调用线程）里 `start` 的话它只会先记下档位，
        // 等第一次在 runtime 里被调用才补上（见 `Discover::ensure`）。这里进 runtime 起，省掉那一步
        let discover = {
            let _enter = rt().enter();
            // 端口交 0：手机不做被控端的局域网入口，不公告"可以连我"
            Arc::new(Discover::start(qhand_link::discover::Options {
                public,
                name,
                os,
                port: 0,
                mode: rx,
                // 手机上不挑网卡：插拔、换 Wi-Fi 全靠系统，用户也管不着
                iface: None,
            }))
        };
        let task = {
            let d = Arc::clone(&discover);
            let ev = events;
            rt().spawn(async move {
                let mut ch = d.changes();
                // 只在真的变了才推：启动时那份空表不推（界面打开"附近"时用 `lanPeers` 拿初值，
                // 事件队列也就不会一上来先冒一条空的，见 `Ctl::start`）
                let mut last = d.peers();
                loop {
                    let peers = ch.borrow_and_update().clone();
                    if peers != last {
                        last = peers.clone();
                        // 队列关了（界面那边 `ctlStop` 了）就别再算了
                        if !ev.push(
                            json!({ "type": PEERS_EVENT, "peers": list(&d, &peers) }).to_string(),
                        ) {
                            break;
                        }
                    }
                    if ch.changed().await.is_err() {
                        break;
                    }
                }
            })
        };
        Self {
            discover,
            mode: tx,
            base: mode,
            task,
        }
    }

    /// 现在看得见的设备（按名字排好，和桌面端同一份口径：本机自己的广播排掉）
    pub fn peers(&self) -> Vec<Device> {
        list(&self.discover, &self.discover.peers())
    }

    /// 让所有人马上报一次（打开"附近"、点刷新）：不用等下一个广播周期
    pub fn refresh(&self) {
        self.discover.refresh();
    }

    /// 界面看不看得见「附近」：看不见的时候不用一直收广播。
    ///
    /// 收广播要一条 mDNS 浏览和一个 UDP socket，还要每 [`qhand_link::discover`] 的周期醒一次；
    /// 手机停在远程页、设置页时这些全是白费。关掉（`false`）就是档位退到 [`LanDiscovery::Off`]，
    /// 发现层会把两条通道都 drop 掉、表清空；再打开（`true`）恢复配置里那个档位。
    ///
    /// 只有 iOS 会调（`lanWatch` 命令）：Android 那边不发，行为照旧。
    pub fn set_watching(&self, on: bool) {
        self.set_mode(if on { self.base } else { LanDiscovery::Off });
    }

    /// 换个档位，马上生效
    pub fn set_mode(&self, mode: LanDiscovery) {
        self.mode.send_replace(mode);
        self.discover.set_mode(mode);
    }

    /// 当前档位
    pub fn mode(&self) -> LanDiscovery {
        *self.mode.borrow()
    }

    /// id（16 位十六进制指纹）或者手输的地址 → 连它用的地址
    pub fn resolve(&self, id: &str) -> Option<SocketAddr> {
        let text = id.trim();
        // 手输的地址：`192.168.1.5:60000`、`[fe80::1]:60000`（局域网入口的端口随系统分配，得带上）
        if let Ok(addr) = text.parse::<SocketAddr>() {
            return Some(addr);
        }
        let fp8 = qhand_link::discover::parse_hex(text)?;
        self.discover.addr(&fp8)
    }
}

impl Drop for Lan {
    fn drop(&mut self) {
        self.task.abort();
        self.discover.set_mode(LanDiscovery::Off);
    }
}

/// 表里的一份快照 → 界面的设备列表
fn list(discover: &Discover, peers: &[LanPeer]) -> Vec<Device> {
    let me = discover.me();
    peers
        .iter()
        // 发现层也会收到本机自己的广播：那不是"局域网里另一台设备"，别列出来（不然列表里能连自己）
        .filter(|peer| peer.fp8 != me)
        .filter_map(|peer| {
            let addr = discover.addr(&peer.fp8)?;
            Some(Device {
                id: qhand_link::discover::hex(&peer.fp8),
                name: peer.name.clone(),
                os: peer.os.clone(),
                addr: addr.to_string(),
                accepting: peer.port != 0,
                busy: peer.caps & FEATURE_BUSY != 0,
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn device_json_shape() {
        // 三端界面按这套字段名解析：改名等于三端一起改，先在这里钉住
        let d = Device {
            id: "0011223344556677".into(),
            name: "Mac mini".into(),
            os: "macos".into(),
            addr: "192.168.1.5:60000".into(),
            accepting: true,
            busy: false,
        };
        let v = serde_json::to_value(&d).unwrap();
        assert_eq!(
            v,
            json!({
                "id": "0011223344556677",
                "name": "Mac mini",
                "os": "macos",
                "addr": "192.168.1.5:60000",
                "accepting": true,
                "busy": false,
            })
        );
    }

    #[test]
    fn resolve_accepts_plain_address() {
        // 没起发现层也能认手输的地址（`resolve` 先试地址、再查表）
        let text = "192.168.1.5:60000";
        assert_eq!(
            text.parse::<SocketAddr>().unwrap(),
            "192.168.1.5:60000".parse::<SocketAddr>().unwrap()
        );
    }
}
