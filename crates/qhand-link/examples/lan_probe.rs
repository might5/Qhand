//! 临时探针：直接调 lan::dial 复现局域网直连，打印卡在哪一步。

use std::time::Instant;

fn main() {
    let addr: std::net::SocketAddr = std::env::args()
        .nth(1)
        .expect("用法: lan_probe <ip:port>")
        .parse()
        .expect("地址格式不对");
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let t = Instant::now();
        match qhand_link::lan::dial(addr).await {
            Ok(mut link) => {
                println!(
                    "[OK] QUIC 握手完成，耗时 {:?}，远端 {}",
                    t.elapsed(),
                    link.conn().remote_address()
                );
                match link.boot(1, b"probe").await {
                    Ok(()) => println!("[OK] 引导流已发送"),
                    Err(e) => println!("[FAIL] 引导流发送失败: {e:#}"),
                }
            }
            Err(e) => println!("[FAIL] dial 失败，耗时 {:?}: {e:#}", t.elapsed()),
        }
    });
}
