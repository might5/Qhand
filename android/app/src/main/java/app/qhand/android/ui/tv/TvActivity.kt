package app.qhand.android.ui.tv

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent as AndroidKeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Backspace
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.DevicesOther
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.nativeKeyCode
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.qhand.android.QhandApp
import app.qhand.android.R
import app.qhand.android.controller.LanDevice
import app.qhand.android.controller.RemoteSession
import app.qhand.android.controller.VideoDecoder
import app.qhand.android.core.Code
import app.qhand.android.core.Codec
import app.qhand.android.core.Native
import app.qhand.android.core.OsKind
import app.qhand.android.core.PairingAsk
import app.qhand.android.core.Preset
import app.qhand.android.core.Problem
import app.qhand.android.data.DevicePapers
import app.qhand.android.data.SavedDevice
import app.qhand.android.data.Settings
import app.qhand.android.ui.BackToDismiss
import app.qhand.android.ui.ChoiceDialog
import app.qhand.android.ui.DismissLayer
import app.qhand.android.ui.DismissStack
import app.qhand.android.ui.LanAddr
import app.qhand.android.ui.Logo
import app.qhand.android.ui.Messages
import app.qhand.android.ui.OsAvatar
import app.qhand.android.ui.PRESENCE_EVERY_MS
import app.qhand.android.ui.PresenceTag
import app.qhand.android.ui.ServerPill
import app.qhand.android.ui.phone.RateDialog
import app.qhand.android.ui.phone.codecSettingName
import app.qhand.android.ui.phone.connRateText
import app.qhand.android.ui.phone.routeName
import app.qhand.android.ui.phone.validServer
import app.qhand.android.ui.session.SessionActivity
import app.qhand.android.ui.theme.QhandTheme
import app.qhand.android.ui.theme.Brand
import app.qhand.android.ui.theme.Home
import app.qhand.android.ui.theme.NearbyGlyph
import app.qhand.android.ui.theme.Mono
import kotlinx.coroutines.delay

/**
 * 电视上的主界面（从电视桌面打开）：只能看别的设备的画面。
 *
 * 和桌面端 / 手机端首页同一套形态：左边是「我的设备」——16:10 的封面卡网格，封面用那台电脑
 * 真实的桌面壁纸（取不到垫该系统的渐变底），名字与状态压在封面下沿；控制码不再常驻，
 * 收到顶栏「＋」的弹窗里（遥控器的数字键照样能直接输）。右边是附近可以直接连的电脑。
 * 全部可以用方向键 + 确认键操作；设备卡上长按确认键 / 按菜单键删除；右上角是设置。
 */
class TvActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            QhandTheme(dark = true) {
                var settings by remember { mutableStateOf(false) }
                // Surface 提供文字的默认颜色（深色背景上的浅色字）
                Surface(color = MaterialTheme.colorScheme.background, modifier = Modifier.fillMaxSize()) {
                    if (settings) TvSettings(onBack = { settings = false }) else TvHome(onSettings = { settings = true })
                }
            }
        }
    }
}

