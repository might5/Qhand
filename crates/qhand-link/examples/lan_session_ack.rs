//! 临时探针 v5：connect_lan 之后按真实客户端的做法解析画面包头并确认（Ack），
//! 观察被控端是否持续出帧、出的是什么编码/尺寸/关键帧、码流多大。

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use qhand_link::controller::{ConnectOptions, ControllerService, SessionEvent, SessionUi, UiClosed};
use qhand_link::net::{LinkConfig, Trust};
use qhand_link::secure::Identity;
use qhand_proto::media::{Kind, VideoHeader};

struct Ui {
    svc: Mutex<Option<Arc<ControllerService>>>,
    sid: AtomicU32,
    frames: AtomicU32,
    bytes: AtomicU32,
    start: Instant,
}

impl SessionUi for Ui {
    fn packet(&self, packet: Vec<u8>) -> Result<(), UiClosed> {
        let kind = Kind::of(&packet);
        let n = packet.len() as u32;
        self.bytes.fetch_add(n, Ordering::Relaxed);
        match kind {
            Some(Kind::Video) => {
                let idx = self.frames.fetch_add(1, Ordering::Relaxed) + 1;
                let h = VideoHeader::decode_any(&packet);
                if let Some(h) = h {
                    println!(
                        "[video #{idx}] seq={} stream={} key={} codec={:?} {}x{} {}B ({:.1}ms)",
                        h.seq,
                        h.stream,
                        h.key,
                        h.codec,
                        h.width,
                        h.height,
                        n,
                        self.start.elapsed().as_secs_f64() * 1000.0
                    );
                    let sid = self.sid.load(Ordering::Relaxed);
                    if sid != 0 {
                        let guard = self.svc.lock().unwrap();
                        if let Some(svc) = guard.as_ref() {
                            if let Err(e) = svc.ack(sid, h.stream, h.seq) {
                                println!("[ack fail] {e:?}");
                            }
                        }
                    }
                } else {
                    println!("[video #{idx}] 头解析失败 {n}B");
                }
            }
            Some(Kind::Cursor) => println!("[cursor] {n}B"),
            Some(Kind::Audio) => {}
            None => println!("[unknown] {n}B"),
        }
        Ok(())
    }

    fn event(&self, event: SessionEvent) -> Result<(), UiClosed> {
        let t = self.start.elapsed().as_secs_f64() * 1000.0;
        match &event {
            SessionEvent::Stats {
                fps,
                kbps,
                frames,
                width,
                height,
                stall_pct,
                rtt_ms,
                ..
            } => println!(
                "[stats {t:.0}ms] fps={fps:.1} kbps={kbps:.0} frames={frames} {width}x{height} stall={stall_pct:.1}% rtt={rtt_ms:?}"
            ),
            _ => println!("[event {t:.1}ms] {event:?}"),
        }
        Ok(())
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let addr: std::net::SocketAddr = args.next().expect("addr").parse().unwrap();
    let key = args.next().expect("controller key (base64)");
    let secs: u64 = args
        .next()
        .map(|s| s.parse().unwrap())
        .unwrap_or(25);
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
        tokio::time::sleep(Duration::from_secs(3)).await;
        let ui = Arc::new(Ui {
            svc: Mutex::new(Some(svc.clone())),
            sid: AtomicU32::new(0),
            frames: AtomicU32::new(0),
            bytes: AtomicU32::new(0),
            start: Instant::now(),
        });
        let opts = ConnectOptions::default();
        println!("=== connect_lan {addr} ===");
        match svc
            .connect_lan(addr, opts, ui.clone() as Arc<dyn SessionUi>, qhand_link::controller::Frontend::Browser)
            .await
        {
            Ok(info) => {
                ui.sid.store(info.sid, Ordering::Relaxed);
                println!("[OK] sid={} info={info:?}", info.sid);
            }
            Err(e) => println!("[FAIL] {e:#}"),
        }
        tokio::time::sleep(Duration::from_secs(secs)).await;
        println!(
            "=== 汇总：{} 帧 / {} 字节 / {:.0}s ===",
            ui.frames.load(Ordering::Relaxed),
            ui.bytes.load(Ordering::Relaxed),
            ui.start.elapsed().as_secs_f64()
        );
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
