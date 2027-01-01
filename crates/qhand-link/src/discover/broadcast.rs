//! UDP 广播（兜底通道）。
//!
//! mDNS 被路由器、访客网络、虚拟网卡挡掉的时候，还能靠它看见设备：
//!
//! * 监听 `0.0.0.0:48015`（[`DISCOVERY_PORT`]），收别的设备的 [`LanMsg`]（哪块网卡来的都收）；
//! * 向每个 IPv4 接口的定向广播地址（`ip | ~netmask`）和全局广播 `255.255.255.255` 各发一份。
//!   设置里指定了网卡（见 [`super::iface`]）时只发那一块的定向广播地址：全局广播会从默认路由那块出去，
//!   和"只从这块发"不符；挑中的网卡暂时没地址时退回全局广播，不至于一个包都发不出去。
//!
//! 为什么不用多播组：广播不需要任何协议栈配置，宾馆、家用路由器都放行，代价是同一个二层
//! 网络里的所有设备都能看到这份报文（里面只有设备名、系统、端口，见 [`qhand_proto::discovery`] 的"隐私"）。
//!
//! 端口上可能同时有别的程序在听（同一台机器上跑两个 Qhand 时也有）：`SO_REUSEADDR` +
//! `SO_REUSEPORT`，谁都能收。

use std::io;
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};

use qhand_proto::discovery::{DISCOVERY_PORT, MAX_PACKET};
use socket2::{Domain, Protocol, Socket, Type};
use tokio::net::UdpSocket;

/// 广播的目的端口
pub const PORT: u16 = DISCOVERY_PORT;

/// 绑好的广播 socket
pub struct Broadcast {
    sock: UdpSocket,
    /// 发的时候用：所有接口的定向广播地址 + 全局广播
    targets: Vec<SocketAddr>,
}

impl Broadcast {
    /// 绑定发现端口并准备好广播。`iface`：只从这块网卡发（接口名，见 [`super::iface`]）；
    /// `None`：所有能用的网卡都发
    pub async fn bind(iface: Option<&str>) -> io::Result<Self> {
        let sock = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
        sock.set_reuse_address(true)?;
        // macOS / Linux 都有：同一台机器上第二次打开也能收到广播
        #[cfg(all(unix, not(target_os = "solaris")))]
        let _ = sock.set_reuse_port(true);
        sock.set_broadcast(true)?;
        sock.set_nonblocking(true)?;
        let addr: SocketAddr = SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, PORT).into();
        sock.bind(&addr.into())?;
        let std_sock: std::net::UdpSocket = sock.into();
        let sock = UdpSocket::from_std(std_sock)?;
        Ok(Self {
            sock,
            targets: targets(iface),
        })
    }

    /// 收一个包（谁发的、内容）
    pub async fn recv(&self, buf: &mut [u8]) -> io::Result<(usize, SocketAddr)> {
        self.sock.recv_from(buf).await
    }

    /// 把一份报文发给所有接口的广播地址
    pub async fn send(&self, packet: &[u8]) {
        // 一个地址失败不影响别的（例如某个接口刚好断开了）
        for target in &self.targets {
            let _ = self.sock.send_to(packet, *target).await;
        }
    }
}

/// 要发到哪些地址：每块能用网卡的定向广播地址；没指定网卡时外加全局广播（老口径）。
///
/// 指定了网卡（[`super::iface`]）就只留那一块的定向广播地址：`255.255.255.255` 会从默认路由
/// 那块网卡出去，"只从这块发"就名不副实了。挑中的网卡暂时没有地址（刚插上网线、DHCP 还没下来）
/// 时退回全局广播，总比一个包都不发强
fn targets(iface: Option<&str>) -> Vec<SocketAddr> {
    let global = SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::BROADCAST, PORT));
    let mut out: Vec<SocketAddr> = Vec::new();
    for item in super::iface::list() {
        if !item.usable {
            continue;
        }
        if let Some(want) = iface {
            if item.name != want {
                continue;
            }
        }
        let Some(bcast) = item.broadcast else {
            continue;
        };
        let target = SocketAddr::V4(SocketAddrV4::new(bcast, PORT));
        if !out.contains(&target) {
            out.push(target);
        }
    }
    if out.is_empty() {
        out.push(global);
    } else if iface.is_none() {
        // 不挑网卡：全局广播也算一份（有些路由、容器网络只认它）
        out.push(global);
    }
    out
}

/// 收包用的缓冲区大小
pub const BUF: usize = MAX_PACKET;
