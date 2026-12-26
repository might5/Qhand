package app.qhand.android.ui.phone

import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.DevicesOther
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.qhand.android.QhandApp
import app.qhand.android.R
import app.qhand.android.controller.LanDevice
import app.qhand.android.data.LanSeen
import app.qhand.android.controller.RemoteSession
import app.qhand.android.core.PairingAsk
import app.qhand.android.core.Code
import app.qhand.android.core.OsKind
import app.qhand.android.core.Problem
import app.qhand.android.core.ServerState
import app.qhand.android.data.DevicePapers
import app.qhand.android.data.SavedDevice
import app.qhand.android.ui.CodeInput
import app.qhand.android.ui.ConfirmDialog
import app.qhand.android.ui.DeviceThumb
import app.qhand.android.ui.EditTextDialog
import app.qhand.android.ui.Logo
import app.qhand.android.ui.Messages
import app.qhand.android.ui.PulseMark
import app.qhand.android.ui.ServerPill
import app.qhand.android.ui.session.SessionActivity
import app.qhand.android.ui.theme.Brand
import app.qhand.android.ui.theme.Home
import app.qhand.android.ui.theme.NearbyGlyph
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * "远程"页：输入控制码连接，或者点一下连接过的设备。
 *
 * 连接的过程留在这一页（按钮 / 设备上转圈），连上了才进入远程画面；连不上就在原地说明原因。
 * 连接过的设备不在线时，在设备上显示"等待上线"，对方一上线就自动连上。
 */
