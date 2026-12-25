//! 控制端一个会话的链路：服务器批准之后，在控制通道上做完端到端握手、开好本端的通道、建好接收端。
//! 局域网直连（[`establish_lan`]）没有服务器批准这一步，但握手和通道完全一样。
//! [`super::ControllerService`] 用它，测试和调试工具也可以直接用（自己决定发什么、怎么处理收到的）。

use std::sync::Arc;
use std::time::Duration;

use qhand_proto::SessionLane;
use qhand_proto::handshake::PublicKey;
use anyhow::Result;
use quinn::{Connection, RecvStream, SendStream};

use super::receiver::HostReceiver;
use crate::lanes::{Feed, LaneStreams, Registration, Router, Via, first_stream, open_lane};
use crate::merge::Merge;
use crate::paths::{DatagramSender, Paths};
use crate::secure::{FileKeys, Initiator, STEP_TIMEOUT, Sealer};

/// 握手做完了、本端的通道开好了的会话（见模块说明）
pub struct Established {
    pub session_id: u64,
    /// 被控端的公钥、安全码（见 `qhand_proto::handshake`）
    pub peer: PublicKey,
    pub safety: String,
    /// 本端的控制通道（写的一半）和它的加密端（已经发出了确认，计数接着往下数）
    pub control: (SendStream, Sealer),
    /// 本端的大块通道
    pub bulk: (SendStream, Sealer),
    /// 会话的两条路：现在只有中转，直连通了由直连任务接上（见 [`crate::direct`]）
    pub paths: Paths,
    /// 发控制数据报（Ping、画面确认）
    pub datagrams: DatagramSender,
    /// 麦克风声音数据报的加密端，见 `qhand_proto::session` 的“麦克风”。
    pub mic: Sealer,
    /// 被控端发来的东西（被控端的探测在里面就弹回去了）
    pub receiver: HostReceiver,
    /// 直连上来的流、数据报交给这个会话
    pub feed: Feed,
    /// 剪贴板里的文件：每次取用的密钥，被控端开过来的文件流（见 [`crate::files`]）
    pub files: (FileKeys, LaneStreams),
    /// 在这条连接上的登记：**必须一直活到会话结束**——丢掉之后这条连接上再来的流、数据报
    /// 就没人收了（画面帧是每帧一条新流，见 [`Router::stream`]）。中转、局域网直连都一样
    pub registration: Registration,
}

/// 服务器批准了会话 `session_id`（发起时的握手是 `initiator`）：等被控端在控制通道上回答、做完握手、开好通道。
/// 失败时的错误是 [`crate::Problem`]（对方身份变了、要配对码……，见 [`Initiator::finish`]）或者网络错误
pub async fn establish(
    router: &Arc<Router>,
    conn: &Connection,
    session_id: u64,
    initiator: Initiator,
) -> Result<Established> {
    establish_at(router, conn, session_id, initiator).await
}

/// 局域网直连（[`crate::lan`]）：两端之间只有这一条 QUIC 连接，没有服务器批准、也没有中转上的登记
/// （`conn` 就是那条连接本身，`router` 是它上面的通道分派）。除了这一点，和中转完全一样
pub async fn establish_lan(
    router: &Arc<Router>,
    conn: &Connection,
    session_id: u64,
    initiator: Initiator,
) -> Result<Established> {
    establish_at(router, conn, session_id, initiator).await
}

