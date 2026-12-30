package app.qhand.android.ui.phone

import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.AspectRatio
import androidx.compose.material.icons.outlined.BugReport
import androidx.compose.material.icons.outlined.DeleteSweep
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Gesture
import androidx.compose.material.icons.outlined.HighQuality
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.Mouse
import androidx.compose.material.icons.outlined.Navigation
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Smartphone
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.SportsEsports
import androidx.compose.material.icons.outlined.StayCurrentLandscape
import androidx.compose.material.icons.outlined.SwapVert
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material.icons.outlined.TouchApp
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material.icons.automirrored.outlined.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.qhand.android.QhandApp
import app.qhand.android.BuildConfig
import app.qhand.android.R
import app.qhand.android.controller.AvSync
import app.qhand.android.controller.VideoDecoder
import app.qhand.android.core.Code
import app.qhand.android.core.Codec
import app.qhand.android.core.CrashLog
import app.qhand.android.core.Native
import app.qhand.android.core.Preset
import app.qhand.android.data.Settings
import app.qhand.android.data.TouchMode
import app.qhand.android.data.WheelMode
import app.qhand.android.host.HostService
import app.qhand.android.host.HostState
import app.qhand.android.ui.ChoiceDialog
import app.qhand.android.ui.ConfirmDialog
import app.qhand.android.ui.DismissLayer
import app.qhand.android.ui.DismissStack
import app.qhand.android.ui.EditTextDialog
import app.qhand.android.ui.Messages
import app.qhand.android.ui.SectionTitle
import app.qhand.android.ui.session.Gestures
import app.qhand.android.ui.snapPercent
import app.qhand.android.ui.theme.Brand
import app.qhand.android.ui.theme.Mono
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** 一级设置分类（与会话悬浮窗的分类完全对齐） */
private enum class SettingsCategory {
    VIDEO,
    AUDIO,
    MOUSE_TOUCH,
    KEYBOARD,
    ON_SCREEN_KEYS,
    TOOLBAR,
    NETWORK_DEVICE,
    ABOUT,
}