@Composable
private fun TvHome(onSettings: () -> Unit) {
    val app = QhandApp.instance
    val ctx = LocalContext.current
    val server by app.controller.server.collectAsState()
    val devices by app.devices.flow.collectAsState()
    val session by app.session.collectAsState()
    val phase = session?.phase?.collectAsState()?.value
    var code by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    // 控制码弹窗：首页不再常驻输入框（和桌面端 AddDialog、手机端顶栏「＋」同一个入口）
    var codeSheet by remember { mutableStateOf(false) }
    // 弹窗的两种输入：控制码（默认）或手动输入的局域网地址（见 [AddMode]）。发现层收不到对方时，
    // 地址是唯一还能连过去的通路——对方要是「只接收」，它连广播都不发（见 qhand-link 的 receive-only 档）
    var addMode by remember { mutableStateOf(AddMode.CODE) }
    // 手动输入的局域网地址：只写 IP 也行，端口由 `LanAddr.parse` 补上默认的 60000
    var addr by remember { mutableStateOf("") }
    // 弹窗里数字键盘的第一颗键：弹窗打开时焦点放上去，遥控器才按得动
    val firstKey = remember { FocusRequester() }
    // 顶栏「＋」：弹窗关着的时候焦点在它身上
    val addFocus = remember { FocusRequester() }
    // 每台电脑真实的那张桌面壁纸（连过才有），设备卡封面用它
    val papers by DevicePapers.papers.collectAsState()
    var opened by remember { mutableStateOf<RemoteSession?>(null) }
    var deleting by remember { mutableStateOf<SavedDevice?>(null) }
    // 对方要配对码（或者对方的身份变了，要重新配对）：数字键盘输入的是这一台的配对码。
    // 局域网直连的那台没有控制码，得凭地址交回 `startLanSession`（见 `PairingAsk`）
    var pairingFor by remember { mutableStateOf<PairingAsk?>(null) }
    // 右栏：false = 最近连接，true = 附近（同一局域网里可以直接连的，和桌面端右栏是同一件事）
    var nearTab by remember { mutableStateOf(false) }
    val peers by app.controller.peers.collectAsState()
    // 「附近」里连接成功过的（口径：只收连成功过的）：发现层过期也不消失，离线那档读它（见 LanSeenStore）
    val seen by app.lanSeen.items.collectAsState()
    // 对方在不在线：电视停在这一屏的时候每 12 秒问一轮（只用重连凭证问服务器，见 `ControllerClient.look`）。
    // 和手机端 / 桌面端同一套口径：没有重连凭证的那台不问，也就没有标记（不冒充「不在线」）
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
    // 附近占满整宽后左栏折叠成的那颗胶囊：焦点得放上去，遥控器才按得动
    val foldFocus = remember { FocusRequester() }
    // 从「附近」退回远程时，右栏那颗「附近」胶囊是刚出现的，焦点得还给它
    val nearKeyFocus = remember { FocusRequester() }
    var nearWasOpen by remember { mutableStateOf(false) }
    LaunchedEffect(nearTab) {
        if (nearTab) {
            app.controller.refreshPeers()
            nearWasOpen = true
            delay(60)
            runCatching { foldFocus.requestFocus() }
        } else if (nearWasOpen) {
            nearWasOpen = false
            delay(60)
            runCatching { nearKeyFocus.requestFocus() }
        }
    }
    // 每台设备卡片的焦点：删掉一台之后把焦点放到旁边那一台上（不然焦点丢了，遥控器按不动）
    val cardFocus = remember { HashMap<String, FocusRequester>() }
    var refocus by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { delay(60); runCatching { addFocus.requestFocus() } }
    // 弹窗开 / 关：焦点跟着走（弹窗里的键盘、或者首页顶栏那颗「＋」）
    LaunchedEffect(codeSheet) {
        delay(120)
        runCatching { (if (codeSheet) firstKey else addFocus).requestFocus() }
    }
    LaunchedEffect(session, phase) {
        val s = session ?: return@LaunchedEffect
        when (phase) {
            is RemoteSession.Phase.Live -> if (opened !== s) {
                opened = s
                // 连上了：弹窗收掉，不然从画面退回来还停在输码那层
                codeSheet = false
                code = ""
                addr = ""
                ctx.startActivity(Intent(ctx, SessionActivity::class.java))
            }
            is RemoteSession.Phase.Failed -> {
                // 局域网直连（没有控制码的那种）：「地址填错」和「地址没错但连不上」要分开说
                error = if (s.code.isEmpty()) lanProblem(ctx, phase.reason) else Messages.problem(ctx, phase.reason)
                if (phase.reason.needsPairing) {
                    pairingFor = PairingAsk(s.code, s.lanAddr, s.lanName, phase.reason)
                    code = ""
                    // 要重新配对：直接把输码的弹窗弹出来（原来这一块常驻在左栏）
                    codeSheet = true
                }
                app.endSession(s)
            }
            else -> {}
        }
    }

    val busy = phase is RemoteSession.Phase.Connecting
    val waitingCode = session?.code.takeIf { phase is RemoteSession.Phase.WaitingHost }

    fun connect(c: String) {
        // 输入的是配对码：带着它连刚才那台（局域网那台按地址原路回去）
        pairingFor?.let { ask ->
            if (c.length != 6) return
            pairingFor = null
            error = null
            code = ""
            // 对方身份变了（重装过）：输码认可新身份之后把旧公钥扔掉
            val forget = ask.problem.kind == "hostKeyChanged"
            val addr = ask.lanAddr
            if (addr != null) {
                app.startLanSession(addr, ask.lanName, pairing = c, forgetKey = forget)
            } else {
                app.startSession(ask.code, viewOnly = false, pairing = c, forgetKey = forget)
            }
            return
        }
        val parsed = Code.parse(c) ?: run {
            error = ctx.getString(R.string.problem_invalid_code)
            return
        }
        error = null
        app.startSession(parsed, viewOnly = false)
    }

    fun type(d: Char) {
        if (busy || code.length >= 6) return
        error = null
        code += d
        if (code.length == 6) connect(code)
    }

    /**
     * 手动输入的局域网地址：不走控制码那套（地址里有 `.` 和 `:`，也不是 6 位），
     * 输完按「连接」才连——地址长，抢在输到一半时自动连只会连到半截地址
     */
    fun connectAddr() {
        if (busy) return
        val parsed = LanAddr.parse(addr) ?: run {
            // 格式问题不走 Rust：当场说清该填成什么样（Rust 那边只会回英文 bad address）
            error = ctx.getString(R.string.lan_addr_invalid)
            return
        }
        error = null
        // 局域网直连没有控制码、也不进"我的设备"：名字先用输入的地址，连上之后对方会报它自己叫什么
        app.startLanSession(parsed, addr.trim(), peerId = null)
    }

    fun typeAddr(d: Char) {
        if (busy || addr.length >= LanAddr.MAX_LENGTH) return
        error = null
        addr += d
    }

    // 连接中 / 等它上线：占一层，返回键停掉这次连接
    DismissLayer(enabled = session != null && (busy || waitingCode != null), level = DismissStack.Level.SCREEN) {
        app.endSession()
        true
    }
    // 在输配对码：占一层，返回键放弃，变回输控制码
    DismissLayer(enabled = pairingFor != null && session == null, level = DismissStack.Level.PANEL) {
        pairingFor = null
        code = ""
        error = null
        true
    }

    fun delete(d: SavedDevice) {
        val i = devices.indexOfFirst { it.code == d.code }
        val rest = devices.filter { it.code != d.code }
        // 正在连接 / 等它上线：先停下（不然连上时又会被记进来）
        if (session?.code == d.code) app.endSession()
        app.devices.delete(d.code)
        cardFocus.remove(d.code)
        refocus = rest.getOrNull(i.coerceIn(0, (rest.size - 1).coerceAtLeast(0)))?.code ?: ""
    }

    LaunchedEffect(refocus) {
        val target = refocus ?: return@LaunchedEffect
        // 等对话框关上、列表重新排好
        delay(150)
        runCatching { (cardFocus[target] ?: addFocus).requestFocus() }
        refocus = null
    }

    Row(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .onPreviewKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                val k = e.key.nativeKeyCode
                // 弹窗停在地址模式：数字键输进地址，`.` 和 `:` 也认（外接键盘、带符号的遥控器）
                val addrTyping = addMode == AddMode.ADDR && pairingFor == null
                when {
                    // 数字键只在弹窗打开时才有意义（首页没有输入框了）
                    !codeSheet -> false
                    k in AndroidKeyEvent.KEYCODE_0..AndroidKeyEvent.KEYCODE_9 -> {
                        val d = '0' + (k - AndroidKeyEvent.KEYCODE_0)
                        if (addrTyping) typeAddr(d) else type(d)
                        true
                    }
                    k in AndroidKeyEvent.KEYCODE_NUMPAD_0..AndroidKeyEvent.KEYCODE_NUMPAD_9 -> {
                        val d = '0' + (k - AndroidKeyEvent.KEYCODE_NUMPAD_0)
                        if (addrTyping) typeAddr(d) else type(d)
                        true
                    }
                    k == AndroidKeyEvent.KEYCODE_DEL -> {
                        if (addrTyping) addr = addr.dropLast(1) else code = code.dropLast(1)
                        true
                    }
                    addrTyping && k == AndroidKeyEvent.KEYCODE_PERIOD -> {
                        typeAddr('.'); true
                    }
                    addrTyping && k == AndroidKeyEvent.KEYCODE_SEMICOLON -> {
                        typeAddr(':'); true
                    }
                    else -> false
                }
            }
            .padding(horizontal = 56.dp, vertical = 28.dp),
    ) {
        // 左：我的设备（封面卡网格）。「附近」展开时这一列折叠成一颗「远程」胶囊
        // （和手机端、桌面窄屏的 .nt-fold-toggle 同一个动作），附近列表占满整宽，点胶囊把设备这一列放回来
        if (nearTab) {
            TvKey(
                label = stringResource(R.string.tab_connect),
                icon = Icons.Outlined.DevicesOther,
                accent = true,
                wide = true,
                modifier = Modifier.focusRequester(foldFocus),
            ) { nearTab = false }
        } else Column(Modifier.weight(1f).fillMaxHeight()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Logo(44.dp)
                Spacer(Modifier.width(16.dp))
                Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineMedium)
                Spacer(Modifier.width(20.dp))
                ServerPill(server)
                Spacer(Modifier.weight(1f))
                // 顶栏「＋」：控制码收进弹窗（桌面端顶栏那颗「＋」、手机端同一位置）
                TvKey(icon = Icons.Outlined.Add, modifier = Modifier.focusRequester(addFocus)) {
                    // 每次打开都从控制码模式起步（上次填的地址留着，方便改一个数字重试）
                    addMode = AddMode.CODE
                    codeSheet = true
                }
            }
            Spacer(Modifier.height(18.dp))
            Text(
                stringResource(R.string.my_devices),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 4.dp, bottom = 10.dp),
            )
            if (devices.isEmpty()) {
                Text(stringResource(R.string.tv_recent_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else {
                // 和桌面端 .hc-grid 同一个形态：16:10 封面卡排成网格（电视屏宽两列，卡够大、遥控器好停）
                LazyVerticalGrid(
                    columns = GridCells.Fixed(2),
                    modifier = Modifier.weight(1f),
                    // 上下各留 12dp：焦点时的 1.03 放大加焦点白框会溢出卡片自己的布局边界，而网格只
                    // 裁上下（滚动方向），首行顶边贴着网格顶边时白框上沿就被削掉——留出这段余量
                    contentPadding = PaddingValues(vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    gridItems(devices, key = { it.code }) { d ->
                        val focus = cardFocus.getOrPut(d.code) { FocusRequester() }
                        TvDeviceCard(
                            d = d,
                            paper = papers[d.code],
                            waiting = waitingCode == d.code,
                            connecting = busy && session?.code == d.code,
                            presence = presence[d.code],
                            modifier = Modifier.focusRequester(focus),
                            onDelete = { deleting = d },
                        ) {
                            if (waitingCode == d.code) app.endSession() else connect(d.code)
                        }
                    }
                }
                Spacer(Modifier.height(10.dp))
                Text(
                    stringResource(R.string.tv_device_delete_hint),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
        }

        Spacer(Modifier.width(if (nearTab) 20.dp else 56.dp))

        // 右：附近（同一局域网里可以直接连的，和桌面端右栏是同一件事）
        Column(Modifier.weight(1f).fillMaxHeight()) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                // 右栏只有一颗「附近」胶囊（桌面端右栏的 .nt-near-toggle）：点开附近摊满整宽；
                // 附近摊开后这一行不再有切换键，只剩设置
                if (!nearTab) {
                    TvKey(
                        stringResource(R.string.near),
                        wide = true,
                        leading = { NearbyGlyph(26.dp) },
                        modifier = Modifier.focusRequester(nearKeyFocus),
                    ) { nearTab = true }
                }
                Spacer(Modifier.weight(1f))
                TvKey(stringResource(R.string.tab_settings), icon = Icons.Outlined.Settings, wide = true) { onSettings() }
            }
            Spacer(Modifier.height(16.dp))
            // 局域网直连的那一台（"附近"里点的）：只有它自己转圈，别的设备还能点
            val lanAddr = session?.takeIf { it.code.isEmpty() }?.lanAddr
            val lanConnecting = lanAddr != null &&
                (phase is RemoteSession.Phase.Connecting || phase is RemoteSession.Phase.Reconnecting ||
                    phase is RemoteSession.Phase.Live || phase is RemoteSession.Phase.WaitingHost)
            // 连过、但这会儿没被发现到的那些（指纹或地址任一对上就算在线，不重复列第二遍）
            val offline = seen.filter { s -> peers.none { it.id == s.id || it.addr == s.addr } }
            // 只有空态才需要一行说明：有对端时列表直接顶上，不再重复一个"附近"标题
            if (peers.isEmpty() && offline.isEmpty()) {
                Text(
                    stringResource(R.string.near_empty),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodyMedium,
                )
                Spacer(Modifier.height(10.dp))
                // 发现层收不到对方的时候（不同子网、对方设成「只接收」不广播）只剩这一条路
                TvKey(label = stringResource(R.string.tv_use_addr), wide = true) {
                    addMode = AddMode.ADDR
                    codeSheet = true
                }
                Spacer(Modifier.height(10.dp))
            }
            LazyColumn(
                Modifier.weight(1f, fill = false),
                // 和设备卡网格同理：留一点上下余量，首行/末行焦点放大时白框上沿才不会被列表边界削掉
                contentPadding = PaddingValues(vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                items(peers, key = { it.id }) { d ->
                    val mine = lanConnecting && lanAddr == d.addr
                    TvNearCard(d, connecting = mine) {
                        // 正在连的就是它：不重复发；连的是别的一台：直接换成这一台
                        if (!mine) app.startLanSession(d.addr, d.title, peerId = d.id)
                    }
                }
                // 连接成功过的：不随发现层过期消失，排成第二档标"不在线"；只有这一档给移除
                if (offline.isNotEmpty()) {
                    item(key = "seen-title") {
                        Text(
                            stringResource(R.string.near_saved),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.labelLarge,
                        )
                    }
                    items(offline, key = { "seen-${it.id}" }) { s ->
                        TvNearCard(
                            d = s.offlineDevice(),
                            connecting = false,
                            offline = true,
                            onForget = { app.lanSeen.forget(s.id) },
                            onClick = {},
                        )
                    }
                }
            }
        }
    }

    if (codeSheet) {
        TvCodeSheet(
            code = code,
            busy = busy,
            error = error,
            pairing = pairingFor != null,
            addrMode = addMode == AddMode.ADDR && pairingFor == null,
            addr = addr,
            firstKey = firstKey,
            onType = { type(it) },
            onTypeAddr = { typeAddr(it) },
            onMode = { addMode = it; error = null },
            onDropLast = {
                // 退格键回哪儿：弹窗停在哪个模式就退哪个，不然地址模式下按退格会静默什么都不做
                if (addMode == AddMode.ADDR && pairingFor == null) addr = addr.dropLast(1) else code = code.dropLast(1)
                error = null
            },
            onConnect = { if (addMode == AddMode.ADDR && pairingFor == null) connectAddr() else connect(code) },
            // 关弹窗就是放弃这次连接：配对模式一并退掉，不然下次打开还会拿输的码去配上次那台
            onDismiss = { codeSheet = false; code = ""; addr = ""; error = null; pairingFor = null; addMode = AddMode.CODE },
        )
    }

    deleting?.let { d ->
        val focus = remember { FocusRequester() }
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(stringResource(R.string.device_delete_title)) },
            text = { Text(stringResource(R.string.device_delete_text, d.title().ifBlank { Code.format(d.code) })) },
            confirmButton = {
                TextButton(
                    onClick = {
                        deleting = null
                        delete(d)
                    },
                    modifier = Modifier.focusRequester(focus),
                ) { Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(R.string.cancel)) } },
        )
        LaunchedEffect(Unit) {
            delay(100)
            runCatching { focus.requestFocus() }
        }
    }
}