@Composable
fun ConnectTab(modifier: Modifier, snackbar: SnackbarHostState, onOpenSettings: () -> Unit) {
    val app = QhandApp.instance
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val server by app.controller.server.collectAsState()
    val devices by app.devices.flow.collectAsState()
    // 各台电脑报上来的真壁纸（按控制码）：卡片封面用；没连过的那台没有，退回该系统的渐变底
    val papers by DevicePapers.papers.collectAsState()
    val session by app.session.collectAsState()
    val phase = session?.phase?.collectAsState()?.value
    // 局域网里看得见的设备（"附近"）：Rust 那边变了就推，打开面板时再拉一次
    val peers by app.controller.peers.collectAsState()
    // 「附近」里连接成功过的（口径：只收连成功过的）：发现层过期也不消失，离线的那档读它（见 LanSeenStore）
    val seen by app.lanSeen.items.collectAsState()
    // 局域网直连的那一台（"附近"里点的）：只有它自己转圈，别的设备还能点
    val lanAddr = session?.takeIf { it.code.isEmpty() }?.lanAddr
    val lanConnecting = lanAddr != null &&
        (phase is RemoteSession.Phase.Connecting || phase is RemoteSession.Phase.Reconnecting ||
            phase is RemoteSession.Phase.Live || phase is RemoteSession.Phase.WaitingHost)
    // "附近"展开着：远程那一列收起，附近列表占满整宽（和桌面端窄屏一样，见 rc.19）
    var nearOpen by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(nearOpen) { if (nearOpen) app.controller.refreshPeers() }

    // 对方在不在线：首页看得见的时候每 12 秒问一轮（只用重连凭证问服务器，见 `ControllerClient.look`）。
    // 只在首页刷新：有会话（进了远程画面）或者应用退到后台就不问
    val presenceAsk = devices
        .mapNotNull { d -> d.resume?.takeIf { it.isNotBlank() }?.let { d.code to it } }
        .sortedBy { it.first }
    var presence by remember { mutableStateOf<Map<String, Boolean>>(emptyMap()) }
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(presenceAsk, session) {
        if (session != null) return@LaunchedEffect
        while (true) {
            if (presenceAsk.isNotEmpty() && owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
                app.controller.look(presenceAsk) { got ->
                    if (got != null) {
                        // 服务器回的是数字（没有前导零），和存的控制码对上就算在线
                        presence = presenceAsk.associate { it.first to (got.contains(it.first) || got.contains(it.first.trimStart('0'))) }
                    }
                }
            }
            delay(PRESENCE_EVERY_MS)
        }
    }

    var code by rememberSaveable { mutableStateOf("") }
    // 控制码不再是首页上一块常驻内容：和桌面端一样收进顶栏「＋」的弹窗里（首页只留设备卡）
    var codeSheet by rememberSaveable { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var errorCode by remember { mutableStateOf<String?>(null) }
    var serverDetails by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf<SavedDevice?>(null) }
    // 端到端握手要用户决定的失败（要配对码 / 对方的身份变了）：连的是哪一台、什么问题。
    // 局域网直连的那台没有控制码，得凭地址把配对码交回同一条路（`startLanSession`），
    // 否则拿空控制码去连中转，必然报"控制码应为 6 位数字"
    var askUser by remember { mutableStateOf<PairingAsk?>(null) }
    var deleting by remember { mutableStateOf<SavedDevice?>(null) }
    val clipHasText = rememberClipHasText()

    // 第一次连接失败：在原地显示原因，会话作废
    LaunchedEffect(session, phase) {
        val s = session ?: return@LaunchedEffect
        if (phase is RemoteSession.Phase.Failed) {
            error = Messages.problem(ctx, phase.reason)
            errorCode = s.code
            if (phase.reason.needsPairing) askUser = PairingAsk(s.code, s.lanAddr, s.lanName, phase.reason)
            app.endSession(s)
        }
        // 连上了：这台已经在“我的设备”里，输入框清空，控制码弹窗收起
        if (phase is RemoteSession.Phase.Live && Code.parse(code) == s.code) {
            code = ""
            codeSheet = false
        }
    }

    fun connect(c: String) {
        val parsed = Code.parse(c)
        if (parsed == null) {
            error = ctx.getString(R.string.problem_invalid_code)
            errorCode = c
            return
        }
        // 已经在连这台了（连点两下、输入法重复提交）
        val cur = app.session.value
        if (cur != null && cur.code == parsed && cur.phase.value !is RemoteSession.Phase.Failed && cur.phase.value !is RemoteSession.Phase.Closed) return
        error = null
        errorCode = null
        app.startSession(parsed, viewOnly = false)
        focus.clearFocus()
    }

    val busyCode = session?.code.takeIf { phase is RemoteSession.Phase.Connecting }
    val waitingCode = session?.code.takeIf { phase is RemoteSession.Phase.WaitingHost }

    Box(modifier) {
    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier
                .fillMaxWidth()
                .padding(start = 20.dp, end = 16.dp, top = 16.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Logo(32.dp)
            Spacer(Modifier.width(12.dp))
            Text(stringResource(R.string.app_name), style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            ServerPill(server) { serverDetails = true }
            Spacer(Modifier.width(4.dp))
            // 顶栏「＋」：控制码入口（和桌面端首页把添加设备收进「＋」弹窗一致）
            IconButton(onClick = { codeSheet = !codeSheet }) {
                Icon(
                    if (codeSheet) Icons.Outlined.Close else Icons.Outlined.Add,
                    contentDescription = stringResource(R.string.connect),
                    tint = Home.text,
                    modifier = Modifier.size(26.dp),
                )
            }
        }
        // 两栏：远程 / 附近，和桌面端窄屏完全一致——收着的时候右栏只占一颗胶囊的宽度，
        // 左栏（控制码 + 我的设备）吃满剩下的；点开「附近」右栏摊开，左栏折成一颗「远程」胶囊。
        Row(
            Modifier
                .fillMaxWidth()
                .weight(1f),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
        if (nearOpen) {
            // 左栏折叠成一颗胶囊，点它把「远程」放回来
            Box(Modifier.padding(start = 20.dp, top = 10.dp)) {
                FoldPill(count = devices.size) { nearOpen = false }
            }
            // 右栏摊开：附近列表就铺在这一栏里，不搬到下面去
            LazyColumn(
                Modifier.weight(1f),
                contentPadding = PaddingValues(end = 16.dp, bottom = 84.dp),
            ) {
                item {
                    NearPanel(
                        peers = peers,
                        seen = seen,
                        connectingAddr = if (lanConnecting) lanAddr else null,
                        onConnect = { d -> app.startLanSession(d.addr, d.title, peerId = d.id) },
                        onForget = { s ->
                            val old = s
                            app.lanSeen.forget(s.id)
                            scope.launch {
                                val r = snackbar.showSnackbar(
                                    ctx.getString(R.string.near_forgotten, old.title),
                                    ctx.getString(R.string.undo),
                                    withDismissAction = true,
                                )
                                if (r == SnackbarResult.ActionPerformed) app.lanSeen.restore(old)
                            }
                        },
                        onRefresh = { app.controller.refreshPeers() },
                        modifier = Modifier.padding(top = 10.dp, bottom = 12.dp),
                    )
                }
            }
        } else {
            // 设备卡：和桌面端 .hc-grid 一样的形态——16:10 封面卡排成网格。
            // 手机屏宽就是两列（桌面端窄屏 520px 以下也是两列，同一套断点）。
            // 控制码不再占首页一块：入口收到顶栏「＋」的弹窗里（对应桌面端 AddDialog）。
            LazyVerticalGrid(
                columns = GridCells.Fixed(2),
                modifier = Modifier.weight(1f),
                contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 84.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {

                // 会话还在（例如按了主页键离开了远程画面）：一键回去
                val s = session
                if (s != null && (phase is RemoteSession.Phase.Live || phase is RemoteSession.Phase.Reconnecting)) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        ActiveSessionCard(
                            name = s.hostName.collectAsState().value.ifBlank { Code.format(s.code) },
                            os = s.hostOs.collectAsState().value,
                            onOpen = { ctx.startActivity(Intent(ctx, SessionActivity::class.java)) },
                            onDisconnect = { app.endSession(s) },
                        )
                    }
                }

                if (server is ServerState.Disconnected) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        ServerProblemCard((server as ServerState.Disconnected).let { Messages.problem(ctx, it.reason) }, onOpenSettings)
                    }
                }

                item(span = { GridItemSpan(maxLineSpan) }) {
                    Text(
                        stringResource(R.string.my_devices),
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Home.text2,
                        modifier = Modifier.padding(start = 4.dp, top = 10.dp, bottom = 2.dp),
                    )
                }
                if (devices.isEmpty()) {
                    item(span = { GridItemSpan(maxLineSpan) }) { EmptyDevices() }
                }
                items(devices, key = { it.code }) { d ->
                    DeviceCard(
                        d = d,
                        paper = papers[d.code],
                        connecting = busyCode == d.code,
                        waiting = waitingCode == d.code,
                        presence = presence[d.code],  // 参数名和上面的状态同名，右边取的是外层那一份
                        error = if (errorCode == d.code && code != d.code) error else null,
                        onClick = {
                            if (waitingCode == d.code || busyCode == d.code) return@DeviceCard
                            connect(d.code)
                        },
                        onCancel = { app.endSession() },
                        onRename = { renaming = d },
                        onCopy = {
                            app.clipboard.write(Code.format(d.code))
                            scope.launch { snackbar.showSnackbar(ctx.getString(R.string.copied)) }
                        },
                        onDelete = { deleting = d },
                    )
                }
            }
            // 右栏收起：只占一颗「附近」胶囊的宽度（对应桌面端窄屏的 max-content 右栏）
            Box(Modifier.padding(end = 16.dp, top = 10.dp)) {
                NearPill { nearOpen = true }
            }
        }
        }
    }
    // 底部液态玻璃胶囊：纯装饰，不参与任何导航，也不拦点击
    DockTagline(Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp))
    }

    // 对方要配对码、或者对方的身份变了（用户确认是重装了之后重新配对）：输入对方托盘菜单里的配对码再连
    askUser?.let { ask ->
        val hint = stringResource(R.string.pairing_hint)
        EditTextDialog(
            title = stringResource(R.string.pairing_title),
            initial = "",
            label = stringResource(R.string.pairing_label),
            supporting = Messages.problem(ctx, ask.problem),
            placeholder = "000000",
            keyboardType = KeyboardType.Number,
            validate = { if (it.count(Char::isDigit) == 6) null else hint },
            onDismiss = { askUser = null },
            onSave = { entered ->
                askUser = null
                error = null
                errorCode = null
                val pairing = entered.filter(Char::isDigit)
                // 对方公钥变了 = 它重装过 / 换了机器：输码认可新身份之后把旧的扔掉
                val forget = ask.problem.kind == "hostKeyChanged"
                val addr = ask.lanAddr
                if (addr != null) {
                    app.startLanSession(addr, ask.lanName, pairing = pairing, forgetKey = forget)
                } else {
                    app.startSession(ask.code, viewOnly = false, pairing = pairing, forgetKey = forget)
                }
            },
        )
    }
    renaming?.let { d ->
        EditTextDialog(
            title = stringResource(R.string.device_rename),
            initial = d.title(),
            placeholder = d.hostName.ifBlank { Code.format(d.code) },
            onDismiss = { renaming = null },
            onSave = {
                app.devices.rename(d.code, it.takeIf { n -> n != d.hostName })
                renaming = null
            },
        )
    }
    deleting?.let { d ->
        ConfirmDialog(
            title = stringResource(R.string.device_delete_title),
            text = stringResource(R.string.device_delete_text, d.title().ifBlank { Code.format(d.code) }),
            confirm = stringResource(R.string.delete),
            destructive = true,
            onDismiss = { deleting = null },
            onConfirm = {
                deleting = null
                val removed = d
                app.devices.delete(d.code)
                scope.launch {
                    val r = snackbar.showSnackbar(ctx.getString(R.string.device_deleted), ctx.getString(R.string.undo), withDismissAction = true)
                    if (r == SnackbarResult.ActionPerformed) app.devices.restore(removed)
                }
            },
        )
    }
    // 控制码弹窗：顶栏「＋」唤起，和桌面端的 AddDialog 同一个位置（首页只留设备卡）
    if (codeSheet) {
        CodeSheet(
            code = code,
            onCodeChange = {
                code = it
                if (errorCode != null) {
                    error = null
                    errorCode = null
                }
            },
            error = error?.takeIf { errorCode == null || errorCode == code },
            busy = busyCode != null,
            canPaste = clipHasText,
            onPaste = {
                val found = Code.find(app.clipboard.read())
                if (found != null) {
                    code = found
                    connect(found)
                } else {
                    scope.launch { snackbar.showSnackbar(ctx.getString(R.string.connect_no_code_in_clipboard)) }
                }
            },
            onConnect = { connect(code) },
            onDismiss = { codeSheet = false },
        )
    }
    if (serverDetails) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { serverDetails = false },
            title = { Text(stringResource(R.string.server)) },
            text = {
                Column {
                    Text(app.settings.value.server, style = MaterialTheme.typography.bodyLarge)
                    Spacer(Modifier.height(8.dp))
                    Text(Messages.server(ctx, server), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            confirmButton = { TextButton(onClick = { serverDetails = false }) { Text(stringResource(R.string.close)) } },
            dismissButton = {
                TextButton(onClick = {
                    serverDetails = false
                    onOpenSettings()
                }) { Text(stringResource(R.string.open_settings)) }
            },
        )
    }
}

