package app.qhand.android.ui.session

import android.content.Context
import android.graphics.RectF
import android.os.SystemClock
import android.view.KeyEvent as AndroidKeyEvent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.AspectRatio
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.LockOpen
import androidx.compose.material.icons.outlined.Monitor
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.nativeKeyCode
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.key.key
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import app.qhand.android.QhandApp
import app.qhand.android.R
import app.qhand.android.controller.RemoteSession
import app.qhand.android.core.Code
import app.qhand.android.core.OsKind
import app.qhand.android.data.ScaleMode
import app.qhand.android.ui.BackToDismiss
import app.qhand.android.ui.DismissLayer
import app.qhand.android.ui.DismissStack
import app.qhand.android.ui.Messages
import app.qhand.android.ui.theme.Home
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

/**
 * 电视上的远程画面。遥控器：
 *
 * * 确认键 / 回车 / 菜单键 / 上 / 下：打开菜单（和手机端同一套：声音、视频与画面、鼠标与触控、键盘与输入、
 *   更多、断开；只有电视多一项画面缩放）
 * * 菜单开着时：上 / 下换行、确认键点、返回一层层退回主栏
 * * 左 / 右：切换对方的显示器（有多个时）
 * * 返回（菜单没开时）：确认断开
 *
 * 外接的鼠标、键盘直接操作对方：鼠标的移动 / 左键 / 右键 / 中键 / 滚轮和手机端一样（右键是对方的右键，
 * 不是 Android 的返回，见 [SessionActivity.dispatchKeyEvent]），键盘的按键交给 [RemoteView.hardwareKey]。
 * 遥控器始终留给本机的菜单，不会发给对方。
 *
 * 画面上的那颗球和菜单面板跟手机端是同一份实现（[MenuHandle]、[MainMenu] 与各分类页），
 * 电视上只是把焦距（[LocalTvMenu]）打开给遥控器用，并挡掉旋转 / 屏幕按键 / 手势说明这几项。
 */
