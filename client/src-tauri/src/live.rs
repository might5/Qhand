//! 常驻的控制端链路（见 `qhand_link::console::Attached`）。
//!
//! 以前这条链路是控制台窗口的私有物：窗口一关就停（`Setup::publish` 里那个服务随之 drop），
//! 下次开窗要从头连服务器、再问一遍在线状态，界面上的状态点只能干等（"我的设备"因此每十几秒问一次）。
//!
//! 现在它跟着 App 进程走：开窗之前先跑起来（见 [`Live::start`]，由 `console_url` 触发），
//! 窗口连上来时只是个观察者——连接状态是现成的，在线状态由服务器推过来，界面不用再从"正在连接"等起。
//! 关窗之后链路再留一会儿（[`KEEP`]），这段时间里再开窗还是现成的；一直没人用就回收掉，
//! 免得托盘里只剩个图标时还一直连着中转服务器。

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use qhand_link::ServerState;
use qhand_link::console::Attached;
use qhand_link::controller::{ControllerService, HostOnline};
use qhand_link::net::Report;
use qhand_link::secure::Identity;
use qhand_link::LinkConfig;
use tauri::{AppHandle, Manager};
use tokio::runtime::Handle;
use tokio::sync::{broadcast, watch};
use tracing::info;

use crate::status::{Mode, StatusHub};
use crate::{AppState, config};

/// 控制台关掉之后链路还留多久：这段时间里再开窗，状态是现成的（不用重新连服务器、重新问一遍在线状态）
const KEEP: Duration = Duration::from_secs(10 * 60);
/// 推给控制台的「在等着的被控端上线了」：同时开着的控制台没几个，留一点余量
const ONLINE_BUFFER: usize = 16;

/// 常驻链路：一个 App 进程一条（见 [`crate::AppState::live`]）
pub struct Live {
    /// 托盘看到的状态（`AppStatus::controller`）：只在控制台开着的时候写，关窗之后留着最后那个值不动
    hub: StatusHub,
    /// 现在的链路（还没开始过、或者闲置太久被回收了的时候是 `None`）
    service: Mutex<Option<Arc<ControllerService>>>,
    /// 现在这条链路用的身份（私钥）。切回被控端时 `services.controller` 会被清掉，下次开窗可能
    /// 重新生成一把（见 `switch_services`）：身份换了这条链路就得换，不能还挂在旧钥匙上
    key: Mutex<[u8; 32]>,
    /// 连接状态：现在的值，之后每次变化都通知（见 [`Attached::watch_status`]）
    status: watch::Sender<ServerState>,
    /// 在等的被控端上线了（见 [`Attached::watch_host_online`]）
    online: broadcast::Sender<u32>,
    /// 控制台的 Tauri 命令要直接找到这个服务（解锁密码不走 JSON，见 [`crate::unlock`]）：
    /// 和 [`crate::AppState::controller`] 是同一个位置
    published: Arc<Mutex<Option<Arc<ControllerService>>>>,
    /// 控制台的连接建立 / 断开各 +1：回收任务睡醒之后看它有没有变（变了说明中间又用过）
    uses: AtomicU64,
}

impl Live {
    pub fn new(
        hub: StatusHub,
        published: Arc<Mutex<Option<Arc<ControllerService>>>>,
    ) -> Arc<Self> {
        let (status, _) = watch::channel(ServerState::Connecting);
        let (online, _) = broadcast::channel(ONLINE_BUFFER);
        Arc::new(Self {
            hub,
            service: Mutex::default(),
            key: Mutex::new([0; 32]),
            status,
            online,
            published,
            uses: AtomicU64::new(0),
        })
    }

