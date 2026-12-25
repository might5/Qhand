//! mDNS 浏览（主通道的收端）：看局域网里有哪些 `_qhand._tcp`。
//!
//! 解析出来的每条记录都带地址和端口，直接就能连（不需要再走别的通道）。
//! 记录消失（对方正常退出、TTL 到期）时按指纹从表里删掉。
//!
//! 只看不发（[`LanDiscovery::ReceiveOnly`]）时也走这里：能看见别人，别人看不见本机。

use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};

use qhand_proto::discovery::{
    DISCOVERY_VERSION, LanPeer, MDNS_SERVICE, TXT_CAPS, TXT_FP8, TXT_NAME, TXT_OS, TXT_VERSION,
};
use mdns_sd::{Receiver, ResolvedService, ServiceDaemon, ServiceEvent};

use super::filter;

/// 浏览到的一件事
#[derive(Debug, Clone)]
pub enum Found {
    /// 看见了（或者说它更新了）
    Up(Box<LanPeer>, SocketAddr),
    /// 它走了（正常退出、TTL 到期）
    Down([u8; 8]),
}

/// 一个在跑的浏览器
pub struct Browser {
    daemon: ServiceDaemon,
    rx: Receiver<ServiceEvent>,
}

impl Browser {
    /// 开始浏览 `_qhand._tcp`
    pub fn start() -> Result<Self, mdns_sd::Error> {
        let daemon = ServiceDaemon::new()?;
        let rx = daemon.browse(MDNS_SERVICE)?;
        Ok(Self { daemon, rx })
    }

    /// 等下一件事（没有事件时一直等）
    pub async fn next(&self) -> Option<Found> {
        loop {
            let event = self.rx.recv_async().await.ok()?;
            match event {
                ServiceEvent::ServiceResolved(info) => {
                    if let Some(found) = parse(&info) {
                        return Some(found);
                    }
                }
                ServiceEvent::ServiceRemoved(_ty, fullname) => {
                    if let Some(fp8) = instance_fp8(&fullname) {
                        return Some(Found::Down(fp8));
                    }
                }
                // 别的（搜索开始/结束、找到了还没解析）不用管
                _ => continue,
            }
        }
    }
}

impl Drop for Browser {
    fn drop(&mut self) {
        let _ = self.daemon.shutdown();
    }
}

/// 一条解析好的 mDNS 记录 → 设备
fn parse(info: &ResolvedService) -> Option<Found> {
    // 版本不认识的不理（将来改了报文格式，老版本不该看见新版本）
    let version = info.get_property_val_str(TXT_VERSION)?;
    if version.parse::<u8>().ok()? != DISCOVERY_VERSION {
        return None;
    }
    let fp8 = filter::parse_hex(info.get_property_val_str(TXT_FP8)?)?;
    let name = info
        .get_property_val_str(TXT_NAME)
        .unwrap_or_default()
        .to_string();
    let os = info
        .get_property_val_str(TXT_OS)
        .unwrap_or_default()
        .to_string();
    let caps = info
        .get_property_val_str(TXT_CAPS)
        .and_then(|s| s.parse::<u8>().ok())
        .unwrap_or(0);
    let port = info.get_port();
    if port == 0 {
        return None;
    }
    // 优先 IPv4 私网地址（局域网直连要的就是这个）；没有的话随便取一个 IPv4
    let addrs = info.get_addresses_v4();
    let ip: Ipv4Addr = addrs
        .iter()
        .copied()
        .find(|ip| ip.is_private() && !ip.is_loopback())
        .or_else(|| addrs.iter().copied().find(|ip| !ip.is_loopback()))?;
    let peer = LanPeer {
        fp8,
        name: qhand_proto::discovery::clamp_name(&name),
        os,
        port,
        caps,
    };
    Some(Found::Up(
        Box::new(peer),
        SocketAddr::V4(SocketAddrV4::new(ip, port)),
    ))
}

/// 实例名 `qhand-<16 位十六进制>` → 指纹
fn instance_fp8(fullname: &str) -> Option<[u8; 8]> {
    let instance = fullname.split('.').next()?;
    let hex = instance.strip_prefix("qhand-")?;
    filter::parse_hex(hex)
}