/** 首页卡片：Home.cardBrush（白光 5.5%→2% 叠在 #1C1C1C 上）+ 1px rgba(255,255,255,0.07) 细描边
 *  （与 iOS `Card(fill: Home.cardFill)` / 桌面端 `.nt-card` 同规格；登录卡和设备行现在同一套底面） */
@Composable
private fun HomeCard(content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(20.dp))
            .background(Home.cardBrush)
            .border(1.dp, Home.edge, RoundedCornerShape(20.dp))
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        content = content,
    )
}

/**
 * 底部液态玻璃胶囊：脉波 + 一句标语，纯装饰。
 * 不承担任何导航 / 切换作用，也不拦内容滚动与点击。
 */
@Composable
private fun DockTagline(modifier: Modifier = Modifier) {
    Row(
        modifier
            .clip(CircleShape)
            .background(Home.card.copy(alpha = 0.62f))
            .border(
                BorderStroke(
                    0.8.dp,
                    Brush.verticalGradient(
                        listOf(Color.White.copy(alpha = 0.22f), Color.White.copy(alpha = 0.06f), Color.White.copy(alpha = 0.14f)),
                    ),
                ),
                CircleShape,
            )
            .padding(horizontal = 18.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        PulseMark(22.dp, 14.dp)
        Text(
            stringResource(R.string.home_tagline),
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            letterSpacing = 0.3.sp,
            color = Home.text2,
            maxLines = 1,
        )
    }
}

@Composable
private fun ActiveSessionCard(name: String, os: String, onOpen: () -> Unit, onDisconnect: () -> Unit) {
    Card(
        onClick = onOpen,
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
    ) {
        Row(Modifier.padding(start = 16.dp, end = 8.dp, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            DeviceThumb(os, 40.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(stringResource(R.string.session_active), style = MaterialTheme.typography.bodySmall)
            }
            TextButton(onClick = onDisconnect) { Text(stringResource(R.string.disconnect)) }
        }
    }
}

@Composable
private fun ServerProblemCard(text: String, onOpenSettings: () -> Unit) {
    Card(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer),
    ) {
        Row(Modifier.padding(start = 16.dp, end = 8.dp, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                text,
                color = MaterialTheme.colorScheme.onErrorContainer,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = onOpenSettings) { Text(stringResource(R.string.open_settings)) }
        }
    }
}

@Composable
private fun EmptyDevices() {
    Column(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(Home.cardBrush)
            .border(1.dp, Home.edge, RoundedCornerShape(14.dp))
            .padding(vertical = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(
            Icons.Outlined.DevicesOther,
            null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
            modifier = Modifier.size(48.dp),
        )
        Spacer(Modifier.height(12.dp))
        Text(
            stringResource(R.string.my_devices_empty),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/** 设备卡封面底：真壁纸还没拿到时，用这台电脑那套系统的渐变（对应桌面端 Cover 的 gradient 档） */
private fun paperBrush(os: String?): Brush = when (OsKind.of(os)) {
    OsKind.MAC -> Home.wallpaperMac
    OsKind.WINDOWS -> Home.wallpaperWindows
    OsKind.LINUX -> Home.wallpaperLinux
    OsKind.IOS -> Home.wallpaperIOS
    OsKind.ANDROID -> Home.wallpaperAndroid
    OsKind.UNKNOWN -> Home.wallpaperGeneric
}

/**
 * 设备名右端的在线标记：一颗小圆点 + 「在线 / 不在线」（和 iOS `PresenceTag` 同一处、同一套口径）。
 *
 * 封面底色明暗不定，绿色只用在在线：不在线退成六成白，压得住又不抢名称。
 * 卡片整体没有合并语义（名称、副行各自播报），所以这里不屏蔽读屏，「在线 / 不在线」照常念出来。
 */
@Composable
private fun PresenceTag(online: Boolean) {
    val tint = if (online) Home.nearGreen else Color.White.copy(alpha = 0.62f)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(tint),
        )
        Spacer(Modifier.width(4.dp))
        Text(
            stringResource(if (online) R.string.device_online else R.string.device_away),
            fontSize = 10.5.sp,
            color = tint,
            maxLines = 1,
            style = TextStyle(shadow = coverShadow),
        )
    }
}

/**
 * 首页设备卡：和桌面端 `.hc-card` 同一个形态——16:10 一整块封面（真壁纸 → 该系统的渐变底），
 * 名字与状态压在封面下沿，三点菜单挂在卡片右下角。不是原来那张"小图标 + 两行字"的横条。
 */
@Composable
private fun DeviceCard(
    d: SavedDevice,
    paper: ImageBitmap?,
    connecting: Boolean,
    waiting: Boolean,
    presence: Boolean?,
    error: String?,
    onClick: () -> Unit,
    onCancel: () -> Unit,
    onRename: () -> Unit,
    onCopy: () -> Unit,
    onDelete: () -> Unit,
) {
    val ctx = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(16.dp)
    Box(
        Modifier
            .fillMaxWidth()
            .aspectRatio(16f / 10f)
            .clip(shape)
            .background(paperBrush(d.hostOs))
            .clickable(onClick = onClick),
    ) {
        // 封面：对方那台电脑真实的桌面壁纸；没连过（还没收到）就留该系统的渐变底
        if (paper != null) {
            Image(paper, null, Modifier.matchParentSize(), contentScale = ContentScale.Crop)
        }
        // 下沿压一层黑：封面明暗不定，名字和状态才压得住（等于桌面端 .hc-body 的文字阴影）
        Box(
            Modifier
                .matchParentSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color.Transparent, Color.Black.copy(alpha = 0.58f)),
                    ),
                ),
        )
        Column(
            Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .padding(start = 11.dp, end = 34.dp, bottom = 9.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            // 名称行：名字占满剩余宽度、放不下就截尾，在线标记钉在最右端（和 iOS `TileCaption` 同一处）
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    d.title().ifBlank { Code.format(d.code) },
                    modifier = Modifier.weight(1f),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    style = TextStyle(shadow = coverShadow),
                )
                presence?.let {
                    Spacer(Modifier.width(6.dp))
                    PresenceTag(it)
                }
            }
            val sub = when {
                error != null -> error
                waiting -> stringResource(R.string.cover_offline)
                connecting -> stringResource(R.string.connecting)
                // 在线状态已经在名称行右端，副行只留控制码 / 系统 / 使用时间（和 iOS 一致）
                else -> listOf(Code.format(d.code), d.hostOs, Messages.ago(ctx, d.lastUsed))
                    .filter { it.isNotBlank() }
                    .joinToString(" · ")
            }
            Text(
                sub,
                fontSize = 10.5.sp,
                color = if (error != null) Brand.bad else Color.White.copy(alpha = 0.78f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                style = TextStyle(shadow = coverShadow),
            )
        }
        // 右下：连接中转圈 / 三点菜单（和桌面端 .menu-anchor 同一位置）
        when {
            connecting -> Box(
                Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = 10.dp, bottom = 10.dp)
                    .size(18.dp),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(Modifier.size(15.dp), strokeWidth = 2.dp, color = Color.White)
            }
            else -> Box(Modifier.align(Alignment.BottomEnd).padding(end = 6.dp, bottom = 6.dp)) {
                Box(
                    Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.32f))
                        .clickable { menu = true },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Outlined.MoreVert, stringResource(R.string.more), Modifier.size(16.dp), tint = Color.White)
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    // 等待上线时可以在菜单里取消（卡片本身点不动，不打扰正在等的那台）
                    if (waiting) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.cancel)) },
                            leadingIcon = { Icon(Icons.Outlined.Close, null) },
                            onClick = { menu = false; onCancel() },
                        )
                    }
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.device_rename)) },
                        leadingIcon = { Icon(Icons.Outlined.Edit, null) },
                        onClick = { menu = false; onRename() },
                    )
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.copy_code)) },
                        leadingIcon = { Icon(Icons.Outlined.ContentCopy, null) },
                        onClick = { menu = false; onCopy() },
                    )
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.delete)) },
                        leadingIcon = { Icon(Icons.Outlined.DeleteOutline, null) },
                        onClick = { menu = false; onDelete() },
                    )
                }
            }
        }
    }
}