/**
 * 一台保存的设备：和桌面端 `.hc-card` 同一个形态——16:10 一整块封面（真壁纸 → 该系统的渐变底），
 * 名字与状态压在封面下沿。确认键：连接；长按确认键 / 菜单键：删除（松开之后才弹出确认，
 * 免得这次的松开落到对话框的按钮上）
 */
@OptIn(ExperimentalFoundationApi::class)   // combinedClickable：一颗组件同时接鼠标左键与长按
@Composable
private fun TvDeviceCard(
    d: SavedDevice,
    paper: ImageBitmap?,
    waiting: Boolean,
    connecting: Boolean,
    presence: Boolean?,
    modifier: Modifier = Modifier,
    onDelete: () -> Unit,
    onClick: () -> Unit,
) {
    val ctx = LocalContext.current
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val longPress = remember { booleanArrayOf(false) }
    val shape = RoundedCornerShape(18.dp)
    Box(
        modifier
            .fillMaxWidth()
            .aspectRatio(16f / 10f)
            .scale(if (focused) 1.03f else 1f)
            .onPreviewKeyEvent { e ->
                val k = e.key.nativeKeyCode
                when {
                    k == AndroidKeyEvent.KEYCODE_MENU -> {
                        if (e.type == KeyEventType.KeyUp) onDelete()
                        true
                    }
                    k == AndroidKeyEvent.KEYCODE_DPAD_CENTER || k == AndroidKeyEvent.KEYCODE_ENTER || k == AndroidKeyEvent.KEYCODE_NUMPAD_ENTER -> {
                        when (e.type) {
                            // 按住不放时系统会重复发按下事件（大约半秒之后）：算长按
                            KeyEventType.KeyDown -> longPress[0] = e.nativeKeyEvent.repeatCount > 0
                            KeyEventType.KeyUp -> {
                                if (longPress[0]) onDelete() else onClick()
                                longPress[0] = false
                            }
                        }
                        true
                    }
                    else -> false
                }
            }
            // 外接鼠标：左键就是「连这台」，按住不放和遥控器长按确认键一样是删（行内删除键已经去掉）。
            // 键盘那条（确认键和长按、菜单键）已经在上面 onPreviewKeyEvent 里吃掉并返回 true，
            // 不会再传到这里重复触发
            .combinedClickable(
                interactionSource = interaction,
                indication = null,
                onClick = { if (!connecting) onClick() },
                onLongClick = onDelete,
            ),
    ) {
        // 内容层：圆角裁剪只裁封面和压在上面的文字（等于 .hc-cover 的 overflow: hidden），
        // 焦点白框留在这一层外面画，不然描边会被圆角裁掉一半
        Box(
            Modifier
                .matchParentSize()
                .clip(shape)
                .background(paperBrush(d.hostOs)),
        ) {
            // 封面：对方那台电脑真实的桌面壁纸；没连过（还没收到）就留该系统的渐变底
            if (paper != null) {
                Image(paper, null, Modifier.matchParentSize(), contentScale = ContentScale.Crop)
            }
            // 下沿压一层黑：封面明暗不定，名字和状态才压得住（等于桌面端 .hc-body 的文字阴影）
            Box(
                Modifier
                    .matchParentSize()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.58f)))),
            )
            Column(
                Modifier
                    .align(Alignment.BottomStart)
                    // 右边留 30dp：连接中的转圈压在右下角，字得躲开它
                    .padding(start = 14.dp, end = 30.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                // 名称行：名字占满剩余宽度、放不下就截尾，在线标记钉在最右端（和手机端 / iOS `TileCaption` 同一处）
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        d.title().ifBlank { Code.format(d.code) },
                        modifier = Modifier.weight(1f),
                        fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        style = TextStyle(shadow = coverShadow),
                    )
                    presence?.let {
                        Spacer(Modifier.width(8.dp))
                        // 电视远看：圆点和文字都比手机端放大一号
                        PresenceTag(it, fontSize = 12.sp, dot = 8.dp)
                    }
                }
                val sub = when {
                    waiting -> stringResource(R.string.device_waiting_tv)
                    connecting -> stringResource(R.string.connecting)
                    else -> listOf(Code.format(d.code), d.hostOs, Messages.ago(ctx, d.lastUsed))
                        .filter { it.isNotBlank() }
                        .joinToString(" · ")
                }
                Text(
                    sub,
                    fontSize = 12.sp,
                    color = if (waiting) Brand.warn else Color.White.copy(alpha = 0.78f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    style = TextStyle(shadow = coverShadow),
                )
            }
            if (connecting) {
                Box(Modifier.align(Alignment.BottomEnd).padding(end = 14.dp, bottom = 14.dp)) {
                    CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = Color.White)
                }
            }
        }
        // 焦点白框：和桌面端 .hc-card:focus-visible 的 outline 同一个意思——单独一层画在裁剪之外，
        // 2dp 一整圈四边都看得见（原先跟封面一起被 clip，边缘只剩半宽、圆角处还会缺一块）
        Box(
            Modifier
                .matchParentSize()
                .border(2.dp, if (focused) Brand.c1 else Color.Transparent, shape),
        )
    }
}