/** "设置"页：一级分类导航 + 二级详情页，所有设置保存在应用私有目录里 */
@Composable
fun SettingsTab(modifier: Modifier, snackbar: SnackbarHostState) {
    val app = QhandApp.instance
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    val s by app.settings.flow.collectAsState()
    val server by app.controller.server.collectAsState()
    val devices by app.devices.flow.collectAsState()
    val host by HostState.flow.collectAsState()
    val pairedList = app.pairing.flow.collectAsState().value?.paired.orEmpty()
    val crashes by CrashLog.summary.collectAsState()
    var category by remember { mutableStateOf<SettingsCategory?>(null) }
    var dialog by remember { mutableStateOf<String?>(null) }
    val scroll = rememberScrollState()

    // 进了分类页就占一层：返回键先回设置主列表（由 DismissStack 统一调度）
    DismissLayer(enabled = category != null, level = DismissStack.Level.PANEL) { category = null; true }
    LaunchedEffect(category) { scroll.scrollTo(0) }

    Column(
        modifier
            .verticalScroll(scroll)
            .padding(bottom = 24.dp),
    ) {
        val current = category
        if (current == null) {
            Text(
                stringResource(R.string.tab_settings),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(start = 20.dp, top = 20.dp, bottom = 8.dp),
            )
            val onText = stringResource(R.string.on)
            val offText = stringResource(R.string.off)
            CategoryRow(
                Icons.Outlined.Tune,
                stringResource(R.string.cat_video),
                "${connRateText(s)} · ${stringResource(R.string.fps_value, s.fps)} · ${stringResource(R.string.adaptive_res)} ${if (s.adaptiveRes) onText else offText}",
            ) { category = SettingsCategory.VIDEO }
            CategoryRow(
                Icons.AutoMirrored.Outlined.VolumeUp,
                stringResource(R.string.cat_audio),
                "${stringResource(R.string.play_audio)} ${if (s.audio) onText else offText} · ${stringResource(R.string.av_sync)} ${if (s.avSync) onText else offText}",
            ) { category = SettingsCategory.AUDIO }
            CategoryRow(
                Icons.Outlined.Mouse,
                stringResource(R.string.cat_mouse_touch),
                "${touchModeName(s.touchMode)} · ${stringResource(R.string.percent, s.wheelSpeed)} / ${stringResource(R.string.percent, s.touchScrollSpeed)}",
            ) { category = SettingsCategory.MOUSE_TOUCH }
            CategoryRow(
                Icons.Outlined.Keyboard,
                stringResource(R.string.cat_keyboard),
                "${stringResource(R.string.double_tap_keyboard)} ${if (s.doubleTapKeyboard) onText else offText}",
            ) { category = SettingsCategory.KEYBOARD }
            CategoryRow(
                Icons.Outlined.SportsEsports,
                stringResource(R.string.cat_on_screen_keys),
                "${stringResource(R.string.nav_keys)} ${if (s.navKeys) onText else offText}",
            ) { category = SettingsCategory.ON_SCREEN_KEYS }
            CategoryRow(
                Icons.Outlined.Tune,
                stringResource(R.string.cat_toolbar),
                stringResource(R.string.toolbar_hint),
            ) { category = SettingsCategory.TOOLBAR }
            CategoryRow(
                Icons.Outlined.Dns,
                stringResource(R.string.cat_network_device),
                "${s.server} · ${Messages.server(ctx, server)} · ${routeName(s.route)}",
            ) { category = SettingsCategory.NETWORK_DEVICE }
            // 有崩溃日志时写在这里：首页提示"意外退出过"时点"查看"转到这一页
            CategoryRow(
                Icons.Outlined.Info,
                stringResource(R.string.cat_about_data),
                if (crashes.count > 0) {
                    "${stringResource(R.string.crash_log)} · ${pluralStringResource(R.plurals.crash_log_count, crashes.count, crashes.count, Messages.ago(ctx, crashes.latest))}"
                } else {
                    "${stringResource(R.string.version_value, BuildConfig.VERSION_NAME, Native.protocolVersion())} · ${stringResource(R.string.clear_devices_desc, devices.size)}"
                },
            ) { category = SettingsCategory.ABOUT }
        } else {
            val title = stringResource(
                when (current) {
                    SettingsCategory.VIDEO -> R.string.cat_video
                    SettingsCategory.AUDIO -> R.string.cat_audio
                    SettingsCategory.MOUSE_TOUCH -> R.string.cat_mouse_touch
                    SettingsCategory.KEYBOARD -> R.string.cat_keyboard
                    SettingsCategory.ON_SCREEN_KEYS -> R.string.cat_on_screen_keys
                    SettingsCategory.TOOLBAR -> R.string.cat_toolbar
                    SettingsCategory.NETWORK_DEVICE -> R.string.cat_network_device
                    SettingsCategory.ABOUT -> R.string.cat_about_data
                },
            )
            Row(
                Modifier.padding(start = 8.dp, top = 12.dp, end = 20.dp, bottom = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { category = null }) {
                    Icon(Icons.AutoMirrored.Outlined.ArrowBack, stringResource(R.string.back))
                }
                Text(title, style = MaterialTheme.typography.titleLarge)
            }

            when (current) {
                SettingsCategory.VIDEO -> {
                    Item(Icons.Outlined.Tune, stringResource(R.string.default_quality), connRateText(s)) { dialog = "rate" }
                    // 帧率是独立的一档（预设只管码率与分辨率上限），与桌面端「连接默认」里的帧率行一致
                    Item(Icons.Outlined.Speed, stringResource(R.string.quality_fps), stringResource(R.string.fps_value, s.fps)) { dialog = "fps" }
                    Item(Icons.Outlined.HighQuality, stringResource(R.string.codec), codecSettingName(s.codec)) { dialog = "codec" }
                    Toggle(Icons.Outlined.AspectRatio, stringResource(R.string.adaptive_res), stringResource(R.string.adaptive_res_desc), s.adaptiveRes) { v ->
                        app.updateSettings { it.copy(adaptiveRes = v) }
                    }
                    // 让对方把它的窗口铺满：这是「连接默认」，每次连上都照它告诉对方（见 RemoteSession.pushFill）
                    Toggle(Icons.Outlined.OpenInFull, stringResource(R.string.fill_windows), stringResource(R.string.fill_windows_desc), s.fillWindows) { v ->
                        app.updateSettings { it.copy(fillWindows = v) }
                    }
                    Toggle(Icons.Outlined.HighQuality, stringResource(R.string.hidpi), stringResource(R.string.hidpi_desc), s.hidpi) { v ->
                        app.updateSettings { it.copy(hidpi = v) }
                    }
                    Toggle(Icons.Outlined.Speed, stringResource(R.string.show_stats), stringResource(R.string.show_stats_desc), s.showStats) { v ->
                        app.updateSettings { it.copy(showStats = v) }
                    }
                    Toggle(Icons.Outlined.VerifiedUser, stringResource(R.string.privacy_toggle), stringResource(R.string.privacy_default_desc), s.privacy) { v ->
                        app.updateSettings { it.copy(privacy = v) }
                    }
                }
                SettingsCategory.AUDIO -> {
                    Toggle(Icons.AutoMirrored.Outlined.VolumeUp, stringResource(R.string.play_audio), stringResource(R.string.play_audio_desc), s.audio) { v ->
                        app.updateSettings { it.copy(audio = v) }
                    }
                    Toggle(Icons.Outlined.Sync, stringResource(R.string.av_sync), stringResource(R.string.av_sync_desc), s.avSync) { v ->
                        app.updateSettings { it.copy(avSync = v) }
                    }
                    // 缓冲档位：只在同步开着时能改（关着的时候缓冲不起作用）
                    Item(Icons.Outlined.Timer, stringResource(R.string.av_buffer), bufferName(s.avBufferMs), enabled = s.avSync) { dialog = "avBuffer" }
                }
                SettingsCategory.MOUSE_TOUCH -> {
                    Item(Icons.Outlined.Gesture, stringResource(R.string.touch_mode), touchModeName(s.touchMode)) { dialog = "mode" }
                    Toggle(Icons.Outlined.Mouse, stringResource(R.string.local_cursor), stringResource(R.string.local_cursor_desc), s.localCursor) { v ->
                        app.updateSettings { it.copy(localCursor = v) }
                    }
                    SectionTitle(stringResource(R.string.scroll_section_mouse))
                    Item(Icons.Outlined.Speed, stringResource(R.string.wheel_speed), stringResource(R.string.percent, s.wheelSpeed)) { dialog = "wheelSpeed" }
                    Item(Icons.Outlined.Mouse, stringResource(R.string.wheel_mode), wheelModeName(s.wheelMode)) { dialog = "wheelMode" }
                    Toggle(Icons.Outlined.Gesture, stringResource(R.string.smooth_wheel), stringResource(R.string.smooth_wheel_desc), s.smoothWheel) { v ->
                        app.updateSettings { it.copy(smoothWheel = v) }
                    }
                    Toggle(Icons.Outlined.SwapVert, stringResource(R.string.reverse_wheel), stringResource(R.string.reverse_wheel_desc), s.reverseWheel) { v ->
                        app.updateSettings { it.copy(reverseWheel = v) }
                    }
                    SectionTitle(stringResource(R.string.scroll_section_touch))
                    Item(Icons.Outlined.TouchApp, stringResource(R.string.touch_scroll_speed), stringResource(R.string.percent, s.touchScrollSpeed)) { dialog = "touchScrollSpeed" }
                    Toggle(Icons.Outlined.Gesture, stringResource(R.string.touch_scroll_fling), stringResource(R.string.touch_scroll_fling_desc), s.touchScrollFling) { v ->
                        app.updateSettings { it.copy(touchScrollFling = v) }
                    }
                }
                SettingsCategory.KEYBOARD -> {
                    Toggle(Icons.Outlined.Keyboard, stringResource(R.string.double_tap_keyboard), stringResource(R.string.double_tap_keyboard_desc), s.doubleTapKeyboard) { v ->
                        app.updateSettings { it.copy(doubleTapKeyboard = v) }
                    }
                }
                SettingsCategory.ON_SCREEN_KEYS -> {
                    Toggle(Icons.Outlined.Navigation, stringResource(R.string.nav_keys), stringResource(R.string.nav_keys_desc), s.navKeys) { v ->
                        app.updateSettings { it.copy(navKeys = v) }
                    }
                    Text(
                        stringResource(R.string.on_screen_keys_game_note),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 72.dp, end = 20.dp, top = 4.dp),
                    )
                }
                SettingsCategory.TOOLBAR -> {
                    Text(
                        stringResource(R.string.toolbar_hint),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 4.dp, bottom = 4.dp),
                    )
                    // 低频按钮一个个开 / 关：关掉的不在远程菜单里出现，常用的几个位置就宽松了
                    // 旋转按钮不列在这里：关掉自动旋转以后就靠它手动转屏，必须一直在
                    val chips = listOf(
                        Triple("game", Icons.Outlined.SportsEsports, R.string.cat_on_screen_keys),
                        Triple("help", Icons.Outlined.Info, R.string.menu_help),
                        Triple("audio", Icons.AutoMirrored.Outlined.VolumeUp, R.string.cat_audio),
                        Triple("keyboard", Icons.Outlined.Keyboard, R.string.cat_keyboard),
                    )
                    chips.forEach { (id, icon, label) ->
                        val shown = id !in s.hiddenChips
                        Toggle(icon, stringResource(label), null, shown) { v ->
                            app.updateSettings {
                                it.copy(hiddenChips = if (v) it.hiddenChips - id else it.hiddenChips + id)
                            }
                        }
                    }
                }
                SettingsCategory.NETWORK_DEVICE -> {
                    SectionTitle(stringResource(R.string.settings_server))
                    Item(Icons.Outlined.Dns, stringResource(R.string.server_address), s.server) { dialog = "server" }
                    val learned = s.learnedFp
                    Item(
                        Icons.Outlined.VerifiedUser,
                        stringResource(R.string.server_fingerprint),
                        when {
                            s.fingerprint.isNotBlank() -> s.fingerprint
                            learned != null -> stringResource(R.string.fingerprint_learned, learned.take(16))
                            else -> stringResource(R.string.fingerprint_none)
                        },
                    ) { dialog = "fingerprint" }
                    Text(
                        Messages.server(ctx, server),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 72.dp, end = 20.dp, bottom = 4.dp),
                    )
                    // 选路偏好：这次改的是下次连接（含重连）怎么选路，当前会话不受影响
                    Item(Icons.Outlined.Navigation, stringResource(R.string.route_pref), routeName(s.route)) { dialog = "route" }
                    Text(
                        stringResource(R.string.route_pref_desc),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 72.dp, end = 20.dp, bottom = 4.dp),
                    )

                    SectionTitle(stringResource(R.string.settings_this_device))
                    Item(Icons.Outlined.Smartphone, stringResource(R.string.device_name), app.settings.deviceName()) { dialog = "name" }
                    val saved = host.code ?: app.hostCodes.load()?.code?.toString()
                    Item(
                        Icons.Outlined.Refresh,
                        stringResource(R.string.share_new_code),
                        if (saved != null) stringResource(R.string.settings_current_code, Code.format(saved)) else stringResource(R.string.settings_no_code),
                        enabled = saved != null,
                    ) { dialog = "newCode" }
                    // 配对过的控制端：点开逐个看、逐个忘掉（忘掉的那一台下次要重新输配对码），也可以一次全忘掉
                    var pairedOpen by remember { mutableStateOf(false) }
                    Item(
                        Icons.Outlined.VerifiedUser,
                        stringResource(R.string.settings_paired),
                        if (pairedList.isNotEmpty()) {
                            pluralStringResource(R.plurals.settings_paired_count, pairedList.size, pairedList.size)
                        } else {
                            stringResource(R.string.settings_paired_none)
                        },
                        enabled = pairedList.isNotEmpty(),
                    ) { pairedOpen = !pairedOpen }
                    if (pairedOpen) {
                        pairedList.forEach { p ->
                            PairedRow(p.name, p.since) { app.forgetPairedKey(p.key) }
                        }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 72.dp, end = 12.dp),
                            horizontalArrangement = Arrangement.End,
                        ) {
                            TextButton(onClick = { dialog = "forgetPaired" }) {
                                Text(stringResource(R.string.settings_paired_forget_all))
                            }
                        }
                    }
                }
                SettingsCategory.ABOUT -> {
                    SectionTitle(stringResource(R.string.settings_data))
                    Item(
                        Icons.Outlined.DeleteSweep,
                        stringResource(R.string.clear_devices),
                        stringResource(R.string.clear_devices_desc, devices.size),
                        enabled = devices.isNotEmpty(),
                    ) { dialog = "clear" }
                    Text(
                        stringResource(R.string.data_note),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 72.dp, end = 20.dp, top = 4.dp),
                    )

                    SectionTitle(stringResource(R.string.settings_about))
                    Item(Icons.Outlined.Info, stringResource(R.string.version), stringResource(R.string.version_value, BuildConfig.VERSION_NAME, Native.protocolVersion()))
                    Item(
                        Icons.Outlined.BugReport,
                        stringResource(R.string.crash_log),
                        if (crashes.count == 0) {
                            stringResource(R.string.crash_log_none)
                        } else {
                            pluralStringResource(R.plurals.crash_log_count, crashes.count, crashes.count, Messages.ago(ctx, crashes.latest))
                        },
                        enabled = crashes.count > 0,
                    ) { dialog = "crashLog" }
                }
            }
        }
        Spacer(Modifier.height(8.dp))
    }

    when (dialog) {
        "server" -> EditTextDialog(
            title = stringResource(R.string.server_address),
            initial = s.server,
            placeholder = "relay.example.com:4433",
            supporting = stringResource(R.string.server_address_hint),
            keyboardType = KeyboardType.Uri,
            validate = { v -> if (validServer(v)) null else ctx.getString(R.string.server_address_invalid) },
            onDismiss = { dialog = null },
            onSave = { v ->
                dialog = null
                app.updateSettings { it.copy(server = v.trim()) }
            },
        )
        "fingerprint" -> EditTextDialog(
            title = stringResource(R.string.server_fingerprint),
            initial = s.fingerprint,
            placeholder = "3A:5F:…",
            supporting = stringResource(R.string.fingerprint_hint),
            singleLine = false,
            validate = { v -> Native.checkFingerprint(v)?.let { ctx.getString(R.string.fingerprint_invalid) } },
            onDismiss = { dialog = null },
            onSave = { v ->
                dialog = null
                // 第一次连接时记下的指纹也不要了：填了指纹就用填的，清空了就下次连接时重新记
                app.updateSettings { it.copy(fingerprint = v.trim(), trustedServer = "", trustedFp = "") }
            },
        )
        "name" -> EditTextDialog(
            title = stringResource(R.string.device_name),
            initial = s.deviceName,
            placeholder = app.settings.deviceName(),
            supporting = stringResource(R.string.device_name_hint),
            onDismiss = { dialog = null },
            onSave = { v ->
                dialog = null
                app.updateSettings { it.copy(deviceName = v.trim()) }
            },
        )
        "newCode" -> ConfirmDialog(
            title = stringResource(R.string.share_new_code_title),
            text = stringResource(R.string.share_new_code_text),
            confirm = stringResource(R.string.share_new_code),
            onDismiss = { dialog = null },
            onConfirm = {
                dialog = null
                if (host.running) {
                    HostService.newCode()
                } else {
                    // 没在共享：忘掉保存的控制码，下次共享时服务器分配新的（旧的绑定 180 天不用会被清理）；
                    // 配对也全部重来（和共享时更换控制码一样）：新的配对码，配对过的都忘掉
                    app.hostCodes.save(null)
                    app.pairing.save(null)
                    HostState.update { it.copy(code = null) }
                    scope.launch { snackbar.showSnackbar(ctx.getString(R.string.settings_code_reset)) }
                }
            },
        )
        "forgetPaired" -> ConfirmDialog(
            title = stringResource(R.string.share_forget_paired_title),
            text = stringResource(R.string.share_forget_paired_text),
            confirm = stringResource(R.string.forget),
            destructive = true,
            onDismiss = { dialog = null },
            onConfirm = {
                dialog = null
                app.forgetPaired()
            },
        )
        // 码率滑块（和会话里画质面板那条同一套，见 core/Model.kt 的 Preset.RATE_*）：
        // 吸上档位就记 preset（码率交回给这一档，记 0），停在自由值就只记 bitrateKbps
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
                // 只决定下次连接的帧率：会话里的质量面板改的那一档只对这次有效（同桌面端）
                app.updateSettings { it.copy(fps = f) }
            },
        )
        "codec" -> {
            // 本机解码器能解的格式：静态集合，进对话框时读一次，别在每次重组里探测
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
        "route" -> ChoiceDialog(
            title = stringResource(R.string.route_pref),
            options = Settings.ROUTES,
            selected = s.route,
            label = { id -> Text(routeName(id)) },
            onDismiss = { dialog = null },
            onSelect = { id ->
                dialog = null
                // 选路偏好只在下面这次连接（含重连）用，不打断当前会话
                app.updateSettings { it.copy(route = id) }
            },
        )
        "avBuffer" -> ChoiceDialog(
            title = stringResource(R.string.av_buffer),
            options = AvSync.BUFFER_LEVELS_MS.toList(),
            selected = AvSync.clampBufferMs(s.avBufferMs),
            label = { ms -> Text(bufferName(ms)) },
            onDismiss = { dialog = null },
            onSelect = { ms ->
                dialog = null
                app.updateSettings { it.copy(avBufferMs = ms) }
            },
        )
        "mode" -> ChoiceDialog(
            title = stringResource(R.string.touch_mode),
            options = TouchMode.entries,
            selected = s.touchMode,
            label = { m ->
                Column {
                    Text(touchModeName(m))
                    Text(touchModeDesc(m), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            onDismiss = { dialog = null },
            onSelect = { m ->
                dialog = null
                app.updateSettings { it.copy(touchMode = m) }
            },
        )
        "wheelSpeed" -> PercentSliderDialog(
            title = stringResource(R.string.wheel_speed),
            initial = s.wheelSpeed,
            min = Settings.WHEEL_SPEED_MIN,
            max = Settings.WHEEL_SPEED_MAX,
            step = Settings.WHEEL_SPEED_STEP,
            onDismiss = { dialog = null },
            onSave = { p ->
                dialog = null
                app.updateSettings { it.copy(wheelSpeed = p) }
            },
        )
        "wheelMode" -> ChoiceDialog(
            title = stringResource(R.string.wheel_mode),
            options = WheelMode.entries,
            selected = s.wheelMode,
            label = { m ->
                Column {
                    Text(wheelModeName(m))
                    Text(wheelModeDesc(m), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            onDismiss = { dialog = null },
            onSelect = { m ->
                dialog = null
                app.updateSettings { it.copy(wheelMode = m) }
            },
        )
        "touchScrollSpeed" -> PercentSliderDialog(
            title = stringResource(R.string.touch_scroll_speed),
            initial = s.touchScrollSpeed,
            min = Settings.TOUCH_SCROLL_MIN,
            max = Gestures.maxScrollPercent(LocalDensity.current.density, Settings.TOUCH_SCROLL_STEP),
            step = Settings.TOUCH_SCROLL_STEP,
            onDismiss = { dialog = null },
            onSave = { p ->
                dialog = null
                app.updateSettings { it.copy(touchScrollSpeed = p) }
            },
        )
        "crashLog" -> CrashLogDialog(
            onDismiss = { dialog = null },
            onCopy = { text ->
                dialog = null
                app.clipboard.write(text, "Qhand crash log")
                scope.launch { snackbar.showSnackbar(ctx.getString(R.string.copied)) }
            },
            onShare = { text ->
                dialog = null
                val send = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_SUBJECT, "Qhand crash log")
                    .putExtra(Intent.EXTRA_TEXT, text)
                runCatching { ctx.startActivity(Intent.createChooser(send, null)) }
            },
            onClear = {
                dialog = null
                scope.launch {
                    withContext(Dispatchers.IO) { CrashLog.clear() }
                    snackbar.showSnackbar(ctx.getString(R.string.crash_log_cleared))
                }
            },
        )
        "clear" -> ConfirmDialog(
            title = stringResource(R.string.clear_devices),
            text = stringResource(R.string.clear_devices_confirm),
            confirm = stringResource(R.string.clear),
            destructive = true,
            onDismiss = { dialog = null },
            onConfirm = {
                dialog = null
                app.devices.clear()
            },
        )
    }
}

/**
 * 崩溃日志：说明记了什么、内容预览（复制之前看得到里面有什么），复制 / 分享 / 清除。
 * 复制、分享的是全部（[CrashLog.export]，不超过 GitHub 一条评论的长度）
 */
@Composable
private fun CrashLogDialog(onDismiss: () -> Unit, onCopy: (String) -> Unit, onShare: (String) -> Unit, onClear: () -> Unit) {
    val text by produceState<String?>(null) { value = withContext(Dispatchers.IO) { CrashLog.export() } }
    val ready = !text.isNullOrEmpty()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.crash_log)) },
        text = {
            Column {
                Text(stringResource(R.string.crash_log_text), style = MaterialTheme.typography.bodyMedium)
                Spacer(Modifier.height(12.dp))
                Surface(shape = RoundedCornerShape(8.dp), color = MaterialTheme.colorScheme.surfaceContainerHighest) {
                    Text(
                        text?.take(CRASH_PREVIEW_CHARS) ?: "…",
                        fontFamily = Mono,
                        fontSize = 11.sp,
                        lineHeight = 14.sp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 220.dp)
                            .verticalScroll(rememberScrollState())
                            .padding(8.dp),
                    )
                }
            }
        },
        confirmButton = {
            Row {
                TextButton(onClick = { text?.let(onShare) }, enabled = ready) { Text(stringResource(R.string.share)) }
                TextButton(onClick = { text?.let(onCopy) }, enabled = ready) { Text(stringResource(R.string.copy)) }
            }
        },
        dismissButton = {
            TextButton(onClick = onClear) { Text(stringResource(R.string.clear), color = MaterialTheme.colorScheme.error) }
        },
    )
}