// 首页"我的设备"的在线状态多久问一次（和桌面端、iOS 一样，只停在首页时才问）
private const val PRESENCE_EVERY_MS = 12_000L

/** 封面上的字：一层淡阴影，浅色壁纸上也读得清 */
private val coverShadow = Shadow(color = Color.Black.copy(alpha = 0.45f), offset = Offset(0f, 1f), blurRadius = 4f)

/**
 * 控制码弹窗：顶栏「＋」唤起。首页不再常驻输入框——和桌面端把添加设备收进 `AddDialog` 一致。
 */
@Composable
private fun CodeSheet(
    code: String,
    onCodeChange: (String) -> Unit,
    error: String?,
    busy: Boolean,
    canPaste: Boolean,
    onPaste: () -> Unit,
    onConnect: () -> Unit,
    onDismiss: () -> Unit,
) {
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Home.card,
        titleContentColor = Home.text,
        textContentColor = Home.text,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(stringResource(R.string.connect_title), fontSize = 19.sp, fontWeight = FontWeight.Bold, color = Home.text)
                Text(stringResource(R.string.connect_hint), style = MaterialTheme.typography.bodySmall, color = Home.text3)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                CodeInput(
                    value = code,
                    onValueChange = onCodeChange,
                    onComplete = { onConnect() },
                    enabled = !busy,
                    isError = error != null,
                    modifier = Modifier.fillMaxWidth(),
                )
                AnimatedVisibility(error != null) {
                    Text(
                        error ?: "",
                        color = Brand.bad,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = onConnect,
                enabled = code.length == 6 && !busy,
                shape = RoundedCornerShape(16.dp),
                contentPadding = PaddingValues(horizontal = 20.dp, vertical = 12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = Home.brand1,
                    contentColor = Home.brandText,
                    disabledContainerColor = Home.brand1.copy(alpha = 0.35f),
                    disabledContentColor = Home.brandText.copy(alpha = 0.55f),
                ),
            ) {
                if (busy) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Home.brandText)
                    Spacer(Modifier.width(10.dp))
                    Text(stringResource(R.string.connecting))
                } else {
                    Text(stringResource(R.string.connect))
                }
            }
        },
        dismissButton = {
            if (canPaste && !busy) {
                TextButton(
                    onClick = onPaste,
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.textButtonColors(containerColor = Home.soft, contentColor = Home.text),
                ) {
                    Icon(Icons.Outlined.ContentPaste, null, Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.connect_paste))
                }
            } else {
                TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) }
            }
        },
    )
}