/**
 * 添加设备的两种输入：[CODE] 控制码（6 位，走服务器中转），[ADDR] 手动输入的局域网地址（直连）。
 * 对方不在同一个发现层里时（子网不同、对方是「只接收」不广播），只有 [ADDR] 还能连过去。
 */
private enum class AddMode { CODE, ADDR }

/**
 * 控制码 / 局域网地址弹窗：顶栏「＋」唤起。首页不再常驻输入框——和桌面端把添加设备收进 `AddDialog`、
 * 手机端收进顶栏「＋」的 sheet 是同一个动作。遥控器的数字键照样能直接输。
 *
 * 地址模式只用自绘键盘：电视上不保证有输入法，系统输入框在没 IME 的机器上等于没法用。
 * 键盘比控制码多一行 `.0:`——地址要靠这两个符号。
 */
@Composable
private fun TvCodeSheet(
    code: String,
    busy: Boolean,
    error: String?,
    pairing: Boolean,
    addrMode: Boolean,
    addr: String,
    firstKey: FocusRequester,
    onType: (Char) -> Unit,
    onTypeAddr: (Char) -> Unit,
    onMode: (AddMode) -> Unit,
    onDropLast: () -> Unit,
    onConnect: () -> Unit,
    onDismiss: () -> Unit,
) {
    // 刚才那一下是鼠标还是遥控器：遥控器才画焦点框。默认不画——弹窗一打开焦点就落在「1」上，
    // 一进来就白着一颗键，看着像「只有这颗能点」（那阵子鼠标点哪都没反应，印象更差）
    var keyRing by remember { mutableStateOf(false) }
    // usePlatformDefaultWidth：Dialog 默认宽度上限（约 560dp）是给手机竖屏的，电视上会让卡片只占半边
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        CompositionLocalProvider(LocalTvFocusRing provides keyRing) {
        Surface(shape = RoundedCornerShape(26.dp), color = MaterialTheme.colorScheme.surface) {
            Column(
                Modifier
                    // 电视按大屏重排：占屏宽三分之二（上限 800dp），内容整体居中，键和字都比手机那套大一号。
                    // 竖向要压住——1080p 的电视只有 720dp 高，四行键盘加标题一行一行堆起来很容易顶到边
                    .fillMaxWidth(0.68f)
                    .widthIn(max = 800.dp)
                    .padding(horizontal = 44.dp, vertical = 24.dp)
                    // 鼠标或手指一碰，焦点框就收起来（只看着，不消费事件）
                    .pointerInput(Unit) {
                        awaitPointerEventScope {
                            while (true) {
                                awaitPointerEvent()
                                keyRing = false
                            }
                        }
                    }
                    // 弹窗是独立的窗口，首页那层按键拦截收不到这里的事件：遥控器的数字键在这儿接
                    .onPreviewKeyEvent { e ->
                        if (e.type == KeyEventType.KeyDown) keyRing = true
                        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        val k = e.key.nativeKeyCode
                        when {
                            k in AndroidKeyEvent.KEYCODE_0..AndroidKeyEvent.KEYCODE_9 -> {
                                val d = '0' + (k - AndroidKeyEvent.KEYCODE_0)
                                if (addrMode) onTypeAddr(d) else onType(d)
                                true
                            }
                            k in AndroidKeyEvent.KEYCODE_NUMPAD_0..AndroidKeyEvent.KEYCODE_NUMPAD_9 -> {
                                val d = '0' + (k - AndroidKeyEvent.KEYCODE_NUMPAD_0)
                                if (addrMode) onTypeAddr(d) else onType(d)
                                true
                            }
                            k == AndroidKeyEvent.KEYCODE_DEL -> {
                                onDropLast(); true
                            }
                            // 地址里的两个符号：外接键盘的 `.`（小键盘的 `.` 是 NUMPAD_DECIMAL）和 `:`
                            addrMode && (k == AndroidKeyEvent.KEYCODE_PERIOD || k == AndroidKeyEvent.KEYCODE_NUMPAD_DOT) -> {
                                onTypeAddr('.'); true
                            }
                            addrMode && k == AndroidKeyEvent.KEYCODE_SEMICOLON -> {
                                onTypeAddr(':'); true
                            }
                            else -> false
                        }
                    },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    stringResource(
                        when {
                            pairing -> R.string.pairing_title
                            addrMode -> R.string.tv_enter_addr
                            else -> R.string.tv_enter_code
                        },
                    ),
                    fontSize = 28.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    stringResource(
                        when {
                            pairing -> R.string.pairing_hint
                            addrMode -> R.string.tv_enter_addr_hint
                            else -> R.string.tv_enter_code_hint
                        },
                    ),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontSize = 16.sp,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                )
                Spacer(Modifier.height(14.dp))
                Row(
                    // 地址是一整串、要占满一行；控制码是六颗固定宽的格子，宽度交给内容，
                    // 由外层 Column 的 CenterHorizontally 居中。
                    // 这里不能再套 spacedBy(16dp)：卡片内容区只有 456dp，六颗 64dp 加格子间的
                    // 显式留缝已经是 444dp，再按每缝 16dp 补 5 道就是 524dp，最后一格会被右边裁掉
                    if (addrMode) Modifier.fillMaxWidth() else Modifier,
                    horizontalArrangement = if (addrMode) Arrangement.spacedBy(16.dp) else Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (addrMode) {
                        // 地址是一整串，不是一格一位：占满整行宽度（长了字号缩一档），电视上看着像一条输入条
                        val cell = RoundedCornerShape(14.dp)
                        Box(
                            Modifier
                                .weight(1f)
                                .height(68.dp)
                                .background(MaterialTheme.colorScheme.surfaceContainerHighest, cell)
                                .border(
                                    2.dp,
                                    if (error != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary,
                                    cell,
                                )
                                .padding(horizontal = 24.dp),
                            contentAlignment = Alignment.CenterStart,
                        ) {
                            Text(
                                addr,
                                fontFamily = Mono,
                                fontSize = if (addr.length > 22) 22.sp else 28.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                            )
                        }
                    } else {
                        for (i in 0 until 6) {
                            // 六位控制码：格子之间留缝，中间（三位一组）留大一点的缝
                            if (i > 0) Spacer(Modifier.width(if (i == 3) 20.dp else 10.dp))
                            val cell = RoundedCornerShape(14.dp)
                            Box(
                                Modifier
                                    .size(width = 64.dp, height = 72.dp)
                                    // 格子只放一位数字，不需要圆角裁剪：裁了只会把 2dp 高亮描边削掉一半
                                    .background(MaterialTheme.colorScheme.surfaceContainerHighest, cell)
                                    .border(
                                        2.dp,
                                        if (error != null) MaterialTheme.colorScheme.error else if (i == code.length) MaterialTheme.colorScheme.primary else Color.Transparent,
                                        cell,
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(code.getOrNull(i)?.toString() ?: "", fontFamily = Mono, fontSize = 34.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                    if (busy) CircularProgressIndicator(Modifier.size(32.dp))
                }
                Text(
                    error ?: "",
                    color = if (error != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                    // 地址模式的提示是整句中文（格式错 / 连不上），一行装不下
                    fontSize = 16.sp,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 24.dp),
                )
                Spacer(Modifier.height(6.dp))
                // 数字键盘（地址模式多一行 `.0:`）。一行三颗 140dp 的键，加间距正好 452dp
                val rows = if (addrMode) listOf("123", "456", "789", ".0:") else listOf("123", "456", "789")
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    rows.forEachIndexed { r, row ->
                        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                            row.forEachIndexed { c, d ->
                                TvKey(
                                    label = d.toString(),
                                    modifier = if (r == 0 && c == 0) Modifier.focusRequester(firstKey) else Modifier,
                                    width = 140.dp,
                                    height = 68.dp,
                                    labelSize = 28.sp,
                                ) { if (addrMode) onTypeAddr(d) else onType(d) }
                            }
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        TvKey(icon = Icons.AutoMirrored.Outlined.Backspace, width = 140.dp, height = 68.dp) { onDropLast() }
                        if (addrMode) {
                            // 地址不等六位，也就不自动连：输完自己按「连接」（半截地址连过去只会白等一轮）
                            TvKey(
                                label = stringResource(R.string.connect),
                                accent = true,
                                enabled = addr.isNotEmpty() && !busy,
                                width = 296.dp,
                                height = 68.dp,
                                labelSize = 28.sp,
                            ) { onConnect() }
                        } else {
                            TvKey(label = "0", width = 140.dp, height = 68.dp, labelSize = 28.sp) { onType('0') }
                            TvKey(
                                label = stringResource(R.string.connect),
                                accent = true,
                                enabled = code.length == 6 && !busy,
                                width = 140.dp,
                                height = 68.dp,
                                labelSize = 28.sp,
                            ) { onConnect() }
                        }
                    }
                }
                // 两种模式互相切换：配对（对方要配对码）时只有控制码，不给切
                if (!pairing) {
                    Spacer(Modifier.height(12.dp))
                    TvKey(
                        label = stringResource(if (addrMode) R.string.tv_use_code else R.string.tv_use_addr),
                        wide = true,
                        width = 452.dp,
                        height = 64.dp,
                        labelSize = 22.sp,
                    ) { onMode(if (addrMode) AddMode.CODE else AddMode.ADDR) }
                }
            }
        }
        } // CompositionLocalProvider(LocalTvFocusRing)：焦点框开关只在这个弹窗里生效
    }
}

/**
 * 局域网直连失败时说什么。Rust 那边把「地址解析不了」也报成 `failed` + 英文 `bad address: …`，
 * 在电视上直接抖一句英文没人看得懂，所以拆开：`detail` 里是 bad address = 地址填错，
 * 其余（超时、连不上、对方不在）都是"地址没错但没连上"。
 */
private fun lanProblem(ctx: Context, p: Problem): String = when {
    p.detail?.contains("bad address") == true -> ctx.getString(R.string.lan_addr_invalid)
    // 对方不认这台（要配对 / 身份变了）：这条走原来的提示，`PairingAsk` 会接着把配对码流程拉起来
    p.needsPairing -> Messages.problem(ctx, p)
    else -> ctx.getString(R.string.lan_addr_unreachable)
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

/** 要不要画焦点框（白底 + 放大）。焦点框是给遥控器看的，它得知道现在停在哪颗键上；
 * 鼠标有指针，再画一圈白底反而像「只有这颗能点」。切换见 `TvCodeSheet` */
private val LocalTvFocusRing = compositionLocalOf { true }

/** 封面上的字：一层淡阴影，浅色壁纸上也读得清 */
private val coverShadow = Shadow(color = Color.Black.copy(alpha = 0.45f), offset = Offset(0f, 1f), blurRadius = 4f)

@Composable
private fun TvKey(
    label: String? = null,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    /** 非 `ImageVector` 的自绘图标（如绿色圆底的「附近」`NearbyGlyph`），画在文字前面 */
    leading: (@Composable () -> Unit)? = null,
    accent: Boolean = false,
    enabled: Boolean = true,
    wide: Boolean = false,
    height: androidx.compose.ui.unit.Dp = 48.dp,
    /** 固定宽度。电视那个添加设备的弹窗要按大屏重排，手机这套 76dp 在 1080p 上太小；null 走原来的规则 */
    width: androidx.compose.ui.unit.Dp? = null,
    /** 键上的字多大。和 [width] 一起放大 */
    labelSize: androidx.compose.ui.unit.TextUnit = 22.sp,
    onClick: () -> Unit,
) {
    // 焦点状态从 clickable 的 interactionSource 读：点一下、聚焦、遥控器确认都走 clickable 同一个节点，
    // 不再自己挂 onFocusChanged + focusable 两套焦点源（容易不同步）
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val ring = focused && LocalTvFocusRing.current
    val bg = when {
        ring -> Color.White
        accent && enabled -> MaterialTheme.colorScheme.primary
        else -> MaterialTheme.colorScheme.surfaceContainerHigh
    }
    val fg = when {
        ring -> Color(0xFF1C1C1C)
        !enabled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.4f)
        else -> MaterialTheme.colorScheme.onSurface
    }
    Row(
        modifier
            .height(height)
            .then(
                when {
                    width != null -> Modifier.width(width)
                    wide -> Modifier
                    label != null && label.length > 1 -> Modifier.width(120.dp)
                    else -> Modifier.width(76.dp)
                },
            )
            .scale(if (ring) 1.06f else 1f)
            .clip(RoundedCornerShape(14.dp))
            .background(bg)
            // 触摸、外接鼠标左键、遥控器确认键三条路都交给 clickable。以前拆成 clickOnCenter +
            // pointerTap + focusable 三段：鼠标按下时内层 focusable 先把这次 Press 拿去聚焦，
            // 外层 detectTapGestures 就看不到「还没被消费的落下」，鼠标点这个弹窗里的键全都没反应
            // （遥控器的数字键走 onPreviewKeyEvent，跟焦点无关，所以一直好用）
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled,
                onClick = onClick,
            )
            .padding(horizontal = 18.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        icon?.let { Icon(it, label, tint = fg) }
        leading?.let { it(); if (label != null) Spacer(Modifier.width(10.dp)) }
        if (icon != null && label != null && wide) Spacer(Modifier.width(10.dp))
        if (label != null && (icon == null || wide)) Text(label, color = fg, fontSize = labelSize, fontWeight = FontWeight.Medium)
    }
}

@Composable
private fun TvSettings(onBack: () -> Unit) {
    val app = QhandApp.instance
    // 「连接默认」是一整页：跟服务器那几项不一样，它是即时生效的，自己订阅设置（见 [TvConnDefaults]）
    var connDefaults by remember { mutableStateOf(false) }
    if (connDefaults) {
        TvConnDefaults(onBack = { connDefaults = false })
        return
    }
    val s = app.settings.value
    var server by remember { mutableStateOf(s.server) }
    var fp by remember { mutableStateOf(s.fingerprint) }
    var name by remember { mutableStateOf(s.deviceName) }
    val serverOk = validServer(server)
    val fpError = Native.checkFingerprint(fp)
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    // 设置页是一整屏：它本身占最低层级，里面若还开着面板由 DismissStack 先关内层
    BackToDismiss(onEmpty = { onBack(); true })

    Column(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 96.dp, vertical = 28.dp),
    ) {
        Text(stringResource(R.string.tab_settings), style = MaterialTheme.typography.headlineMedium)
        Spacer(Modifier.height(24.dp))
        OutlinedTextField(
            value = server,
            onValueChange = { server = it },
            label = { Text(stringResource(R.string.server_address)) },
            isError = !serverOk,
            supportingText = { Text(if (serverOk) stringResource(R.string.server_address_hint) else stringResource(R.string.server_address_invalid)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
            modifier = Modifier.fillMaxWidth().focusRequester(first),
        )
        OutlinedTextField(
            value = fp,
            onValueChange = { fp = it },
            label = { Text(stringResource(R.string.server_fingerprint)) },
            isError = fpError != null,
            supportingText = { Text(if (fpError != null) stringResource(R.string.fingerprint_invalid) else stringResource(R.string.fingerprint_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = name,
            onValueChange = { name = it },
            label = { Text(stringResource(R.string.device_name)) },
            placeholder = { Text(app.settings.deviceName()) },
            supportingText = { Text(stringResource(R.string.device_name_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(16.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            TvKey(stringResource(R.string.save), accent = true, enabled = serverOk && fpError == null, wide = true) {
                app.updateSettings {
                    // 改了指纹：第一次连接时记下的那个也不要了（清空指纹 = 下次连接时重新记）
                    val reset = fp.trim() != it.fingerprint
                    it.copy(
                        server = server.trim(),
                        fingerprint = fp.trim(),
                        deviceName = name.trim(),
                        trustedServer = if (reset) "" else it.trustedServer,
                        trustedFp = if (reset) "" else it.trustedFp,
                    )
                }
                onBack()
            }
            TvKey(stringResource(R.string.cancel), wide = true) { onBack() }
        }
        Spacer(Modifier.height(20.dp))
        // 电视上没有手机那套设置页：画质 / 帧率 / 编码 / 防窥 / 选路这组「连接默认」只能从这里进
        // （手机端的入口在设置页「视频与画面」「网络与设备」里，写的是同一份 Settings）
        TvSettingRow(
            title = stringResource(R.string.conn_defaults),
            summary = "${connRateText(s)} · ${stringResource(R.string.fps_value, s.fps)} · ${routeName(s.route)}",
        ) { connDefaults = true }
        Spacer(Modifier.height(24.dp))
        Text(stringResource(R.string.data_note), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(
            stringResource(R.string.version_value, app.packageManager.getPackageInfo(app.packageName, 0).versionName ?: "", Native.protocolVersion()),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/**
 * 电视上的一行设置：左边标题、右边当前值，确认键（或鼠标点一下）打开。
 * 焦点高亮和 [TvKey] 同一套（白底黑字 + 放大），遥控器一眼看得出停在哪一行。
 */
@Composable
private fun TvSettingRow(
    title: String,
    summary: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val bg = if (focused) Brand.c1 else MaterialTheme.colorScheme.surfaceContainerHigh
    val fg = if (focused) Color.White else MaterialTheme.colorScheme.onSurface
    val sub = if (focused) Color.White.copy(alpha = 0.85f) else MaterialTheme.colorScheme.onSurfaceVariant
    Row(
        modifier
            .fillMaxWidth()
            .height(60.dp)
            .scale(if (focused) 1.02f else 1f)
            .clip(RoundedCornerShape(14.dp))
            .background(bg)
            .clickable(
                interactionSource = interaction,
                indication = null,
                onClick = onClick,
            )
            .padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, color = fg, fontSize = 22.sp, fontWeight = FontWeight.Medium)
        Spacer(Modifier.weight(1f))
        Text(summary, color = sub, fontSize = 20.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.width(10.dp))
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = fg)
    }
}

/**
 * 电视上的「连接默认」：每次连接开始时用的那套参数。
 *
 * 手机端的入口在设置页的「视频与画面」（画质 / 帧率 / 编码 / 窗口满屏 / 防窥）和「网络与设备」（选路）里；
 * 电视上没有那个设置页，于是单开一页，对话框直接复用手机端那一套，写的是同一份 [Settings]
 * （[app.qhand.android.controller.RemoteSession] 开局按 preset / fps / bitrateKbps / codec /
 * fillWindows / privacy / route 开画质、铺满、防窥与选路）。改完只影响下一次连接，不打断正在跑的会话。
 */
@Composable
private fun TvConnDefaults(onBack: () -> Unit) {
    val app = QhandApp.instance
    val s by app.settings.flow.collectAsState()
    var dialog by remember { mutableStateOf<String?>(null) }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    // 整屏页占最低层级：里面开着对话框时，返回键先关对话框（和手机端设置页同一套）
    BackToDismiss(onEmpty = { onBack(); true })
    val onText = stringResource(R.string.on)
    val offText = stringResource(R.string.off)

    Column(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 96.dp, vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            TvKey(icon = Icons.AutoMirrored.Outlined.ArrowBack) { onBack() }
            Spacer(Modifier.width(16.dp))
            Text(stringResource(R.string.conn_defaults), style = MaterialTheme.typography.headlineMedium)
        }
        Spacer(Modifier.height(10.dp))
        // 码率滑块吸上档位就记 preset（码率交回给这一档、记 0），停在自由值就只记 bitrateKbps —— 与手机端同一套规则
        TvSettingRow(
            title = stringResource(R.string.default_quality),
            summary = connRateText(s),
            modifier = Modifier.focusRequester(first),
        ) { dialog = "rate" }
        TvSettingRow(stringResource(R.string.quality_fps), stringResource(R.string.fps_value, s.fps)) { dialog = "fps" }
        TvSettingRow(stringResource(R.string.codec), codecSettingName(s.codec)) { dialog = "codec" }
        TvSettingRow(stringResource(R.string.av_sync), if (s.avSync) onText else offText) { dialog = "avSync" }
        TvSettingRow(stringResource(R.string.fill_windows), if (s.fillWindows) onText else offText) { dialog = "fill" }
        TvSettingRow(stringResource(R.string.privacy_toggle), if (s.privacy) onText else offText) { dialog = "privacy" }
        TvSettingRow(stringResource(R.string.route_pref), routeName(s.route)) { dialog = "route" }
        Spacer(Modifier.height(6.dp))
        Text(
            stringResource(R.string.conn_defaults_note),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
        )
    }

    when (dialog) {
        "rate" -> RateDialog(
            title = stringResource(R.string.default_quality),
            kbps = if (s.bitrateKbps > 0) s.bitrateKbps else Preset.of(s.preset).rateKbps,
            onDismiss = { dialog = null },
            onPick = { kbps ->
                dialog = null
                val p = Preset.ofKbps(kbps)
                app.updateSettings {
                    if (p != null) it.copy(preset = p.id, bitrateKbps = 0)
                    else it.copy(bitrateKbps = kbps)
                }
            },
        )
        "fps" -> ChoiceDialog(
            title = stringResource(R.string.quality_fps),
            options = Settings.FPS_LEVELS,
            selected = s.fps,
            label = { f -> Text(stringResource(R.string.fps_value, f)) },
            onDismiss = { dialog = null },
            onSelect = { f ->
                dialog = null
                // 只决定下次连接的帧率：会话里画质面板改的那一档只对这次有效（同手机端、桌面端）
                app.updateSettings { it.copy(fps = f) }
            },
        )
        "codec" -> {
            // 本机解码器能解的格式：静态集合，进对话框时读一次
            val decodable = remember { VideoDecoder.decodable.toSet() }
            // 第一项是「自动」（存空字符串：双方都支持时用压缩率最高的），其余按压缩率从高到低
            ChoiceDialog(
                title = stringResource(R.string.codec),
                options = listOf("") + Codec.PRIORITY.map { it.wire },
                selected = Codec.fromWire(s.codec)?.wire ?: "",
                label = { wire ->
                    val c = Codec.fromWire(wire)
                    Column {
                        Text(c?.label ?: stringResource(R.string.codec_auto))
                        if (c != null && c !in decodable) {
                            Text(
                                stringResource(R.string.codec_undecodable),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                },
                onDismiss = { dialog = null },
                onSelect = { wire ->
                    dialog = null
                    app.updateSettings { it.copy(codec = wire) }
                },
            )
        }
        "avSync" -> ChoiceDialog(
            title = stringResource(R.string.av_sync),
            options = listOf(false, true),
            selected = s.avSync,
            label = { on -> Text(if (on) onText else offText) },
            onDismiss = { dialog = null },
            onSelect = { on ->
                dialog = null
                // 只记进「连接默认」：每次连上由 RemoteSession 的 avSyncOn 按它摆好。
                // 它同时是自动音画同步的总闸（开着才有一动就断、安静 30 秒再恢复）
                app.updateSettings { it.copy(avSync = on) }
            },
        )
        "privacy" -> ChoiceDialog(
            title = stringResource(R.string.privacy_toggle),
            options = listOf(false, true),
            selected = s.privacy,
            label = { on -> Text(if (on) onText else offText) },
            onDismiss = { dialog = null },
            onSelect = { on ->
                dialog = null
                app.updateSettings { it.copy(privacy = on) }
            },
        )
        "fill" -> ChoiceDialog(
            title = stringResource(R.string.fill_windows),
            options = listOf(false, true),
            selected = s.fillWindows,
            label = { on -> Text(if (on) onText else offText) },
            onDismiss = { dialog = null },
            onSelect = { on ->
                dialog = null
                // 只记进「连接默认」：每次连上（含重连）由 RemoteSession.pushFill 表态一次
                app.updateSettings { it.copy(fillWindows = on) }
            },
        )
        "route" -> ChoiceDialog(
            title = stringResource(R.string.route_pref),
            options = Settings.ROUTES,
            selected = s.route,
            label = { id -> Text(routeName(id)) },
            onDismiss = { dialog = null },
            onSelect = { id ->
                dialog = null
                // 选路偏好只影响下面这次连接（含重连），不打断当前会话
                app.updateSettings { it.copy(route = id) }
            },
        )
    }
}

/**
 * "附近"里的一台（同一局域网、不用控制码直连）：卡片本身不接确认键，只有卡片里那颗「连接」
 * 按钮才发起连接——遥控器把焦点移到按钮上再按确认，鼠标同理只认按钮。
 * 对方不接受连接 / 正被别人用着时按不动，和手机端、桌面端一个判断。
 */
@Composable
private fun TvNearCard(
    d: LanDevice,
    connecting: Boolean,
    modifier: Modifier = Modifier,
    /** 存档里那台：这轮没被发现到，标"不在线"，右边那颗按钮换成"移除" */
    offline: Boolean = false,
    onForget: (() -> Unit)? = null,
    onClick: () -> Unit,
) {
    val enabled = !offline && d.accepting && !d.busy && !connecting
    val connectToLabel = if (offline) stringResource(R.string.near_forget) else
        stringResource(R.string.connect_to, d.title)
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(18.dp)
    // 和首页设备卡同一套结构：外层只管放大/焦点，内层负责圆角裁剪，白框单独一层画在外面。
    // 焦点跟着那颗「连接」按钮走（卡片上唯一可聚焦的东西），所以整卡的放大与白框仍然照旧
    Box(
        modifier
            .fillMaxWidth()
            .scale(if (focused) 1.03f else 1f),
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(
                    if (focused) MaterialTheme.colorScheme.surfaceContainerHighest
                    else MaterialTheme.colorScheme.surfaceContainer,
                )
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OsAvatar(d.os, 52.dp)
            Spacer(Modifier.width(16.dp))
            Column(Modifier.weight(1f)) {
                Text(d.title, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    listOf(d.os, d.addr).filter { it.isNotBlank() }.joinToString(" · "),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 1,
                )
                when {
                    offline -> Text(
                        stringResource(R.string.near_offline),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                    d.busy && !connecting -> Text(stringResource(R.string.near_busy), color = Brand.warn, style = MaterialTheme.typography.bodyMedium)
                    !d.accepting -> Text(
                        stringResource(R.string.near_not_accepting),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }
            Spacer(Modifier.width(12.dp))
            Button(
                onClick = if (offline && onForget != null) onForget else onClick,
                enabled = if (offline) onForget != null else enabled,
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 18.dp, vertical = 9.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.primary,
                    contentColor = MaterialTheme.colorScheme.onPrimary,
                    disabledContainerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    disabledContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                ),
                // 电视上这颗按钮是卡片里唯一的落点：焦点走它，读屏也念它
                modifier = Modifier
                    .onFocusChanged { focused = it.isFocused }
                    .semantics { contentDescription = connectToLabel },
            ) {
                when {
                    offline -> Text(stringResource(R.string.near_forget), style = MaterialTheme.typography.bodyMedium)
                    connecting -> {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(10.dp))
                        Text(stringResource(R.string.connecting), style = MaterialTheme.typography.bodyMedium)
                    }
                    else -> Text(stringResource(R.string.connect), style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
        // 焦点白框：画在裁剪层之外，2dp 完整一圈（原先跟在 .clip 后面，只剩半个描边）
        Box(
            Modifier
                .matchParentSize()
                .border(2.dp, if (focused) Brand.c1 else Color.Transparent, shape),
        )
    }
}