async fn establish_at(
    router: &Arc<Router>,
    conn: &Connection,
    session_id: u64,
    initiator: Initiator,
) -> Result<Established> {
    let (mut inbox, registration) = router.register(session_id);
    let mut control_in = first_stream_or_closed(&mut inbox.control, conn).await?;
    let mut control = open_lane(conn, session_id, SessionLane::Control).await?;
    let done = initiator.finish(&mut control_in, &mut control).await?;
    let bulk = open_lane(conn, session_id, SessionLane::Bulk).await?;
    let mut secured = done.secured;
    let paths = Paths::new(conn.clone());
    let datagrams = DatagramSender::new(session_id, paths.clone(), secured.datagrams.sealer);
    let mut control_merge = Merge::new(SessionLane::Control, done.opener, inbox.control);
    control_merge.add(control_in, Via::Relay)?;
    // 画面的每一路（见 qhand_proto::session 的"多屏"）：各自的帧流和密钥
    let video = std::mem::take(&mut secured.video)
        .into_iter()
        .zip(inbox.video.drain(..))
        .enumerate()
        .map(|(stream, (keys, streams))| {
            Merge::new(SessionLane::Video(stream as u8), keys.opener, streams)
        })
        .collect();
    let receiver = HostReceiver::new(
        control_merge,
        Merge::new(SessionLane::Bulk, secured.bulk.opener, inbox.bulk),
        video,
        (inbox.audio, secured.audio.opener),
        (inbox.datagrams, secured.datagrams.opener),
        datagrams.clone(),
    );
    Ok(Established {
        session_id,
        peer: secured.peer,
        safety: secured.safety,
        control: (control, done.sealer),
        bulk: (bulk, secured.bulk.sealer),
        paths,
        datagrams,
        mic: secured.audio.sealer,
        receiver,
        feed: inbox.feed,
        files: (secured.files, inbox.files),
        registration,
    })
}

/// 这条连接断了之后，还给已经上路的那一帧留多久：新版本的被控端拒绝时会先把理由写完（`send.finish`）
/// 再关连接，那一帧和"关门"几乎同时到，给一点时间把它收下来
const SETTLE: Duration = Duration::from_millis(300);

/// 等对方在控制通道上开第一条流（握手就写在上面）。原来只等 [`STEP_TIMEOUT`]：对方把话咽下去直接关门时，
/// 这边要干等满 10 秒才报一句"超时"，看不出是被拒绝了。所以这里同时盯着这条连接：
/// 它一关就先给小半秒收尾（新版本的拒绝理由那一帧），收不到就把关门的理由本身报上去
/// （老版本被控端的拒绝就是这样，见 `crate::host::streams` 的 REJECT_GRACE）
async fn first_stream_or_closed(lane: &mut LaneStreams, conn: &Connection) -> Result<RecvStream> {
    let mut waiting = std::pin::pin!(first_stream(lane, STEP_TIMEOUT));
    let reason = tokio::select! {
        biased;
        r = &mut waiting => return r,
        reason = conn.closed() => reason,
    };
    match tokio::time::timeout(SETTLE, &mut waiting).await {
        Ok(r) => r,
        Err(_) => {
            Err(anyhow::Error::new(reason).context("the peer closed the connection without a word"))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 对方把话咽下去直接关门（老版本被控端拒绝时就是这样）：别干等满 [`STEP_TIMEOUT`]，
    /// 也别只说一句"超时"——把关门的理由带出去，调用方才能认出这是"要配对"
    #[tokio::test]
    async fn a_silent_close_does_not_wait_for_the_step_timeout() {
        let (client, server) = crate::tests::quic_pair().await;
        let closer = tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(50)).await;
            server.close(0u32.into(), b"");
            let _ = server.closed().await;
        });
        // 控制通道开着、没人往里放流：等的是"流来了"或者"连接关了"，两样都不来时才会等满 STEP_TIMEOUT
        let (_tx, mut lane) = tokio::sync::mpsc::unbounded_channel();
        let started = std::time::Instant::now();
        let err = first_stream_or_closed(&mut lane, &client)
            .await
            .expect_err("对方已经关门，这里不该交出流");
        let waited = started.elapsed();
        assert!(waited < Duration::from_secs(2), "等太久了：{waited:?}");
        assert!(
            format!("{err:#}").contains("without a word"),
            "关门的理由没带出来：{err:#}"
        );
        assert!(
            err.chain()
                .any(|c| c.downcast_ref::<quinn::ConnectionError>().is_some()),
            "关门的理由没留在错误链里：{err:#}"
        );
        closer.await.unwrap();
    }
}