/** 预览只显示开头这么多（长文本放进 Text 里会卡），复制、分享的是全部 */
private const val CRASH_PREVIEW_CHARS = 8_000

/** `host:port`，端口 1–65535（IPv6 写成 `[::1]:4433`） */
fun validServer(v: String): Boolean {
    val s = v.trim()
    val i = s.lastIndexOf(':')
    if (i <= 0 || i == s.length - 1) return false
    val host = s.substring(0, i)
    val port = s.substring(i + 1).toIntOrNull() ?: return false
    if (port !in 1..65535) return false
    if (host.any { it.isWhitespace() }) return false
    return host.startsWith("[") == host.endsWith("]") && (host.startsWith("[") || !host.contains(':'))
}

@Composable
private fun CategoryRow(icon: ImageVector, title: String, summary: String, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(title, style = MaterialTheme.typography.titleSmall) },
        supportingContent = { Text(summary, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        leadingContent = { Icon(icon, null, tint = MaterialTheme.colorScheme.primary) },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 4.dp, vertical = 2.dp),
    )
}

@Composable
private fun Item(
    icon: ImageVector,
    title: String,
    value: String,
    enabled: Boolean = true,
    warn: Boolean = false,
    onClick: (() -> Unit)? = null,
) {
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = { Text(value, color = if (warn) Brand.warn else Color.Unspecified, maxLines = 3) },
        leadingContent = { Icon(icon, null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier
            .fillMaxWidth()
            .then(if (onClick != null && enabled) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 4.dp),
    )
}

/** 配对过的一台控制端：名字 + 什么时候配的 + 「移除」（移除后它下次要重新输配对码才能连） */
@Composable
private fun PairedRow(name: String, since: Long, onForget: () -> Unit) {
    val ctx = LocalContext.current
    val when_ = Messages.ago(ctx, since)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 72.dp, end = 12.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                name.ifBlank { stringResource(R.string.unknown_device) },
                style = MaterialTheme.typography.bodyMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (when_.isNotEmpty()) {
                Text(when_, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        TextButton(onClick = onForget) { Text(stringResource(R.string.settings_paired_remove)) }
    }
}

@Composable
private fun Toggle(icon: ImageVector, title: String, desc: String?, value: Boolean, onChange: (Boolean) -> Unit) {
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = if (desc != null) ({ Text(desc) }) else null,
        leadingContent = { Icon(icon, null) },
        trailingContent = { Switch(checked = value, onCheckedChange = onChange) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onChange(!value) }
            .padding(horizontal = 4.dp),
    )
}

/** 缓冲档位的名字：0 是「关闭」，其余带毫秒 */
@Composable
fun bufferName(ms: Int): String =
    if (ms <= 0) stringResource(R.string.av_buffer_off) else stringResource(R.string.av_buffer_value, ms)

@Composable
fun presetName(p: Preset): String = stringResource(
    when (p) {
        Preset.SAVER -> R.string.preset_saver
        Preset.BALANCED -> R.string.preset_balanced
        Preset.SMOOTH -> R.string.preset_smooth
        Preset.HD -> R.string.preset_hd
        Preset.NATIVE -> R.string.preset_native
    },
)

@Composable
fun presetDesc(p: Preset): String = stringResource(
    when (p) {
        Preset.SAVER -> R.string.preset_saver_desc
        Preset.BALANCED -> R.string.preset_balanced_desc
        Preset.SMOOTH -> R.string.preset_smooth_desc
        Preset.HD -> R.string.preset_hd_desc
        Preset.NATIVE -> R.string.preset_native_desc
    },
)


/** 码率怎么显示：一位小数 Mbps，无限制就写「无限制」（和桌面端的 rateLabel 同一套写法） */
@Composable
fun rateLabel(kbps: Int): String {
    if (kbps >= Preset.RATE_MAX_KBPS) return stringResource(R.string.quality_unlimited)
    val mbps = kbps / 1000.0
    return if (mbps >= 10) "${(mbps + 0.5).toInt()} Mbps" else "%.1f Mbps".format(mbps)
}

/** 「连接默认」里画质那行的当前值：滑块停在自由值就用它，否则用选中档位自带的码率 */
@Composable
fun connRateText(s: Settings): String =
    rateLabel(if (s.bitrateKbps > 0) s.bitrateKbps else Preset.of(s.preset).rateKbps)

/**
 * 码率滑块对话框：0.5–30 Mbps 自由拖，最右端再往上就是「无限制」；
 * 五档预设变成滑轨上的五个吸附点，拖到档位附近就吸过去（和桌面端、iOS 同一套吸附规则）
 */
@Composable
internal fun RateDialog(
    title: String,
    kbps: Int,
    onDismiss: () -> Unit,
    onPick: (Int) -> Unit,
) {
    var drag by remember(kbps) { mutableStateOf(Preset.kbpsToSlider(kbps).toFloat()) }
    val snapped = Preset.ofKbps(Preset.sliderToKbps(drag.toInt()))
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(rateLabel(Preset.sliderToKbps(drag.toInt())))
                    Spacer(Modifier.weight(1f))
                    Text(
                        snapped?.let { presetName(it) } ?: stringResource(R.string.quality_custom),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Slider(
                    value = drag,
                    onValueChange = { drag = it },
                    valueRange = Preset.RATE_MIN_KBPS.toFloat()..Preset.RATE_MAX_KBPS.toFloat(),
                )
                // 五个吸附点的名字按码率在量程上的位置摆开，最右那个位置就是「无限制」（右对齐免得被切掉）
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val span = (Preset.RATE_MAX_KBPS - Preset.RATE_MIN_KBPS).toFloat()
                    Preset.entries.forEach { p ->
                        val frac = (p.kbps - Preset.RATE_MIN_KBPS) / span
                        Text(
                            text = if (p == Preset.NATIVE) stringResource(R.string.quality_unlimited) else presetName(p),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = (if (p == Preset.NATIVE) Modifier.align(Alignment.TopEnd) else Modifier.offset(x = maxWidth * frac))
                                .clickable { drag = Preset.kbpsToSlider(p.rateKbps).toFloat() }
                                .padding(2.dp),
                        )
                    }
                }
                Text(
                    stringResource(R.string.quality_rate_hint),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 6.dp),
                )
            }
        },
        confirmButton = { TextButton(onClick = { onPick(Preset.sliderToKbps(drag.toInt())) }) { Text(stringResource(R.string.save)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

/** 设置里的编码格式当前值：空字符串是「自动」，其余是格式名 */
@Composable
fun codecSettingName(wire: String): String =
    Codec.fromWire(wire)?.label ?: stringResource(R.string.codec_auto)

/** 选路偏好的名字（值见 [Settings.ROUTES]） */
@Composable
fun routeName(id: String): String = stringResource(
    when (id) {
        Settings.ROUTE_PREFER_DIRECT -> R.string.route_prefer_direct
        Settings.ROUTE_RELAY_ONLY -> R.string.route_relay_only
        else -> R.string.route_auto
    },
)


@Composable
fun touchModeName(m: TouchMode): String = stringResource(
    when (m) {
        TouchMode.AUTO -> R.string.mode_auto
        TouchMode.TRACKPAD -> R.string.mode_trackpad
        TouchMode.TOUCH -> R.string.mode_touch
    },
)

@Composable
fun touchModeDesc(m: TouchMode): String = stringResource(
    when (m) {
        TouchMode.AUTO -> R.string.mode_auto_desc
        TouchMode.TRACKPAD -> R.string.mode_trackpad_desc
        TouchMode.TOUCH -> R.string.mode_touch_desc
    },
)

@Composable
fun wheelModeName(m: WheelMode): String = stringResource(
    when (m) {
        WheelMode.ADAPTIVE -> R.string.wheel_mode_adaptive
        WheelMode.LINEAR -> R.string.wheel_mode_linear
    },
)

@Composable
fun wheelModeDesc(m: WheelMode): String = stringResource(
    when (m) {
        WheelMode.ADAPTIVE -> R.string.wheel_mode_adaptive_desc
        WheelMode.LINEAR -> R.string.wheel_mode_linear_desc
    },
)

/** 百分比设置（[min]..[max]，按 [step] 取整）：拖动滑块，保存时才写进设置 */
@Composable
private fun PercentSliderDialog(
    title: String,
    initial: Int,
    min: Int,
    max: Int,
    step: Int,
    onDismiss: () -> Unit,
    onSave: (Int) -> Unit,
) {
    var value by remember(initial, min, max) { mutableIntStateOf(initial.coerceIn(min, max)) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.percent, min), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(stringResource(R.string.percent, value), style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
                    Text(stringResource(R.string.percent, max), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Spacer(Modifier.height(4.dp))
                Slider(
                    value = value.toFloat(),
                    onValueChange = { value = snapPercent(it, min, max, step) },
                    valueRange = min.toFloat()..max.toFloat(),
                )
            }
        },
        confirmButton = { TextButton(onClick = { onSave(value) }) { Text(stringResource(R.string.save)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}