/** 剪贴板里有没有文本（只看描述，不读内容：Android 12+ 读剪贴板会弹出提示） */
@Composable
private fun rememberClipHasText(): Boolean {
    val ctx = LocalContext.current
    val owner = LocalLifecycleOwner.current
    var has by remember { mutableStateOf(false) }
    DisposableEffect(owner) {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        fun check() {
            has = runCatching {
                cm.hasPrimaryClip() && cm.primaryClipDescription?.let {
                    it.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) || it.hasMimeType(ClipDescription.MIMETYPE_TEXT_HTML)
                } == true
            }.getOrDefault(false)
        }
        val listener = ClipboardManager.OnPrimaryClipChangedListener { check() }
        val obs = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_RESUME) check() }
        owner.lifecycle.addObserver(obs)
        cm.addPrimaryClipChangedListener(listener)
        check()
        onDispose {
            owner.lifecycle.removeObserver(obs)
            cm.removePrimaryClipChangedListener(listener)
        }
    }
    return has
}

/**
 * 「附近」胶囊：和桌面端窄屏的 `.nt-near-toggle` 同一颗、同一位置——就站在右栏栏头上。
 * 收起时右栏只有它，左栏（控制码 + 我的设备）吃满剩下的宽度；点开以后右栏摊出附近列表、
 * 左栏折成一颗「远程」胶囊。两栏始终左右并排，不是上下摆。
 */
