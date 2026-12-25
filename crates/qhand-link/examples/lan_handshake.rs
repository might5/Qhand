//! 临时探针 v2：完整走一遍局域网直连的端到端握手，打印被控端给出的确切拒绝原因。

use std::time::Instant;

use qhand_link::secure::{Identity, InitiatorParams, initiate, unhex32};
use qhand_proto::handshake::ControllerIntro;
use qhand_proto::session::{Codec, QualitySettings};

fn intro() -> ControllerIntro {
    ControllerIntro {
        version: qhand_proto::SESSION_VERSION,
        name: "probe".into(),
        os: "macos".into(),
        settings: QualitySettings {
            fps: 60,
            bitrate_kbps: 8000,
            max_short: 1080,
            adaptive: true,
            codec: Codec::H264,
            draw_cursor: false,
            manual_codec: false,
        },
        audio: false,
        view: Vec::new(),
        privacy: false,
        route: None,
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let addr: std::net::SocketAddr = args.next().expect("ip:port").parse().unwrap();
    let my_private = args.next().expect("本端控制端私钥(base64)");
    let host_key_hex = args.next().filter(|s| !s.is_empty() && s != "-");
    let pairing = args.next().filter(|s| !s.is_empty() && s != "-");

    let priv_bytes = base64_32(&my_private);
    let me = Identity::from_private(priv_bytes);
    println!("本端控制端公钥: {}", qhand_link::secure::hex(me.public()));
    let host_key = host_key_hex.map(|h| unhex32(&h).expect("hostKey 不是 32 字节 hex"));
    if let Some(k) = &host_key {
        println!(
            "按已知设备连（Pattern::Known），记下的被控端公钥: {}",
            qhand_link::secure::hex(k)
        );
    }
    if let Some(p) = &pairing {
        println!("带配对码: {p}");
    }

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let t = Instant::now();
        let mut link = match qhand_link::lan::dial(addr).await {
            Ok(l) => l,
            Err(e) => {
                println!("[FAIL-1] QUIC 都连不上: {e:#}");
                return;
            }
        };
        println!("[OK] QUIC 握手完成 {:?}", t.elapsed());

        let session_id = 0x5eed_0000_0000_0001u64;
        let (init, first) = match initiate(InitiatorParams {
            code: 0,
            me: &me,
            host_key,
            pairing: pairing.as_deref(),
            intro: &intro(),
        }) {
            Ok(v) => v,
            Err(e) => {
                println!("[FAIL-2] 生成本端握手消息失败: {e:#}");
                return;
            }
        };
        if let Err(e) = link.boot(session_id, &first).await {
            println!("[FAIL-3] 引导流发送失败: {e:#}");
            return;
        }
        println!("[OK] 引导流已发送");

        let router = link.router().clone();
        let conn = link.conn().clone();
        match qhand_link::controller::establish_lan(&router, &conn, session_id, init).await {
            Ok(est) => {
                println!("[OK] 端到端握手完成 {:?}", t.elapsed());
                println!("     被控端公钥: {}", qhand_link::secure::hex(&est.peer));
                println!("     安全码: {}", est.safety);
            }
            Err(e) => println!("[FAIL-4] 端到端握手失败 {:?}: {e:#}", t.elapsed()),
        }
    });
}

fn base64_32(s: &str) -> [u8; 32] {
    const T: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = Vec::new();
    let mut acc = 0u32;
    let mut bits = 0;
    for c in s.bytes() {
        if c == b'=' {
            break;
        }
        let v = T.iter().position(|&t| t == c).expect("非法 base64") as u32;
        acc = (acc << 6) | v;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
        }
    }
    out.try_into().expect("私钥不是 32 字节")
}
