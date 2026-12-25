//! 被控端的局域网入口：没有中转服务器也能连进来（见 [`crate::lan`]）。
//!
//! 和连服务器的那条路（[`super::run`]）是并行的两条：服务器那条照旧跑着，局域网上有人直接连过来，
//! 就走同一个会话（`super::run` 的 `session`）。档位是 [`LanDiscovery::Off`] 时把端口一起关掉：
//! 不广播、不浏览、也不留一个没人知道的监听端口。

use std::sync::Arc;

use qhand_proto::discovery::LanDiscovery;
use tokio::sync::{Mutex, watch};
use tracing::{debug, info, warn};

use crate::lan::{LanHost, Session};
use crate::tasks::OwnedTask;

/// 局域网入口：跟着 [`LanDiscovery`] 的档位开、关 QUIC 端口。
///
/// 档位不是 `off` 就听端口：`receive-only` 也听（只是不广播自己，知道 `ip:端口` 的人手输就能连进来），
/// 端口默认固定（见 `client` 的 `config::lan_port`），所以对方没开"被发现"也照样直连。只有 `off`
/// 什么都不留：不广播、不浏览、不留端口。
pub struct LanServe {
    /// 有新控制端连进来时开始一个会话（和 `super::run` 的 `session` 一样）
    session: Session,
    /// 要听的端口（0：由系统挑）：外部改这个 watch 的值，按新端口重起
    port: Mutex<watch::Receiver<u16>>,
    /// 本机现在的档位：外部改这个 watch 的值，端口跟着开、关
    mode: Mutex<watch::Receiver<LanDiscovery>>,
    /// 现在开着的那一份（起它时配的端口 + 入口；`None`：现在不听）；发现层公告的是它真正听的端口
    host: Mutex<Option<(u16, LanHost)>>,
    /// 端口变了（`None`：现在不听）：发现层据此重新公告本机
    ports: watch::Sender<Option<u16>>,
}

impl LanServe {
    /// 开起来：档位要听的时候立刻听端口（`port` 是配置里那个端口，0 表示交给系统挑）
    pub fn start(
        session: Session,
        mode: watch::Receiver<LanDiscovery>,
        port: watch::Receiver<u16>,
    ) -> (Arc<Self>, OwnedTask<()>) {
        let (ports, _) = watch::channel(None);
        let serve = Arc::new(Self {
            session,
            port: Mutex::new(port),
            mode: Mutex::new(mode),
            host: Mutex::new(None),
            ports,
        });
        let task = OwnedTask(tokio::spawn(apply(Arc::clone(&serve))));
        (serve, task)
    }

    /// 端口变了会收到新值（`None`：现在不听）
    pub fn ports(&self) -> watch::Receiver<Option<u16>> {
        self.ports.subscribe()
    }

    /// 现在的 QUIC 端口（`None`：现在不听，发现层也就不会公告本机）
    pub async fn port(&self) -> Option<u16> {
        self.host.lock().await.as_ref().map(|(_, h)| h.port())
    }

    /// 本机用户断开了所有控制端（托盘菜单）：局域网上连着的也一样断开
    pub async fn kick_all(&self, reason: qhand_proto::session::ByeReason) {
        if let Some((_, host)) = self.host.lock().await.as_ref() {
            host.kick_all(reason);
        }
    }

    /// 本机用户只断开这一个控制端：局域网上那条若是它，就只断它；别的不受影响。
    /// 返回是否在局域网上找到了这个会话（找不到说明它不是从局域网连进来的）
    pub async fn kick(&self, session_id: u64, reason: qhand_proto::session::ByeReason) -> bool {
        match self.host.lock().await.as_ref() {
            Some((_, host)) => host.kick(session_id, reason),
            None => false,
        }
    }
}

/// 盯着档位和端口：该听的时候听，不该听的时候关掉，端口换了按新的重起
async fn apply(serve: Arc<LanServe>) {
    let mut mode = serve.mode.lock().await.clone();
    let mut configured = serve.port.lock().await.clone();
    loop {
        // 公告只有完整档才做，但"能不能被连"到 `receive-only` 也留着：那种档位只是不广播自己
        let want = mode.borrow_and_update().listening();
        let port = *configured.borrow_and_update();
        let mut host = serve.host.lock().await;
        let restart = match host.as_ref() {
            None => want,
            // 设置里把端口改了：按新端口重起（端口固定，别人手输的地址才对得上）
            Some((started, _)) => !want || *started != port,
        };
        if restart {
            if host.take().is_some() {
                debug!("lan host stopped");
            }
            if want {
                match LanHost::start(crate::lan::Options {
                    session: serve.session.clone(),
                    port,
                }) {
                    Ok(started) => {
                        info!(port = started.port(), "lan host listening");
                        *host = Some((port, started));
                    }
                    // 端口开不出来（极少见：没有可用的 UDP socket）：局域网直连不可用，中转照常
                    Err(e) => warn!("can't serve LAN controllers: {e:#}"),
                }
            }
        }
        let live = host.as_ref().map(|(_, h)| h.port());
        drop(host);
        serve.ports.send_if_modified(|p| {
            let changed = *p != live;
            *p = live;
            changed
        });
        // 档位、配置的端口，哪个变了都重新判一次
        let mut gone = false;
        tokio::select! {
            r = mode.changed() => gone = r.is_err(),
            r = configured.changed() => gone = gone || r.is_err(),
        }
        if gone {
            // 外部不再持有发送端：没人会再改档位和端口了，端口关掉
            *serve.host.lock().await = None;
            serve.ports.send_replace(None);
            return;
        }
    }
}
