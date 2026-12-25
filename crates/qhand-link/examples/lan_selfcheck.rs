//! 临时诊断探针：连本机 Qhand 的局域网端口，用于在能读到 host 端日志的机器上复现"局域网直连 0 帧"。
//! 用法：lan_selfcheck <addr> <controller-key-base64> [pairing] [view-index,...]

use std::sync::Arc;
use std::time::Duration;

use qhand_link::controller::{ConnectOptions, ControllerService, SessionEvent, SessionUi, UiClosed};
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
    let filter = tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| {
        tracing_subscriber::EnvFilter::new(
            "debug,quinn=warn,quinn_proto=warn,quinn_udp=warn,rustls=warn,ureq=warn,ureq_proto=warn",
        )
    });
    let _ = tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(std::io::stderr)
        .try_init();
    let mut args = std::env::args().skip(1);
    let addr: std::net::SocketAddr = args.next().expect("addr").parse().unwrap();
    let key = args.next().expect("controller key (base64)");
    let pairing = args.next();
    let view: Vec<u32> = args
        .next()
        .map(|v| v.split(',').filter_map(|x| x.trim().parse().ok()).collect())
        .unwrap_or_default();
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
                name: "selfcheck".into(),
                os: "macOS".into(),
            }),
            tokio::runtime::Handle::current(),
            report,
            host_online,
            identity,
        ));
        tokio::time::sleep(Duration::from_secs(3)).await;
        let mut opts = ConnectOptions::default();
        opts.pairing = pairing;
        opts.view = view
            .iter()
            .map(|i| qhand_proto::session::StreamView::display(*i as u8))
            .collect();
        let mode = std::env::var("MODE").unwrap_or_else(|_| "lan".into());
        println!("=== connect mode={mode} target={addr} pairing={:?} view={:?} ===", opts.pairing, view);
        let res = if mode == "relay" {
            let code = std::env::var("CODE").unwrap_or_default();
            svc.connect(&code, opts, Arc::new(Ui), qhand_link::controller::Frontend::Browser).await
        } else {
            svc.connect_lan(addr, opts, Arc::new(Ui), qhand_link::controller::Frontend::Browser).await
        };
        match res {
            Ok(info) => println!("[OK] 连上了: {info:?}"),
            Err(e) => println!("[FAIL] {e:#}"),
        }
        tokio::time::sleep(Duration::from_secs(15)).await;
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
        let Some(v) = T.iter().position(|&x| x == c) else { continue };
        buf = (buf << 6) | v as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
        }
    }
    out
}