@Composable
private fun NearPill(onClick: () -> Unit) {
    Row(
        Modifier
            .clip(RoundedCornerShape(50))
            .border(1.dp, Home.edge, RoundedCornerShape(50))
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        NearbyGlyph(16.dp)
        Spacer(Modifier.width(5.dp))
        Text(
            stringResource(R.string.near),
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            color = Home.text,
            maxLines = 1,
        )
    }
}

/**
 * 附近展开后，远程那一栏折叠成的那颗胶囊：图标 + "远程" + 台数 + 左指箭头，
 * 和桌面端窄屏的 `.nt-fold-toggle` 一致——点它把远程页放回来。
 */
@Composable
private fun FoldPill(count: Int, onClick: () -> Unit) {
    Row(
        Modifier
            .clip(RoundedCornerShape(50))
            .background(Home.soft)
            .border(1.dp, Home.edge2, RoundedCornerShape(50))
            .clickable(onClick = onClick)
            .padding(start = 10.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Outlined.DevicesOther, null, Modifier.size(15.dp), tint = Home.text2)
        Spacer(Modifier.width(5.dp))
        Text(
            stringResource(R.string.tab_connect),
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            color = Home.text,
            maxLines = 1,
        )
        if (count > 0) {
            Spacer(Modifier.width(6.dp))
            Text(
                count.toString(),
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                color = Home.text3,
                maxLines = 1,
            )
        }
        Spacer(Modifier.width(3.dp))
        Icon(Icons.Filled.KeyboardArrowLeft, null, Modifier.size(16.dp), tint = Home.text3)
    }
}

