//! 局域网发现：同一局域网里的 Qhand 互相看见对方，不经过中转服务器。
//!
//! 这里只有消息格式和常量，不碰网络（收发在 `qhand_link::discover`）。两条通道说的是同一件事，
//! 一条是 mDNS（`_qhand._tcp`，主通道：系统级缓存、Apple 设备上的 Bonjour 走的是同一条路），
//! 一条是 UDP 广播（兜底：mDNS 被网络设备挡掉时还能看见）。两条通道发现的设备进同一张表，
//! 按 [`LanPeer::fp8`] 去重。
//!
//! # 载荷（UDP 广播、mDNS 的 TXT 之外的整段）
//!
//! ```text
//! MAGIC "QHLN"（4 字节）| 版本（1 字节，[`DISCOVERY_VERSION`]）| CBOR（[`LanMsg`]）
//! ```
//!
//! 版本不一致的直接丢掉：发现是尽力而为的，不认识的报文不值得报错。
//!
//! # 隐私
//!
//! 广播里的名字是本机名称（用户在"关于"里看到的那个），和连上之后对端本来就会看到的一样；
//! 不带控制码、不带密钥、不带任何文件信息。发现关掉之后一个字节都不发（见 [`LanDiscovery`]）。
//!
//! # 兼容规则
//!
//! 和 [`crate::signal`] 一样：枚举变体、字段都有显式编号（`#[n(…)]`），编号发布之后不能改、不能复用。
//! 加字段只能加带 `#[cbor(default)]` 的字段；变体不认识就跳过整条消息。

use minicbor::{Decode, Encode};
use serde::{Deserialize, Serialize};

/// 局域网发现的协议版本（报文第二字节）
pub const DISCOVERY_VERSION: u8 = 1;

/// 报文的魔数：不是这个开头的 UDP 包一律不理（别的程序、别的版本的噪声）
pub const DISCOVERY_MAGIC: [u8; 4] = *b"QHLN";

/// 发现用的 UDP 端口：广播发到这个端口，监听也在这个端口
pub const DISCOVERY_PORT: u16 = 48015;

/// mDNS 的服务类型（`_qhand._tcp`）：控制端按它浏览，被控端注册
pub const MDNS_SERVICE: &str = "_qhand._tcp.local.";

/// mDNS TXT 里 `v` 键：协议版本（字符串形式，mDNS 的 TXT 只能是字符串）
pub const TXT_VERSION: &str = "v";
/// mDNS TXT 里 `fp8` 键：设备指纹的前 8 字节（16 位小写十六进制）
pub const TXT_FP8: &str = "fp8";
/// mDNS TXT 里 `name` 键：设备名
pub const TXT_NAME: &str = "name";
/// mDNS TXT 里 `os` 键：操作系统
pub const TXT_OS: &str = "os";
/// mDNS TXT 里 `caps` 键：能力位图（[`FEATURE_HOST`] / [`FEATURE_BUSY`]）
pub const TXT_CAPS: &str = "caps";

/// 这条记录的设备可以被连（被控端在跑着）
pub const FEATURE_HOST: u8 = 1;
/// 这台设备正在被控制（控制端连它之前应当提示）
pub const FEATURE_BUSY: u8 = 1 << 1;

/// 局域网直连的 ALPN：和中转（`qhand/1`）、打洞直连（`qhand-direct/1`）都不同，
/// 走的是另一套证书校验（局域网不认证书，只认端到端握手，见 `qhand_link::lan`）
pub const LAN_ALPN: &[u8] = b"qhand-lan/1";

/// 发现的最长名字的字节数：广播包要装进一个 MTU 里，太长的名字截断
pub const MAX_NAME: usize = 64;

/// 一条广播报文最多多少字节（超过的丢掉：不该有那么大的）
pub const MAX_PACKET: usize = 1200;

/// 局域网发现的档位（设置里的 `lan_discovery`）。
///
/// 三档都要能随时切换，切了马上生效（见 `qhand_link::discover`）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum LanDiscovery {
    /// 整个关掉：不广播、不浏览、不监听，一个字节都不发（设置里写作 `off`）
    Off,
    /// 只看不发：能看见别人，但别人看不见本机（被控端只连出去，不做被连方）
    ReceiveOnly,
    /// 完整（默认）：既广播自己，也浏览别人
    #[default]
    Full,
}

