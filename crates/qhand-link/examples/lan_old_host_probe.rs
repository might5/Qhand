//! 临时探针 v1：模拟"老版本被控端"拒绝控制端时的样子——引导流读到了，连接却一句话不说直接关掉
//! （老版本是在 `secure::respond` 判出不该放行后直接把错误往上抛，拒绝理由那一帧跟着流一起没了）。
//! 用来验证控制端遇到这种"哑着关门"的对方时，能不能认出"这是要配对码"，而不是只报 connection lost。
//! 用法：lan_old_host_probe <port>，配合 lan_session 用。

use std::sync::Arc;

use qhand_link::host::Incoming;
use qhand_link::lan::{LanHost, Options};

fn main() {
    let port: u16 = std::env::args()
        .nth(1)
        .unwrap_or_else(|| "61000".into())
        .parse()
        .unwrap();

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let session: qhand_link::lan::Session = Arc::new(move |inc: Incoming| {
            Box::pin(async move {
                // 老版本：不给任何理由，直接关（error_code 0、reason 空——和实测日志里的一模一样）
                println!(
                    "[old-host] {} 连进来（会话 {:#x}）：一句话不说，直接关掉",
                    inc.peer.ip, inc.session_id
                );
                inc.conn.close(0u32.into(), b"");
                inc.conn.closed().await;
            })
        });
        let host = LanHost::start(Options { session, port }).expect("can't listen");
        println!("[old-host] 在 0.0.0.0:{} 上听着", host.port());
        tokio::time::sleep(std::time::Duration::from_secs(3600)).await;
    });
}