/**
 * "附近"：同一局域网里看得见、可以不用控制码直连的设备（Rust 的 `lanPeers`）。
 * 展开时这一块占满整宽，条目样式和"我的设备"一致。
 */
@Composable
private fun NearPanel(
    peers: List<LanDevice>,
    /** 连接成功过的存档：这轮没被发现到的那档就靠它（口径见 LanSeenStore） */
    seen: List<LanSeen>,
    /** 正在直连的那一台的地址：只有它转圈，别的还能点（null = 没有局域网会话在连） */
    connectingAddr: String?,
    onConnect: (LanDevice) -> Unit,
    onForget: (LanSeen) -> Unit,
    onRefresh: () -> Unit,
    modifier: Modifier = Modifier,
) {
    // 连过、但这会儿没被发现到的那些（指纹或地址任一对上就算在线，不重复列第二遍）
    val offline = seen.filter { s -> peers.none { it.id == s.id || it.addr == s.addr } }
    val total = peers.size + offline.size
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // 标题就是顶栏那颗"远程"胶囊了，这里不再重复一个大标题：只留一行"附近 · 台数"和刷新，
        // 让列表贴着顶上、占满整宽（和桌面端窄屏折叠后一致）
        Row(
            Modifier
                .fillMaxWidth()
                .padding(start = 24.dp, end = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                stringResource(R.string.near) + if (total == 0) "" else " · $total",
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Medium,
                color = Home.text3,
                modifier = Modifier.weight(1f),
            )
            IconButton(onClick = onRefresh, modifier = Modifier.size(32.dp)) {
                if (connectingAddr != null) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                } else {
                    Icon(
                        Icons.Outlined.Refresh,
                        stringResource(R.string.near_refresh),
                        tint = Home.text2,
                        modifier = Modifier.size(20.dp),
                    )
                }
            }
        }
        if (total == 0) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 4.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(Home.cardBrush)
                    .border(1.dp, Home.edge, RoundedCornerShape(14.dp))
                    .padding(horizontal = 20.dp, vertical = 22.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                NearbyGlyph(48.dp)
                Spacer(Modifier.height(12.dp))
                Text(
                    stringResource(R.string.near_empty),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        peers.forEach { d ->
            NearRow(d, connecting = connectingAddr != null && d.addr == connectingAddr, onClick = { onConnect(d) })
        }
        // 连接成功过的：不随发现层过期消失，排成第二档标"不在线"；只有这一档给移除
        if (offline.isNotEmpty()) {
            Text(
                stringResource(R.string.near_saved),
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Medium,
                color = Home.text3,
                modifier = Modifier.padding(start = 24.dp, top = 4.dp),
            )
            offline.forEach { s ->
                NearRow(d = s.offlineDevice(), connecting = false, onClick = {}, offline = true, onForget = { onForget(s) })
            }
        }
    }
}

