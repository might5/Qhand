//! UDP 广播（兜底通道）。
//!
//! mDNS 被路由器、访客网络、虚拟网卡挡掉的时候，还能靠它看见设备：
//!
//! * 监听 `0.0.0.0:48015`（[`DISCOVERY_PORT`]），收别的设备的 [`LanMsg`]；
//! * 向每个 IPv4 接口的定向广播地址（`ip | ~netmask`）和全局广播 `255.255.255.255` 各发一份。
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
    /// 绑定发现端口并准备好广播
    pub async fn bind() -> io::Result<Self> {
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
            targets: targets(),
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

/// 要发到哪些地址：每个 IPv4 接口的定向广播地址，外加全局广播
fn targets() -> Vec<SocketAddr> {
    let mut out = vec![SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::BROADCAST, PORT))];
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return out;
    };
    for iface in ifaces {
        let if_addrs::IfAddr::V4(v4) = iface.addr else {
            continue;
        };
        // 回环、链路本地（169.254/16，没拿到地址的网卡）不用发
        if v4.ip.is_loopback() || v4.ip.is_link_local() {
            continue;
        }
        let mask = u32::from(v4.netmask);
        if mask == 0 || mask == u32::MAX {
            continue;
        }
        let bcast = Ipv4Addr::from(u32::from(v4.ip) | !mask);
        let target = SocketAddr::V4(SocketAddrV4::new(bcast, PORT));
        if !out.contains(&target) {
            out.push(target);
        }
    }
    out
}

/// 收包用的缓冲区大小
pub const BUF: usize = MAX_PACKET;
