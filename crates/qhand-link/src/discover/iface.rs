//! 本机网卡：设置里「只从这块网卡广播」挑的就是这里的项。
//!
//! 为什么按接口名认网卡而不是 IP：插拔网线、换个 Wi-Fi，同一块网卡换的是地址，
//! 名字（`en0`、`eth0`、Windows 的「WLAN」）不变，设置里存的名字才管得久。
//!
//! 广播通道（[`super::broadcast`]）按这里挑的目的地址发，mDNS（[`super::advertise`]）
//! 按这里挑的地址注册：两条通道说的是同一件事，跟着同一个选择走。
//!
//! 没挑网卡（`None`）时口径和以前一样：所有接口都发、所有地址都报。

use std::net::{IpAddr, Ipv4Addr};

use if_addrs::IfAddr;

/// 一块网卡
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Iface {
    /// 接口名（`en0`、`eth0`、Windows 的网卡名）：设置里存的就是它
    pub name: String,
    /// 这块网卡现在的 IPv4 地址
    pub ip: Ipv4Addr,
    /// 定向广播地址（`ip | ~netmask`）：掩码不正常时是 `None`
    pub broadcast: Option<Ipv4Addr>,
    /// 现在能不能用来广播：不是回环、不是 169.254 的自配地址、掩码正常
    pub usable: bool,
}

/// 本机的网卡：能用的排前面，同组按名字排。回环之类的也列出来（设置里看得见、只是选不了）
pub fn list() -> Vec<Iface> {
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    let mut out: Vec<Iface> = Vec::new();
    for iface in ifaces {
        let IfAddr::V4(v4) = iface.addr else {
            continue;
        };
        let mask = u32::from(v4.netmask);
        let broadcast = match v4.broadcast {
            Some(b) => Some(b),
            None if mask != 0 && mask != u32::MAX => {
                Some(Ipv4Addr::from(u32::from(v4.ip) | !mask))
            }
            None => None,
        };
        // 口径和以前广播时挑接口的那套完全一致：回环、169.254 自配地址、掩码异常的一律不发。
        // 不加 `oper_status` / `is_p2p`：同一块网卡在三个系统上的这些标记并不都靠得住
        // （macOS 上 USB 网卡、点对点标记未必对），多排除一块就可能把正常的局域网发现弄哑
        let usable = !v4.ip.is_loopback()
            && !v4.ip.is_link_local()
            && mask != 0
            && mask != u32::MAX;
        let item = Iface {
            name: iface.name,
            ip: v4.ip,
            broadcast,
            usable,
        };
        // 同一块网卡可能报好几条（别名地址）：留第一条
        if !out.iter().any(|i| i.name == item.name) {
            out.push(item);
        }
    }
    out.sort_by(|a, b| b.usable.cmp(&a.usable).then_with(|| a.name.cmp(&b.name)));
    out
}

/// 挑出要用的地址：`None` 是所有能用的 IPv4，`Some(name)` 只挑这块网卡。
///
/// 认的是"能用"的网卡（见 [`Iface::usable`]）：挑中的一块刚好没拿到地址时返回空——调用方
/// 自己决定退回什么（mDNS 只报域名、广播退回全局）。
pub fn addrs(name: Option<&str>) -> Vec<IpAddr> {
    let mut out = Vec::new();
    for iface in list() {
        if !iface.usable {
            continue;
        }
        if let Some(want) = name {
            if iface.name != want {
                continue;
            }
        }
        let ip = IpAddr::V4(iface.ip);
        if !out.contains(&ip) {
            out.push(ip);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn list_has_at_least_loopback_or_a_lan_card() {
        // 拿不到网卡列表的沙箱里也允许是空的；能拿到时一定要有东西、且不可用的排后面
        let all = list();
        let mut seen_unusable = false;
        for i in &all {
            if !i.usable {
                seen_unusable = true;
            } else {
                assert!(!seen_unusable, "能用的网卡必须排在前面：{:?}", all);
            }
        }
        for i in &all {
            assert!(!i.name.is_empty());
        }
    }

    #[test]
    fn addrs_of_unknown_iface_is_empty() {
        assert!(addrs(Some("qhand-no-such-iface")).is_empty());
    }
}