/** "附近"里的一台：右边那颗「连接」按钮才直连（不经过服务器，没有控制码），点整行没有反应 */
@Composable
private fun NearRow(
    d: LanDevice,
    connecting: Boolean,
    onClick: () -> Unit,
    /** 存档里那台：这轮没被发现到，标"不在线"，右边那颗按钮换成"移除" */
    offline: Boolean = false,
    onForget: (() -> Unit)? = null,
) {
    val enabled = !offline && d.accepting && !d.busy && !connecting
    val connectToLabel = stringResource(R.string.connect_to, d.title)
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(Home.cardBrush)
            .border(1.dp, Home.edge, RoundedCornerShape(14.dp))
            .padding(start = 10.dp, top = 9.dp, bottom = 9.dp, end = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        DeviceThumb(d.os, 44.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                d.title,
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                listOf(d.os, d.addr).filter { it.isNotBlank() }.joinToString(" · "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            when {
                offline -> Text(
                    stringResource(R.string.near_offline),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                d.busy && !connecting -> Text(stringResource(R.string.near_busy), style = MaterialTheme.typography.bodySmall, color = Brand.warn)
                !d.accepting -> Text(
                    stringResource(R.string.near_not_accepting),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Spacer(Modifier.width(10.dp))
        if (offline && onForget != null) {
            // 存档里的那台：右边不做「连接」，只给「移除」（发现到它在线时会照旧出现在上一档）
            IconButton(onClick = onForget, modifier = Modifier.size(36.dp)) {
                Icon(
                    Icons.Outlined.DeleteOutline,
                    stringResource(R.string.near_forget),
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp),
                )
            }
        } else {
            // 唯一入口：和首页「连接」同一个按钮样式，只把内距收窄，行高保持不变
            Button(
                onClick = onClick,
                enabled = enabled,
                shape = RoundedCornerShape(12.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 7.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = Home.brand1,
                    contentColor = Home.brandText,
                    disabledContainerColor = Home.brand1.copy(alpha = 0.35f),
                    disabledContentColor = Home.brandText.copy(alpha = 0.55f),
                ),
                // 按钮上只有「连接」两个字，读屏要补上是哪一台（整行可点取消后不再有其它落点）
                modifier = Modifier.semantics {
                    contentDescription = connectToLabel
                },
            ) {
                if (connecting) {
                    CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp, color = Home.brandText)
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.connecting), style = MaterialTheme.typography.labelLarge)
                } else {
                    Text(stringResource(R.string.connect), style = MaterialTheme.typography.labelLarge)
                }
            }
        }
    }
}