    /// 开窗之前先把链路跑起来（见 `console_url`）：等控制台的 WebSocket 连上来时，
    /// 到服务器的连接已经在路上；上一次开窗留下的链路还在的话，这里什么都不做。
    ///
    /// 要一个 `AppHandle` 只为一件事：控制端模式的身份在 `AppState` 里（见 `switch_services`），
    /// 没切成控制端（例如只开了设置窗口）的时候身份不在，链路也就没有意义。
    ///
    /// 只能在 async 上下文里调用（[`ControllerService::start`] 要 tokio 的运行时句柄）
    pub fn start(&self, app: &AppHandle) {
        let state = app.state::<AppState>();
        let Some(identity) = state.services.lock().unwrap().controller.clone() else {
            return;
        };
        if self.running_for(identity.private()) {
            return;
        }
        // 还没起过，或者起过但用的是另一把钥匙（见 [`Self::key`]）：旧的停掉，换一条
        self.stop();
        let link = config::link();
        let key = *identity.private();
        let svc = Arc::new(start_service(
            self.hub.clone(),
            self.status.clone(),
            self.online.clone(),
            link,
            identity,
        ));
        *self.published.lock().unwrap() = Some(svc.clone());
        *self.key.lock().unwrap() = key;
        *self.service.lock().unwrap() = Some(svc);
        info!("the console link is up");
    }

    /// 现在这条链路在跑、而且用的是这把钥匙
    fn running_for(&self, key: &[u8; 32]) -> bool {
        let slot = self.service.lock().unwrap();
        slot.is_some() && *self.key.lock().unwrap() == *key
    }

    /// 控制台连上来了（[`crate::console`]）：这一次开窗算"用过"，回收任务据此不再动它
    fn touch(&self) {
        self.uses.fetch_add(1, Ordering::AcqRel);
    }

    /// 控制台走了：链路再留 [`KEEP`]，这期间又开窗就接着用，一直没人用就回收
    fn keep(self: &Arc<Self>) {
        let epoch = self.uses.fetch_add(1, Ordering::AcqRel) + 1;
        let live = self.clone();
        tauri::async_runtime::spawn(async move {
            tokio::time::sleep(KEEP).await;
            // 睡着的这段时间里又开过窗：这次不算闲置，等下一次关窗再计
            if live.uses.load(Ordering::Acquire) != epoch {
                return;
            }
            live.stop();
            info!("the console link has been idle, stopped it");
        });
    }

    /// 停掉链路（回收、退出）：Drop 即中止连接、断开到中转服务器的 WebSocket
    fn stop(&self) {
        let old = self.service.lock().unwrap().take();
        if old.is_none() {
            return;
        }
        *self.published.lock().unwrap() = None;
        *self.key.lock().unwrap() = [0; 32];
        self.status.send_replace(ServerState::Connecting);
        drop(old);
    }
}

/// 起一个控制端服务，把它的三件套接进来：连接状态（托盘 + 控制台）、
/// 在等的被控端上线（控制台）、以及一个"有人在用"的记号（回收任务）
fn start_service(
    hub: StatusHub,
    status: watch::Sender<ServerState>,
    online: broadcast::Sender<u32>,
    link: Arc<LinkConfig>,
    identity: Identity,
) -> ControllerService {
    let report: Report = Arc::new(move |s: ServerState| {
        status.send_replace(s.clone());
        // 托盘只在控制端模式下摆控制端的状态：关窗之后 mode 已经回到被控端，这里不必再改它
        if hub.borrow().mode == Mode::Controller {
            hub.send_if_modified(|st| {
                let changed = st.controller != s;
                st.controller = s;
                changed
            });
        }
    });
    let host_online: HostOnline = Arc::new(move |code| {
        // 没有控制台在听的时候 `send` 会失败：那时候这条推送本来也没人看
        let _ = online.send(code);
    });
    ControllerService::start(link, Handle::current(), report, host_online, identity)
}

impl Attached for Live {
    fn service(&self) -> Option<Arc<ControllerService>> {
        self.service.lock().unwrap().clone()
    }

    fn watch_status(&self) -> watch::Receiver<ServerState> {
        self.status.subscribe()
    }

    fn watch_host_online(&self) -> broadcast::Receiver<u32> {
        self.online.subscribe()
    }
}

/// 控制台这条连接开着的时候算"有人在用"（见 [`Live::keep`]）：连接结束（Drop）之后开始计闲置
pub struct InUse(pub Arc<Live>);

impl InUse {
    pub fn new(live: &Arc<Live>) -> Self {
        live.touch();
        Self(live.clone())
    }
}

impl Drop for InUse {
    fn drop(&mut self) {
        self.0.keep();
    }
}