@Composable
fun TvSession(
    session: RemoteSession,
    view: RemoteView,
    onExit: () -> Unit,
    /** 连接超时后原地再来一次（见 SessionStatus 的 timedOut） */
    onRetry: (() -> Unit)? = null,
) {
    val ctx = LocalContext.current
    val video by session.videoSize.collectAsState()
    val phase by session.phase.collectAsState()
    val displays by session.displays.collectAsState()
    val current by session.currentDisplay.collectAsState()
    val name by session.hostName.collectAsState()
    val notices by session.notices.collectAsState()
    // 第一帧真的画上屏了没有（换屏过场和首连都用它判断"画面上已经有东西了"）
    val painted by session.painted.collectAsState()
    val hello by session.hello.collectAsState()
    val os = OsKind.of(hello?.os)
    val settings by QhandApp.instance.settings.flow.collectAsState()

    var menu by remember { mutableStateOf(false) }
    // 菜单里的页：主栏 / 各分类页（和手机端同一套 Page，见 PhoneSession）
    var page by remember { mutableStateOf(Page.MAIN) }
    var hint by remember { mutableStateOf(true) }
    // 悬浮球的落点和手机端共用一份（同一台设备上换端接进来还在原处）
    val orbPrefs = remember { ctx.getSharedPreferences("orb", Context.MODE_PRIVATE) }
    var orbSide by rememberSaveable { mutableFloatStateOf(orbPrefs.getFloat("side", 1f)) }
    var orbFy by rememberSaveable { mutableFloatStateOf(orbPrefs.getFloat("fy", 0.35f)) }
    var confirmExit by remember { mutableStateOf(false) }
    var toast by remember { mutableStateOf<String?>(null) }
    val root = remember { FocusRequester() }

    // 换对方那块屏的过场：和手机转屏同一套——先把画面糊掉，等新那块屏按新尺寸出的第一帧显示了再清晰
    var turning by remember { mutableStateOf(false) }
    var turnSeq by remember { mutableStateOf(0) }
    var turnStartSize by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    var turnStartFrames by remember { mutableStateOf(0L) }
    // API 31 以下没有实时模糊（RenderEffect 是 12 才有的），这时 blur 是空操作，只能靠压得更实
    val liveBlur = remember { canBlurLive() }
    val turnBlur by animateDpAsState(
        targetValue = if (turning && liveBlur) TURN_BLUR else 0.dp,
        animationSpec = tween(
            durationMillis = if (turning) TURN_IN_MS else TURN_OUT_MS,
            easing = if (turning) TURN_IN_CURVE else TURN_OUT_CURVE,
        ),
        label = "turnBlur",
    )
    val turnDim by animateFloatAsState(
        targetValue = if (turning) turnDimTarget(liveBlur) else 0f,
        animationSpec = tween(
            durationMillis = if (turning) TURN_IN_MS else TURN_OUT_MS,
            easing = if (turning) TURN_IN_CURVE else TURN_OUT_CURVE,
        ),
        label = "turnDim",
    )

    // 收场不看时间：新尺寸的帧到了、且尺寸稳住了才放手；等太久才兜底放行（中间不换说法）
    LaunchedEffect(turnSeq) {
        if (turnSeq == 0) return@LaunchedEffect
        val startFrames = turnStartFrames
        val until = SystemClock.elapsedRealtime() + TURN_GIVE_UP_MS
        // 一、等新那块屏的画面真的出来（帧数比过场开始时多）才算有东西可露。
        // 换的是另一块屏，尺寸很可能和原来一模一样，所以这里不能拿「尺寸变了」当条件
        while (SystemClock.elapsedRealtime() < until) {
            if (session.framesShown.get() > startFrames) break
            delay(TURN_POLL_MS)
        }
        // 二、再等画面稳一小会儿：刚切过去时对方还在重排，第一帧不代表已经就绪
        var stable = session.videoSize.value
        while (SystemClock.elapsedRealtime() < until) {
            delay(TURN_SETTLE_MS)
            val now = session.videoSize.value
            if (now == stable && session.framesShown.get() > startFrames) break
            stable = now
        }
        turning = false
    }
    LaunchedEffect(video) { video?.let { view.setVideoSize(it.first, it.second) } }
    // 外接鼠标：对方的光标状态（本机照着画，系统指针藏起来）、光标是否本机画、滚轮方向 / 速度 / 平滑
    val cursor by session.cursor.collectAsState()
    LaunchedEffect(cursor) { view.setCursor(cursor) }
    LaunchedEffect(settings.localCursor) { view.localCursor = settings.localCursor }
    LaunchedEffect(settings.reverseWheel, settings.wheelSpeed, settings.wheelMode, settings.smoothWheel) {
        view.setWheel(settings.reverseWheel, settings.wheelSpeed, settings.wheelMode, settings.smoothWheel)
    }
    // 相对移动按对方屏幕的像素换算（锁了鼠标时才用得上）
    LaunchedEffect(displays, current) {
        displays.firstOrNull { it.index == current }?.let { view.setRemoteSize(it.width, it.height) }
    }
    LaunchedEffect(settings.tvScale) { view.scaleMode = settings.tvScale }
    LaunchedEffect(phase, video) {
        if (phase == RemoteSession.Phase.Live && video != null) {
            hint = true
            delay(6000)
            hint = false
        }
    }
    LaunchedEffect(toast) {
        if (toast != null) {
            delay(2500)
            toast = null
        }
    }
    LaunchedEffect(menu, confirmExit) { if (!menu && !confirmExit) runCatching { root.requestFocus() } }
    // 菜单展开时画面被面板压住、这段时间不操作画面：整屏把指针交给本机界面。
    // 一是要把系统指针放出来（不然菜单里根本没有光标，鼠标只能盲点，见 RemoteView.pointerUiArea）；
    // 二是画面那条输入通道整个关掉 —— 菜单的点击靠窗口的触摸分发，那一路 Compose 会先命中；
    // 但鼠标左键按下还会额外发 ACTION_BUTTON_PRESS（走 generic motion，按几何位置直接分发给全屏的画面视图，
    // 不经过 Compose 的命中测试），不关的话点一下菜单选项就顺手点了对方一下（见 RemoteView.pointerForLocalUi）
    LaunchedEffect(menu) { view.pointerForLocalUi = menu }

    fun switchDisplay(step: Int) {
        if (displays.size < 2) return
        val i = (displays.indexOfFirst { it.index == current }.coerceAtLeast(0) + step + displays.size) % displays.size
        // 先糊住再发命令：从这一刻到对面那块屏的第一帧出来，中间不许露出原来的画面
        turnStartSize = session.videoSize.value
        turnStartFrames = session.framesShown.get()
        turning = true
        turnSeq++
        session.selectDisplay(displays[i].index)
        toast = ctx.getString(R.string.display_n, displays[i].index + 1)
    }

    // 菜单占一层，返回键先收菜单；菜单没开时返回键问「是否断开」（和手机端同一套语义）
    DismissLayer(enabled = menu, level = DismissStack.Level.PANEL) { menu = false; true }
    BackToDismiss(onEmpty = { confirmExit = true; true })

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(root)
            .focusable()
            .onPreviewKeyEvent { e ->
                // 菜单里有焦点时，Compose 会拿第一下返回键去清除焦点：这里直接关掉菜单
                if (menu && e.key.nativeKeyCode == AndroidKeyEvent.KEYCODE_BACK) {
                    // 二级页先退回主栏，主栏再收菜单（和手机端一样一层层退）
                    if (e.type == KeyEventType.KeyUp) {
                        if (page != Page.MAIN) page = Page.MAIN else menu = false
                    }
                    return@onPreviewKeyEvent true
                }
                if (menu || confirmExit || e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (e.key.nativeKeyCode) {
                    AndroidKeyEvent.KEYCODE_DPAD_CENTER, AndroidKeyEvent.KEYCODE_ENTER, AndroidKeyEvent.KEYCODE_MENU,
                    AndroidKeyEvent.KEYCODE_NUMPAD_ENTER, AndroidKeyEvent.KEYCODE_DPAD_UP, AndroidKeyEvent.KEYCODE_DPAD_DOWN -> {
                        // 每次打开都从主栏起（菜单可能上次停在二级页）
                        page = Page.MAIN
                        menu = true
                        true
                    }
                    AndroidKeyEvent.KEYCODE_DPAD_LEFT -> {
                        switchDisplay(-1)
                        true
                    }
                    AndroidKeyEvent.KEYCODE_DPAD_RIGHT -> {
                        switchDisplay(1)
                        true
                    }
                    else -> false
                }
            },
    ) {
        AndroidView(
            factory = { view },
            modifier = Modifier
                .fillMaxSize()
                // 画面区的实际像素尺寸报给会话（和手机端同一个入口，见 RemoteSession.setViewportPx）：
                // 被控端按它建补屏用的那块虚拟显示器。电视上没有转屏、没有键盘收起，这个尺寸通常只
                // 报一次，但它得在布局量出来之后报——首连握手里报的是整屏扣系统栏的近似值
                .onSizeChanged { session.setViewportPx(it.width, it.height) }
                // materials-allow: 守则 2.2-8 过场过渡态，动画结束即复原，不用于静止功能层
                .blur(turnBlur, edgeTreatment = BlurredEdgeTreatment.Unbounded),
        )

        // 深色玻璃：压在模糊画面上，老电视（API < 31 实时模糊不生效）上也能保证旧画面看不清
        if (turning || turnDim > 0.01f) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0f to Color(0xFF17171C).copy(alpha = turnDim * 0.86f),
                            0.42f to Color(0xFF0C0C10).copy(alpha = turnDim),
                            1f to Color(0xFF07070A).copy(alpha = turnDim * 0.96f),
                        ),
                    ),
            )
        }

        // 换屏过场中央的玻璃球：方向是「换了一块屏」、中间写新屏的尺寸，下面一句进度
        AnimatedVisibility(
            visible = turning,
            enter = fadeIn(tween(TURN_IN_MS, easing = TURN_IN_CURVE)),
            exit = fadeOut(tween(TURN_OUT_MS, easing = TURN_OUT_CURVE)),
            modifier = Modifier.align(Alignment.Center),
        ) {
            TurnOrb(
                icon = Icons.Outlined.Monitor,
                size = video?.let { "${it.first} × ${it.second}" },
            )
        }

        SessionStatus(session, big = true, onExit = onExit, onRetry = onRetry)

        // 被控端的提示（电视只看不操作：不能操作的提示不显示）。画面还没出来时不摆：
        // 这时候屏幕上已经有一句「正在连接」，再叠一条"没有可采集的显示器"之类的诊断，
        // 就是同一件事说了两遍（和手机那列提示同一处理）
        if (painted) {
            Column(Modifier.align(Alignment.TopCenter).padding(top = 24.dp)) {
                notices.values.mapNotNull { Messages.forViewer(it) }.forEach { n ->
                    Text(
                        Messages.notice(ctx, n, os),
                        color = Color.White,
                        fontSize = 16.sp,
                        modifier = Modifier
                            .padding(4.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xE6261E10))
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }
            }
        }

        if (settings.showStats) InfoBar(session, name, Modifier.align(Alignment.TopStart).padding(24.dp))

        AnimatedVisibility(hint && !menu, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 40.dp)) {
            Text(
                stringResource(R.string.tv_session_hint),
                color = Color.White,
                fontSize = 18.sp,
                modifier = Modifier
                    .clip(RoundedCornerShape(24.dp))
                    .background(Color.Black.copy(alpha = 0.7f))
                    .padding(horizontal = 24.dp, vertical = 12.dp),
            )
        }
        toast?.let {
            Text(
                it,
                color = Color.White,
                fontSize = 20.sp,
                modifier = Modifier
                    .align(Alignment.Center)
                    .clip(RoundedCornerShape(16.dp))
                    .background(Color.Black.copy(alpha = 0.75f))
                    .padding(horizontal = 28.dp, vertical = 16.dp),
            )
        }

        // 悬浮球：和手机端同一个（点一下开合、拖动贴边、落点记着）。遥控器不用它，MENU / 确认键直接开菜单
        CompositionLocalProvider(LocalTvMenu provides true) {
            MenuHandle(
                bottomInset = 0.dp,
                side = orbSide,
                fy = orbFy,
                open = menu,
                // 电视上画面不拿焦点（遥控器要留给本机菜单），软键盘提交的文字没有落点，双击球不开键盘：
                // 双击就按两次单击算（开 / 关菜单），键鼠还是用外接的
                doubleTapKeyboard = false,
                onToggle = {
                    if (menu) {
                        menu = false
                    } else {
                        page = Page.MAIN
                        menu = true
                    }
                },
                onDoubleTap = {},
                onDragging = { menu = false },
                onMoved = { s, f ->
                    orbSide = s
                    orbFy = f
                    orbPrefs.edit().putFloat("side", s).putFloat("fy", f).apply()
                },
                // 球是本机画的、不在画面里：鼠标落到球上要把系统指针放出来，否则连球都瞄不准
                // （hover 全落在 RemoteView 上，Compose 层的指针设置轮不上，见 RemoteView.pointerUiArea）
                onBounds = { r -> view.pointerUiArea = RectF(r.left, r.top, r.right, r.bottom) },
            )
        }

        // 菜单：点面板外面收起；面板贴在球那一侧，里面的页和手机端是同一套
        AnimatedVisibility(visible = menu, enter = fadeIn(tween(120)), exit = fadeOut(tween(120))) {
            Box(Modifier.fillMaxSize()) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .pointerInput(Unit) { detectTapGestures { menu = false } },
                )
                Box(
                    Modifier
                        .fillMaxSize()
                        .padding(horizontal = 12.dp, vertical = 24.dp),
                    contentAlignment = if (orbSide < 0.5f) Alignment.CenterStart else Alignment.CenterEnd,
                ) {
                    // 电视上菜单行要显示焦点高亮（遥控器没有指针）
                    CompositionLocalProvider(LocalTvMenu provides true) {
                        TvMenuPanel(
                            session = session,
                            view = view,
                            name = name,
                            os = os,
                            page = page,
                            onPage = { page = it },
                            onClose = { menu = false },
                            onDisconnect = {
                                menu = false
                                confirmExit = true
                            },
                        )
                    }
                }
            }
        }
    }

    if (confirmExit) {
        val focus = remember { FocusRequester() }
        AlertDialog(
            onDismissRequest = { confirmExit = false },
            title = { Text(stringResource(R.string.disconnect_title)) },
            text = { Text(stringResource(R.string.disconnect_text, name.ifBlank { Code.format(session.code) })) },
            confirmButton = {
                TextButton(onClick = {
                    confirmExit = false
                    onExit()
                }, modifier = Modifier.focusRequester(focus)) { Text(stringResource(R.string.disconnect)) }
            },
            dismissButton = { TextButton(onClick = { confirmExit = false }) { Text(stringResource(R.string.cancel)) } },
        )
        LaunchedEffect(Unit) {
            delay(100)
            runCatching { focus.requestFocus() }
        }
    }
}

