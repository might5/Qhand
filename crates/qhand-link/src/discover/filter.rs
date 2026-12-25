//! 比较与清理：把两条通道（mDNS、UDP 广播）看见的设备并成一张表。
//!
//! 同一台设备两条通道上都会出现，按 [`LanPeer::fp8`] 认人：
//!
//! * 新来的：加进表里，通知界面；
//! * 已经在表里的：只更新名字、能力、地址（地址变了说明换了网络）；
//! * 太久没消息的：删掉（发现是尽力而为的，没有"断开"这回事，只有超时）。
//!
//! 本机自己的广播（从别的接口绕回来）按 [`Self::is_me`] 丢掉。

use std::time::{Duration, Instant};

use qhand_proto::discovery::LanPeer;
use sha2::{Digest, Sha256};

/// 多久没有它的消息就当它走了：mDNS 的 TTL 和广播的周期都比它短
pub const PEER_TIMEOUT: Duration = Duration::from_secs(20);

/// 本机身份公钥（SHA-256）的头 8 字节：局域网上认设备用它。
///
/// 它不是秘密（连上之后对方本来就能看到公钥），也不够用来做任何事（连它要过端到端握手）。
pub fn fingerprint(public: &[u8; 32]) -> [u8; 8] {
    let digest = Sha256::digest(public);
    let mut fp = [0u8; 8];
    fp.copy_from_slice(&digest[..8]);
    fp
}

/// 指纹的十六进制形式（mDNS 的 TXT 里用）
pub fn hex(fp8: &[u8; 8]) -> String {
    let mut s = String::with_capacity(16);
    for b in fp8 {
        s.push_str(&format!("{b:02x}"));
    }
    s
}

/// 从十六进制读回来（mDNS 的 TXT 里读）
pub fn parse_hex(s: &str) -> Option<[u8; 8]> {
    let s = s.trim();
    if s.len() != 16 {
        return None;
    }
    let mut out = [0u8; 8];
    for (i, chunk) in s.as_bytes().chunks(2).enumerate() {
        let hi = (chunk[0] as char).to_digit(16)?;
        let lo = (chunk[1] as char).to_digit(16)?;
        out[i] = (hi * 16 + lo) as u8;
    }
    Some(out)
}

/// 表里的一台设备
#[derive(Debug, Clone)]
pub struct Entry {
    /// 它的名字、系统、端口、能力
    pub peer: LanPeer,
    /// 最近一次在哪个地址上看见它
    pub addr: std::net::SocketAddr,
    /// 最近一次看见它的时间
    pub seen: Instant,
    /// mDNS（[`crate::discover::browse`]）
    pub mdns: bool,
    /// UDP 广播（[`crate::discover::broadcast`]）
    pub udp: bool,
}

/// 并进表里的结果
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Merged {
    /// 新设备（界面要加一行）
    Added,
    /// 已经在表里，但名字、能力或地址变了（界面要改这一行）
    Changed,
    /// 没有变化（只刷新了时间）
    Same,
}

impl Entry {
    /// 我是这台设备吗
    pub fn is_me(&self, me: &[u8; 8]) -> bool {
        &self.peer.fp8 == me
    }
}

/// 一条看见的记录并进表里。返回有没有变化（有变化时界面要跟着更新）
pub fn merge(
    table: &mut std::collections::HashMap<[u8; 8], Entry>,
    peer: LanPeer,
    addr: std::net::SocketAddr,
    mdns: bool,
    udp: bool,
) -> Merged {
    let now = Instant::now();
    match table.get_mut(&peer.fp8) {
        Some(old) => {
            let changed = old.peer.name != peer.name
                || old.peer.os != peer.os
                || old.peer.caps != peer.caps
                || old.addr != addr;
            old.peer = peer;
            old.addr = addr;
            old.seen = now;
            old.mdns |= mdns;
            old.udp |= udp;
            if changed {
                Merged::Changed
            } else {
                Merged::Same
            }
        }
        None => {
            table.insert(
                peer.fp8,
                Entry {
                    peer,
                    addr,
                    seen: now,
                    mdns,
                    udp,
                },
            );
            Merged::Added
        }
    }
}

/// 删掉太久没有消息的设备，返回删掉了几个
pub fn expire(table: &mut std::collections::HashMap<[u8; 8], Entry>, timeout: Duration) -> usize {
    let before = table.len();
    table.retain(|_, e| e.seen.elapsed() < timeout);
    before - table.len()
}