impl LanDiscovery {
    /// 设置文件里写的值（`off` / `receive-only` / `full`）
    pub fn as_str(self) -> &'static str {
        match self {
            LanDiscovery::Off => "off",
            LanDiscovery::ReceiveOnly => "receive-only",
            LanDiscovery::Full => "full",
        }
    }

    /// 从设置文件读（旧配置里没有这一项时是 [`LanDiscovery::Full`]）
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim().to_ascii_lowercase().as_str() {
            "off" | "none" | "false" | "0" => Some(LanDiscovery::Off),
            "receive-only" | "receive_only" | "receive" => Some(LanDiscovery::ReceiveOnly),
            "full" | "on" | "true" | "1" => Some(LanDiscovery::Full),
            _ => None,
        }
    }

    /// 要浏览 / 监听别人的广播吗
    pub fn browsing(self) -> bool {
        self != LanDiscovery::Off
    }

    /// 要把自己广播出去吗（只有完整档才公告；公告里带着局域网入口的端口）
    pub fn advertising(self) -> bool {
        self == LanDiscovery::Full
    }

    /// 要开局域网入口的端口吗（听别人连进来）。
    ///
    /// `receive-only` 也听：不公告，但知道地址和端口的人手输就能连（配对码照旧），
    /// 这也是"对方没开被发现时手输地址直连"的那条路。只有 `off` 什么都不留。
    pub fn listening(self) -> bool {
        self != LanDiscovery::Off
    }
}

/// 一台局域网里看得见的设备
#[derive(Debug, Clone, PartialEq, Eq, Encode, Decode)]
pub struct LanPeer {
    /// 设备指纹的头 8 字节（本机身份的 SHA-256，见 `qhand_link::discover::fingerprint`）：
    /// 同一个设备在两条通道上都看得见时靠它去重
    #[cbor(n(0), with = "minicbor::bytes")]
    pub fp8: [u8; 8],
    /// 设备名（本机名称）
    #[n(1)]
    pub name: String,
    /// 操作系统（仅用于展示）
    #[n(2)]
    pub os: String,
    /// QUIC 端口：连它的时候用这个端口（发现报文的来源地址 + 这个端口）
    #[n(3)]
    pub port: u16,
    /// 能力位图（[`FEATURE_HOST`] / [`FEATURE_BUSY`]）
    #[n(4)]
    pub caps: u8,
}

impl LanPeer {
    /// 这台设备可以被连吗
    pub fn is_host(&self) -> bool {
        self.caps & FEATURE_HOST != 0
    }

    /// 这台设备正在被控制吗
    pub fn is_busy(&self) -> bool {
        self.caps & FEATURE_BUSY != 0
    }
}

/// 局域网上的一台设备，以及它最近一次是在哪个地址上被看见的
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Seen {
    /// 看见的设备
    pub peer: LanPeer,
    /// 从哪个地址发来的（广播通道：直接连它；mDNS 通道：记录里解析出来的地址）
    pub addr: std::net::SocketAddr,
}

/// 局域网发现的消息
#[derive(Debug, Clone, Encode, Decode)]
pub enum LanMsg {
    /// 我在这里（周期广播、应答别人的 [`LanMsg::Ask`]）
    #[n(1)]
    Announce(#[n(0)] LanPeer),
    /// 有人在问"都有谁"：收到的人马上 [`LanMsg::Announce`] 一次（本机刚打开面板时用，不用等下一个周期）
    #[n(2)]
    Ask,
    /// 我走了（正常退出时发一次，别人不用等超时）
    #[n(3)]
    Bye {
        #[cbor(n(0), with = "minicbor::bytes")]
        fp8: [u8; 8],
    },
}

impl LanMsg {
    /// 编码成可以直接发出去的 UDP 载荷（魔数 + 版本 + CBOR）
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(32 + self.body_len());
        out.extend_from_slice(&DISCOVERY_MAGIC);
        out.push(DISCOVERY_VERSION);
        minicbor::encode(self, &mut out).expect("writing to a Vec can't fail");
        out
    }

    /// 字节数的粗略估计（给 `with_capacity` 用，不要求准）
    fn body_len(&self) -> usize {
        match self {
            LanMsg::Announce(p) => p.name.len() + p.os.len() + 24,
            LanMsg::Ask => 2,
            LanMsg::Bye { .. } => 12,
        }
    }

    /// 从收到的 UDP 载荷解码。魔数或版本不对、解不出来都返回 `None`（发现是尽力而为的，
    /// 别人的包、别的版本的包直接丢掉，记日志都嫌吵）
    pub fn decode(buf: &[u8]) -> Option<LanMsg> {
        if buf.len() <= 5 || buf.len() > MAX_PACKET {
            return None;
        }
        if buf[..4] != DISCOVERY_MAGIC {
            return None;
        }
        if buf[4] != DISCOVERY_VERSION {
            return None;
        }
        minicbor::decode(&buf[5..]).ok()
    }
}

/// 把名字截到 [`MAX_NAME`] 字节（不能从中间切断一个 UTF-8 字符）
pub fn clamp_name(name: &str) -> String {
    if name.len() <= MAX_NAME {
        return name.to_string();
    }
    let mut end = MAX_NAME;
    while end > 0 && !name.is_char_boundary(end) {
        end -= 1;
    }
    name[..end].to_string()
}