@Composable
private fun InfoBar(session: RemoteSession, name: String, modifier: Modifier) {
    val stats by session.stats.collectAsState()
    val encoder by session.encoder.collectAsState()
    // 不显示控制码（安全码），其余运行信息照旧：编码格式 + 分辨率、帧率、延时、码率、直连/中转
    //（Web / iOS / 手机端同一策略）
    // 编码格式：短名 + 软硬标识，硬解的 H/W 用 warn 橙高亮，软解的 S/W 用次要色
    val codecPart = encoder?.let { e ->
        buildAnnotatedString {
            append(e.codec.label)
            append(" ")
            withStyle(SpanStyle(color = if (e.hardware) Home.warn else Color.White.copy(alpha = 0.66f))) {
                append(if (e.hardware) "H/W" else "S/W")
            }
            append(" ${e.width}×${e.height} px")
        }
    }
    // 设备名单独成块并限宽 + 单行省略：名字再长也不许把后面的编码 / fps / 延迟挤走或挤到第二行
    val host = name.ifBlank { null }
    val parts = listOfNotNull(
        codecPart,
        stats?.let { AnnotatedString("${it.fps.roundToInt()} fps") },
        stats?.rttMs?.let { AnnotatedString(stringResource(R.string.latency_ms, it.roundToInt())) },
        stats?.let { AnnotatedString("%.1f Mbps".format(it.kbps / 1000)) },
        // 画面走的路：收到画面之后才知道（局域网会话单独一态，见 pathLabel）
        stats?.takeIf { it.width > 0 }?.let { AnnotatedString(stringResource(pathLabel(session, it.direct))) },
    )
    val line = if (parts.isEmpty()) null else buildAnnotatedString {
        parts.forEachIndexed { i, p ->
            if (i > 0) append("  ·  ")
            append(p)
        }
    }
    if (line != null) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = modifier
                .clip(RoundedCornerShape(12.dp))
                .background(Color.Black.copy(alpha = 0.6f))
                .padding(horizontal = 16.dp, vertical = 8.dp),
        ) {
            if (host != null) {
                Text(
                    host,
                    color = Color.White,
                    fontSize = 16.sp,
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis,
                    // 上限 240dp：名字长了就在名字上截断，信息栏始终一行、不折行
                    modifier = Modifier.widthIn(max = 240.dp),
                )
                Text("  ·  ", color = Color.White, fontSize = 16.sp, maxLines = 1, softWrap = false)
            }
            Text(
                line,
                color = Color.White,
                fontSize = 16.sp,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

/**
 * 主栏里的「解锁屏幕」：对方锁着屏、而且开着「允许远程解锁本机屏幕」时才出现。
 *
 * 手机端这条藏在「键盘与输入」二级页底部（[UnlockSection]），电视上要先翻进去才找得到；而对方锁屏的
 * 时候画面本来就是一片锁屏，最该一眼看到的地方是主栏。点一下走现成流程：本机存过密码就直接拿它投一次，
 * 没存过才弹输入框（「记住」默认勾着）—— 输一次之后连着这台设备就自动解锁，和手机上「别的连可以」是同一件事。
 */
@Composable
private fun TvUnlockRow(session: RemoteSession) {
    val unlockable by session.unlockable.collectAsState()
    val locked by session.locked.collectAsState()
    // 对方没开「允许远程解锁本机屏幕」、或者屏幕根本没锁：这一行不出现
    if (unlockable && locked == true) {
        MenuListRow(
            icon = Icons.Outlined.LockOpen,
            label = stringResource(R.string.unlock_menu),
            onClick = { session.askUnlock(null) },
        )
    }
}

/** 画面缩放的档位（只有电视有：手机上是手势缩放，见 [RemoteView.zoomed]） */
@Composable
private fun TvScaleRow() {
    val app = QhandApp.instance
    val settings by app.settings.flow.collectAsState()
    MenuListRow(
        Icons.Outlined.AspectRatio,
        "${stringResource(R.string.tv_scale)} · ${scaleName(settings.tvScale)}",
        onClick = {
            val next = ScaleMode.entries[(settings.tvScale.ordinal + 1) % ScaleMode.entries.size]
            app.updateSettings { it.copy(tvScale = next) }
        },
    )
}

/**
 * 电视上的菜单面板：内容直接复用手机端那几个页（[MainMenu] 主栏 + 「更多」就地展开 + 各分类二级页），
 * 只有电视独有的一项（画面缩放）插在「视频与画面」后面。遥控器靠焦点走，行上的高亮由 [LocalTvMenu] 打开。
 */
@Composable
private fun TvMenuPanel(
    session: RemoteSession,
    view: RemoteView,
    name: String,
    os: OsKind,
    /** 现在停在哪一页（父级拿着：返回键要能一层层退回主栏） */
    page: Page,
    onPage: (Page) -> Unit,
    onClose: () -> Unit,
    onDisconnect: () -> Unit,
) {
    val app = QhandApp.instance
    val settings by app.settings.flow.collectAsState()
    val hello by session.hello.collectAsState()
    val actions = hello?.actions ?: emptyList()
    var moreOpen by remember { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    val scroll = rememberScrollState()

    // 刚打开时落到第一行，遥控器一按就有反应；换页回到顶部
    LaunchedEffect(page) {
        if (page == Page.MAIN) {
            delay(60)
            runCatching { first.requestFocus() }
        } else {
            scroll.scrollTo(0)
        }
    }

    Surface(
        modifier = Modifier
            .width(370.dp)
            .fillMaxHeight(),
        shape = RoundedCornerShape(22.dp),
        // 用主题里的卡片色（和手机端同一块颜色）：底色、文字色都由主题一起给。
        // 原来这里是写死的深蓝黑，Surface 认不出它不是主题色，没写颜色的文字就退回 LocalContentColor 的默认黑，
        // 于是深底上压着黑字，读不出来（见 MenuListRow 之外的那些标题、分段名）
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = 10.dp,
    ) {
        Column(Modifier.verticalScroll(scroll)) {
            // 收起菜单靠这颗 ×（鼠标现在有指针、遥控器也走得到），标题上不再另加一行「关闭 / 返回」：
            // 一级菜单会变成两个关闭，二级页会变成两个返回
            when (page) {
                Page.MAIN -> MainMenu(
                    session = session,
                    name = name,
                    // 电视始终是横屏；旋转、屏幕按键、手势说明在电视上没意义，不进菜单
                    landscape = true,
                    gameOn = false,
                    hidden = TV_HIDDEN,
                    moreOpen = moreOpen,
                    onMore = { moreOpen = !moreOpen },
                    onRotate = {},
                    // 电视上没有软键盘这一项（见 [TV_HIDDEN]）：键盘与输入仍在第二组，里面是快捷键和系统按键
                    onKeyboard = {},
                    onPage = { onPage(it) },
                    onClose = { onClose() },
                    onDisconnect = { onDisconnect() },
                    firstFocus = first,
                    // 电视菜单纵向空间足，「音频」直接摆主栏，不再压进「更多」折叠
                    audioInMain = true,
                    // 对方锁着屏的时候，解锁是这一屏最要紧的事：主栏就给一行，不用再翻进「键盘与输入」
                    extra = {
                        TvUnlockRow(session)
                        TvScaleRow()
                    },
                )
                Page.VIDEO -> SubPage(stringResource(R.string.cat_video), { onPage(Page.MAIN) }) {
                    VideoCategoryPage(
                        session = session,
                        view = view,
                        os = os,
                        settings = settings,
                        onUpdate = { update -> app.updateSettings(update) },
                        onClose = { onClose() },
                        // 电视没有设置页：自适应分辨率、HiDPI 这两项只能在这里改
                        viewportToggles = true,
                    )
                }
                Page.AUDIO -> SubPage(stringResource(R.string.cat_audio), { onPage(Page.MAIN) }) {
                    AudioCategoryPage(session)
                }
                Page.MOUSE_TOUCH -> SubPage(stringResource(R.string.cat_mouse_touch), { onPage(Page.MAIN) }) {
                    // 电视没有触摸屏：操作方式固定按电脑那一套（相对移动），改不了也不用改
                    MouseTouchCategoryPage(
                        session = session,
                        os = os,
                        mode = UiMode.TRACKPAD,
                        settings = settings,
                        onMode = {},
                        onUpdate = { update -> app.updateSettings(update) },
                    )
                }
                Page.KEYBOARD -> SubPage(stringResource(R.string.cat_keyboard), { onPage(Page.MAIN) }) {
                    KeyboardCategoryPage(
                        session = session,
                        os = os,
                        actions = actions,
                        settings = settings,
                        onUpdate = { update -> app.updateSettings(update) },
                        onSendCombo = { codes ->
                            view.sendKeys(codes)
                            onClose()
                        },
                        onSendAction = { a ->
                            session.system(a)
                            onClose()
                        },
                        onClose = { onClose() },
                    )
                }
                // 屏幕按键与手势说明在电视上不出现（[TV_HIDDEN]）
                Page.ON_SCREEN_KEYS, Page.HELP -> Unit
            }
        }
    }
}

/** 电视上不出现的菜单项：弹软键盘（画面不拿焦点，弹出来也没有落点）、旋转屏幕、屏幕按键、手势说明 */
private val TV_HIDDEN = setOf("keyboard", "rotate", "game", "help")

@Composable
fun scaleName(m: ScaleMode): String = stringResource(
    when (m) {
        ScaleMode.FIT -> R.string.tv_scale_fit
        ScaleMode.FILL -> R.string.tv_scale_fill
        ScaleMode.STRETCH -> R.string.tv_scale_stretch
    },
)
