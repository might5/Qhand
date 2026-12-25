//! mDNS 广播（主通道）：把本机注册成 `_qhand._tcp` 的一个服务实例。
//!
//! 用 `mdns-sd`（纯 Rust，走同一个系统网络栈，不需要 Bonjour 的私有 API）：
//! Apple 设备、Windows、Linux 上表现一致，iOS / Android 也不用另写一套。
//!
//! TXT 里只有展示用的信息（版本、指纹、名字、系统、能力），见 [`qhand_proto::discovery`]：
//!
//! ```text
//! v=1
//! fp8=<设备指纹头 8 字节的十六进制>
//! name=<设备名>
//! os=<系统>
//! caps=<能力位图>
//! ```
//!
//! 关掉发现（[`LanDiscovery::Off`]）或者只看不发（[`LanDiscovery::ReceiveOnly`]）时
//! 整个实例都不注册（见 [`crate::discover`] 的档位处理），别人就看不见本机。

use std::collections::HashMap;
use std::net::IpAddr;

use qhand_proto::discovery::{
    DISCOVERY_VERSION, FEATURE_BUSY, FEATURE_HOST, LanPeer, MDNS_SERVICE, TXT_CAPS, TXT_FP8,
    TXT_NAME, TXT_OS, TXT_VERSION,
};
use mdns_sd::{ServiceDaemon, ServiceInfo};

use super::filter;

/// 注册好的服务实例
pub struct Advertiser {
    daemon: ServiceDaemon,
    /// 注销时用的全名（`qhand-xxxx._qhand._tcp.local.`）
    fullname: String,
}

impl Advertiser {
    /// 把本机注册出去。`ips`：本机的 IPv4 地址（没有的话 mDNS 只能报域名，
    /// 对方解析不到地址，但广播通道还能用）
    pub fn start(me: &LanPeer, ips: &[IpAddr], caps: u8) -> Result<Self, mdns_sd::Error> {
        let daemon = ServiceDaemon::new()?;
        let host = format!("qhand-{}.local.", filter::hex(&me.fp8));
        let mut props: HashMap<String, String> = HashMap::new();
        props.insert(TXT_VERSION.to_string(), DISCOVERY_VERSION.to_string());
        props.insert(TXT_FP8.to_string(), filter::hex(&me.fp8));
        props.insert(TXT_NAME.to_string(), me.name.clone());
        props.insert(TXT_OS.to_string(), me.os.clone());
        props.insert(TXT_CAPS.to_string(), caps.to_string());
        let info = ServiceInfo::new(
            MDNS_SERVICE,
            // 实例名：同一台设备换了名字也还是同一个实例（认设备靠 fp8，不靠名字）
            &format!("qhand-{}", filter::hex(&me.fp8)),
            &host,
            ips,
            me.port,
            props,
        )?;
        let fullname = info.get_fullname().to_string();
        daemon.register(info)?;
        Ok(Self { daemon, fullname })
    }
}

impl Drop for Advertiser {
    /// 注销（`goodbye` 报文）：别人不用等 TTL 过期
    fn drop(&mut self) {
        let _ = self.daemon.unregister(&self.fullname);
        let _ = self.daemon.shutdown();
    }
}

/// 能力位图：被控端在跑着才算"能被连"，正在被控制算"忙"
pub fn caps(serving: bool, busy: bool) -> u8 {
    let mut caps = 0;
    if serving {
        caps |= FEATURE_HOST;
    }
    if busy {
        caps |= FEATURE_BUSY;
    }
    caps
}
