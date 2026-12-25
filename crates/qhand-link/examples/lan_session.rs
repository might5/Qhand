//! 临时探针 v4：用库里的 ControllerService::connect_lan 走一遍"客户端里点局域网设备"的完整路径，
//! 把返回的 SessionInfo / Problem 和会话事件原样打出来。

use std::sync::Arc;
use std::time::Duration;

use qhand_link::controller::{
    ConnectOptions, ControllerService, SessionEvent, SessionUi, UiClosed,
};
use qhand_link::net::{LinkConfig, Trust};
use qhand_link::secure::Identity;

struct Ui;

impl SessionUi for Ui {
    fn packet(&self, packet: Vec<u8>) -> Result<(), UiClosed> {
        println!("[packet] {} 字节", packet.len());
        Ok(())
    }
    fn event(&self, event: SessionEvent) -> Result<(), UiClosed> {
        println!("[event] {event:?}");
        Ok(())
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let addr: std::net::SocketAddr = args.next().expect("addr").parse().unwrap();
    let key = args.next().expect("controller key (base64)");
    let raw = base64_decode(&key);
    let identity = Identity::from_private(raw.try_into().unwrap());

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let report = Arc::new(|s: qhand_link::ServerState| println!("[server] {s:?}"));
        let host_online = Arc::new(|code: u32| println!("[hostOnline] {code}"));
        let svc = Arc::new(ControllerService::start(
            Arc::new(LinkConfig {
                server: "speedqhand.igeet.cn:4433".into(),
                trust: Trust::FirstUse(Arc::new(qhand_link::net::MemoryTrust::default())),
                name: "probe".into(),
                os: "macOS".into(),
            }),
            tokio::runtime::Handle::current(),
            report,
            host_online,
            identity,
        ));
        // 等它连上中转服务器（connect_lan 不走服务器，但要等 endpoint 就绪）
        tokio::time::sleep(Duration::from_secs(3)).await;
        let pairing = args.next().filter(|s| !s.is_empty() && s != "-");
        let host_key = args.next().filter(|s| !s.is_empty() && s != "-");
        let mut opts = ConnectOptions::default();
        opts.pairing = pairing;
        opts.host_key = host_key;
        println!("=== connect_lan {addr} ===");
        match svc
            .connect_lan(
                addr,
                opts,
                Arc::new(Ui),
                qhand_link::controller::Frontend::Browser,
            )
            .await
        {
            Ok(info) => println!("[OK] 连上了: {info:?}"),
            Err(e) => println!("[FAIL] {e:#}"),
        }
        tokio::time::sleep(Duration::from_secs(8)).await;
    });
}

fn base64_decode(s: &str) -> Vec<u8> {
    const T: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = Vec::new();
    let mut buf = 0u32;
    let mut bits = 0u32;
    for c in s.bytes() {
        if c == b'=' {
            break;
        }
        let Some(v) = T.iter().position(|&x| x == c) else {
            continue;
        };
        buf = (buf << 6) | v as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
        }
    }
    out
}
