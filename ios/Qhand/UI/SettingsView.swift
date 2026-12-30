import SwiftUI

/// 设置：服务器、本机、远程控制的默认值、数据、关于
struct SettingsView: View {
    @Bindable var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var fingerprint = ""
    @State private var name = ""
    @State private var confirmNewCode = false
    @State private var confirmForget = false
    @State private var confirmClear = false
    @State private var showTips = false
    @State private var confirmUnlockClear = false
    /// 本机记着几条解锁密码：0 条时「清除已存的解锁密码」置灰
    @State private var savedUnlocks = UnlockSecrets.count()
    @State private var hostCode = SavedHostCode.load()
    @State private var pairedList: [PairedEntry] = PairingFile.paired()
    /// 配对过的控制端列表展开了没有
    @State private var pairedOpen = false

    private var serverError: String? {
        let s = server.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        guard let i = s.lastIndex(of: ":"), let port = Int(s[s.index(after: i)...]), port > 0, port < 65536, i != s.startIndex else {
            return L.t("server_address_invalid")
        }
        return nil
    }

    private var fpError: String? {
        let f = fingerprint.trimmingCharacters(in: .whitespaces)
        return f.isEmpty ? nil : (Native.checkFingerprint(f) == nil ? nil : L.t("fingerprint_invalid"))
    }

    private var dirty: Bool {
        server.trimmingCharacters(in: .whitespaces) != app.settings.server || fingerprint.trimmingCharacters(in: .whitespaces) != app.settings.fingerprint
            || name.trimmingCharacters(in: .whitespaces) != app.settings.deviceName
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(L.t("server_address"), text: $server, prompt: Text("relay.example.com:4433"))
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        if let e = serverError { Text(e).font(.caption).foregroundStyle(Theme.bad) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(L.t("server_fingerprint"), text: $fingerprint, prompt: Text(L.t("server_fingerprint")), axis: .vertical)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.callout.monospaced())
                        if let e = fpError {
                            Text(e).font(.caption).foregroundStyle(Theme.bad)
                        } else if fingerprint.isEmpty {
                            Text(app.settings.trustFp.map { L.t("fingerprint_learned", String($0.prefix(12))) } ?? L.t("fingerprint_none"))
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                    }
                } header: {
                    Text(L.t("settings_server"))
                } footer: {
                    Text(L.t("fingerprint_hint"))
                }

                Section(L.t("settings_this_device")) {
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(L.t("device_name"), text: $name, prompt: Text(AppModel.deviceName(AppSettings())))
                        Text(L.t("device_name_hint")).font(.caption).foregroundStyle(Theme.sub)
                    }
                    Button { confirmNewCode = true } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("share_new_code")).foregroundStyle(Theme.text)
                            Text(currentCode).font(.caption).foregroundStyle(Theme.sub)
                        }
                    }
                    // 配对过的控制端：点开逐个看、逐个移除（移除的那台下次要重新输配对码），也可以一次全忘掉
                    if pairedList.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("settings_paired")).foregroundStyle(Theme.text)
                            Text(L.t("settings_paired_none")).font(.caption).foregroundStyle(Theme.sub)
                        }
                    } else {
                        DisclosureGroup(isExpanded: $pairedOpen) {
                            ForEach(pairedList) { p in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name.isEmpty ? L.t("unknown_device") : p.name)
                                        Text(p.date, style: .relative).font(.caption).foregroundStyle(Theme.sub)
                                    }
                                    Spacer(minLength: 6)
                                    Button(L.t("settings_paired_remove")) { forget(p) }
                                        .buttonStyle(.borderless)
                                        .foregroundStyle(Theme.bad)
                                }
                            }
                            Button(role: .destructive) { confirmForget = true } label: {
                                Text(L.t("settings_paired_forget_all"))
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("settings_paired")).foregroundStyle(Theme.text)
                                Text(L.t("settings_paired_count", pairedList.count)).font(.caption).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                }

                if dirty {
                    Section {
                        Button(L.t("save")) { save() }
                            .disabled(serverError != nil || fpError != nil)
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    } footer: {
                        Text(L.t("server_restart_note"))
                    }
                }

                // 首页图库的列数：和照片 App 一样，竖屏最多 2、横屏最多 4（首页双指捏合同样能改）
                Section {
                    Stepper(value: Binding(get: { app.settings.homeColsPortrait },
                                           set: { app.settings.homeColsPortrait = min(max($0, 1), 2) }), in: 1...2) {
                        HStack {
                            Text(L.t("home_cols_portrait"))
                            Spacer(minLength: 6)
                            Text("\(app.settings.homeColsPortrait)")
                                .monospacedDigit()
                                .foregroundStyle(Theme.sub)
                        }
                    }
                    // HIG — Accessibility：Stepper 的加减按钮要读得出「在调什么、当前几」，
                    // 只靠行内那段 HStack，VoiceOver 有时只念「加号」不念标题
                    .accessibilityLabel(L.t("home_cols_portrait"))
                    .accessibilityValue("\(app.settings.homeColsPortrait)")
                    Stepper(value: Binding(get: { app.settings.homeColsLandscape },
                                           set: { app.settings.homeColsLandscape = min(max($0, 1), 4) }), in: 1...4) {
                        HStack {
                            Text(L.t("home_cols_landscape"))
                            Spacer(minLength: 6)
                            Text("\(app.settings.homeColsLandscape)")
                                .monospacedDigit()
                                .foregroundStyle(Theme.sub)
                        }
                    }
                    .accessibilityLabel(L.t("home_cols_landscape"))
                    .accessibilityValue("\(app.settings.homeColsLandscape)")
                } header: {
                    Text(L.t("home_cols"))
                } footer: {
                    Text(L.t("home_cols_hint"))
                }

                Section(L.t("settings_remote")) {
                    // 画质：一条码率滑块（0.5–30 Mbps 自由拖，最右端是无限制，五档预设是吸附点），
                    // 吸上哪档就记哪档（码率交回给档位，记 0），停在自由值就只记码率
                    // —— 和会话里那条滑块、桌面端「连接默认」同一套规则（见 Preset.rate*）
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(L.t("default_quality"))
                            Spacer(minLength: 6)
                            Text(Preset.rateLabel(settingsKbps))
                                .foregroundStyle(.secondary)
                            Text(settingsSnapped.map { L.t("preset_\($0.rawValue)") } ?? L.t("quality_custom_short"))
                                .foregroundStyle(.tertiary)
                                .font(.footnote)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(Preset.kbpsToSlider(settingsKbps)) },
                                set: { v in
                                    let kbps = Preset.sliderToKbps(Int(v))
                                    if let p = Preset.ofKbps(kbps) {
                                        app.settings.preset = p.rawValue
                                        app.settings.bitrateKbps = 0
                                    } else {
                                        app.settings.bitrateKbps = kbps
                                    }
                                }
                            ),
                            in: Double(Preset.rateMinKbps)...Double(Preset.rateMaxKbps),
                            step: 100
                        )
                        // 五个吸附点按码率在量程上的位置摆开，最右那个就是「无限制」（右对齐免得被切掉）
                        GeometryReader { geo in
                            ForEach(Preset.allCases) { p in
                                let frac = CGFloat(p.kbps - Preset.rateMinKbps) / CGFloat(Preset.rateMaxKbps - Preset.rateMinKbps)
                                Text(p == .native ? L.t("quality_unlimited") : L.t("preset_\(p.rawValue)"))
                                    .font(.caption2)
                                    .foregroundStyle(settingsSnapped == p ? .primary : .secondary)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .position(x: p == .native ? geo.size.width - 18 : geo.size.width * frac, y: 7)
                                    .onTapGesture {
                                        app.settings.preset = p.rawValue
                                        app.settings.bitrateKbps = 0
                                    }
                            }
                        }
                        .frame(height: 16)
                        Text(L.t("quality_rate_hint"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    // 帧率是独立的一档（画质档只管分辨率与码率）：它只决定下次连接的帧率，
                    // 会话里「声音与画质」面板改的那一档只对这次有效
                    Picker(selection: $app.settings.fps) {
                        ForEach(AppSettings.fpsLevels, id: \.self) { f in
                            Text(L.t("fps_value", f)).tag(f)
                        }
                    } label: {
                        labeled("quality_fps", "fps_default_desc")
                    }
                    Picker(L.t("codec"), selection: $app.settings.codec) {
                        Text(L.t("codec_auto")).tag("")
                        ForEach(VideoDecoder.decodable) { c in Text(c.label).tag(c.wire) }
                    }
                    // HIG — Accessibility：补显式 label，读屏念「解码器，自动」而不是只念当前值
                    .accessibilityLabel(L.t("codec"))
                    // 选路偏好：改的是下次连接和重连怎么选路，不打断当前会话
                    Picker(selection: $app.settings.route) {
                        ForEach(AppSettings.routes, id: \.self) { id in
                            Text(routeName(id)).tag(id)
                        }
                    } label: {
                        labeled("route_pref", "route_pref_desc")
                    }
                    Picker(L.t("touch_mode"), selection: $app.settings.touchMode) {
                        Text(L.t("mode_auto")).tag("auto")
                        Text(L.t("mode_trackpad")).tag("trackpad")
                        Text(L.t("mode_touch")).tag("touch")
                    }
                    .accessibilityLabel(L.t("touch_mode"))
                    Toggle(isOn: $app.settings.audio) { labeled("play_audio", "play_audio_desc") }
                    Toggle(isOn: $app.settings.avSync) { labeled("av_sync", "av_sync_desc") }
                    Picker(selection: $app.settings.avBufferMs) {
                        ForEach(AvBuffer.levelsMs, id: \.self) { ms in
                            Text(ms == 0 ? L.t("av_buffer_off") : L.t("av_buffer_ms", ms)).tag(ms)
                        }
                    } label: {
                        labeled("av_buffer", "av_buffer_desc")
                    }
                    .disabled(!app.settings.avSync)
                    Toggle(isOn: $app.settings.localCursor) { labeled("local_cursor", "local_cursor_desc") }
                    // 和 Android 设置页同一项（键名沿用 doubleTapKeyboard）：iOS 端改成**长按**悬浮圆钮直接开关键盘，单击仍是开菜单
                    Toggle(isOn: $app.settings.doubleTapKeyboard) { labeled("double_tap_keyboard", "double_tap_keyboard_desc") }
                }

                // 会话里要随手动的几项：原来都是远程画面控制栏上的按钮（锁定鼠标 / 防窥模式 / 游戏按键），
                // 低频又占地方，搬进设置页。连着会话时改这里**立刻作用到当前这次连接**，
                // 不连着就只是记下默认值（下一次连接按它摆好）
                Section {
                    // 连着会话时按会话里的真实状态显示：对方不支持或者被它自己的配置拦下时，
                    // 开关不会停在"已打开"骗人（点了没生效就自己跳回去）
                    Toggle(isOn: Binding(get: { app.session?.mouseLock ?? app.settings.mouseLock },
                                         set: { setMouseLock($0) })) {
                        labeled("menu_mouse_lock", "mouse_lock_desc")
                    }
                    Toggle(isOn: Binding(get: { app.session?.privacyState?.active ?? app.settings.privacyOn },
                                         set: { setPrivacy($0) })) {
                        labeled("privacy_toggle", "privacy_on_desc")
                    }
                    .disabled(app.session?.privacyState.map { !$0.usable } ?? false)
                    // 让对方把它的窗口铺满那块虚拟屏（「连接默认」）：每次连上照这里的意思告诉对方一次，
                    // 改了这里正连着的这台也立刻跟着变。只有对方的窗口能搬（对方是 iOS / Android 时忽略）
                    Toggle(isOn: Binding(get: { app.session?.fillWindows ?? app.settings.fillRemote },
                                         set: { setFillRemote($0) })) {
                        labeled("fill_remote_toggle", "fill_remote_desc")
                    }
                    // 对方是 macOS 14.2 以上才有这一项（它自己会说）：没有就不显示这一行
                    if let muteLocal = app.session?.muteLocal {
                        Toggle(isOn: Binding(get: { muteLocal }, set: { app.session?.setMuteLocal($0) })) {
                            labeled("mute_local_toggle", "mute_local_desc")
                        }
                    }
                    Button(L.t("show_tips")) { showTips = true }
                } header: {
                    Text(L.t("settings_screen"))
                } footer: {
                    Text(L.t("settings_screen_note"))
                }

                // 游戏按键：开关（只影响还没单独设置过的设备）+ 进会话里那一页挑布局。
                // 布局页要在远程画面上弹，所以交给当前会话去开；没连着会话就没有这一行
                Section {
                    Toggle(isOn: Binding(get: { app.games.defaultOn }, set: { app.games.setDefaultOn($0) })) {
                        labeled("game_show", "game_keys_desc")
                    }
                    if app.session != nil {
                        Button(L.t("game_open")) {
                            // 设置页是 sheet：先收起来再让会话把按键页盖上去，两个一起弹会丢一个
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { app.openGameKeys?() }
                        }
                    }
                } header: {
                    Text(L.t("menu_game"))
                } footer: {
                    Text(L.t("game_tip"))
                }

                // 控制栏：远程画面里那几个低频按钮的开关。原来控制栏上另有一颗齿轮按钮进这一页，
                // 和首页的设置入口重复，现在统一收在这里
                Section {
                    ForEach(ToolbarChips.all) { c in
                        Toggle(isOn: Binding(get: { app.settings.chipShown(c.id) },
                                             set: { app.settings.setChip(c.id, shown: $0) })) {
                            Text(L.t(c.key))
                        }
                    }
                } header: {
                    Text(L.t("menu_toolbar"))
                } footer: {
                    Text(L.t("toolbar_hint"))
                }

                Section {
                    Button { if savedUnlocks > 0 { confirmUnlockClear = true } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("unlock_clear")).foregroundStyle(Theme.text)
                            Text(savedUnlocks > 0 ? L.t("unlock_saved_count", savedUnlocks) : L.t("unlock_saved_none"))
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                    }
                    .disabled(savedUnlocks == 0)
                    Button(role: .destructive) { confirmClear = true } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("clear_devices"))
                            Text(L.t("clear_devices_desc", app.devices.list.count)).font(.caption).foregroundStyle(Theme.sub)
                        }
                    }
                    .disabled(app.devices.list.isEmpty)
                } header: {
                    Text(L.t("settings_data"))
                } footer: {
                    Text(L.t("data_note"))
                }

                Section(L.t("settings_about")) {
                    LabeledContent(L.t("version"), value: L.t("version_value", AppModel.version, Native.protocolVersion))
                }
            }
            // 背景交给系统的 grouped 表（C6）：`Form` 自带的表背景、分组间距、行分隔与对比度校正
            // 都比自绘底色可靠，深浅外观 / 增强对比度下都由系统负责。这里只定强调色。
            .tint(Theme.accentText)
            .navigationTitle(L.t("tab_settings"))
            .toolbar {
                // HIG — Modals：模态必须有一条明确的退出路径。
                // 设置项是即时写入的（点「取消」也回不去），所以不摆一个骗人的「取消」，
                // 文案是「关闭」，读屏念的是「关闭，按钮」而不是「完成」。
                // 位置：`.cancellationAction`——模态的左上角退出位，系统会把它放在「设置」标题左侧；
                // 这条模态是设置页，退出动作放在左侧是系统惯例（右侧留给正向动作）。
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("close")) { dismiss() }
                }
            }
        }
        .onAppear(perform: load)
        .confirmationDialog(L.t("share_new_code_title"), isPresented: $confirmNewCode, titleVisibility: .visible) {
            Button(L.t("share_new_code"), role: .destructive) {
                app.newHostCode()
                hostCode = SavedHostCode.load()
                pairedList = PairingFile.paired()
            }
        } message: { Text(L.t("share_new_code_text")) }
        .confirmationDialog(L.t("share_forget_paired_title"), isPresented: $confirmForget, titleVisibility: .visible) {
            Button(L.t("forget"), role: .destructive) {
                app.forgetPaired()
                pairedList = []
            }
        } message: { Text(L.t("share_forget_paired_text")) }
        .confirmationDialog(L.t("clear_devices"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(L.t("delete"), role: .destructive) {
                app.closeSession()
                app.devices.clear()
            }
        } message: { Text(L.t("clear_devices_confirm")) }
        .confirmationDialog(L.t("unlock_clear"), isPresented: $confirmUnlockClear, titleVisibility: .visible) {
            Button(L.t("unlock_clear"), role: .destructive) {
                UnlockSecrets.forgetAll()
                savedUnlocks = UnlockSecrets.count()
                app.show(L.t("unlock_cleared"))
            }
        } message: { Text(L.t("unlock_clear_confirm")) }
        .sheet(isPresented: $showTips) { GestureTips(mode: .trackpad, os: .windows).presentationDetents([.large]) }
    }

    private var currentCode: String {
        if let c = app.hostLive?.code, app.sharing { return L.t("settings_current_code", Code.format(String(c))) }
        if let c = hostCode { return L.t("settings_current_code", Code.format(String(c.code))) }
        return L.t("settings_no_code")
    }

    /// 锁定鼠标：先落设置（下次连上也按它），连着会话时立刻作用到当前这次连接
    private func setMouseLock(_ on: Bool) {
        app.settings.mouseLock = on
        app.session?.mouseLock = on
    }

    /// 防窥模式：同上。对方不支持 / 只看不控时 `setPrivacy` 自己会忽略，设置仍按用户的意愿记着
    private func setPrivacy(_ on: Bool) {
        app.settings.privacyOn = on
        app.session?.setPrivacy(on)
    }

    /// 让对方窗口铺满（「连接默认」）：记下以后每次连接都这么来，正连着的这台也立刻按新的意思告诉对方。
    /// 只看不控（对方是手机）时 `setFillWindows` 自己会忽略，设置仍按用户的意愿记着
    private func setFillRemote(_ on: Bool) {
        app.settings.fillRemote = on
        app.session?.setFillWindows(on)
    }

    /// 画质滑块当前位置（kbps）：停在吸附点以外时用记下的自由码率，否则用选中档位自带的码率
    private var settingsKbps: Int {
        app.settings.bitrateKbps > 0 ? app.settings.bitrateKbps : Preset.of(app.settings.preset).rateKbps
    }

    /// 当前位置贴着哪一档（自由值返回 nil，显示成「自定义」）
    private var settingsSnapped: Preset? { Preset.ofKbps(settingsKbps) }

    private func labeled(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L.t(t))
            Text(L.t(d)).font(.caption).foregroundStyle(Theme.sub)
        }
    }

    /// 选路偏好的名字：与 Android 的 `routeName` 同一套说法
    private func routeName(_ id: String) -> String {
        switch id {
        case AppSettings.routePreferDirect: return L.t("route_prefer_direct")
        case AppSettings.routeRelayOnly: return L.t("route_relay_only")
        default: return L.t("route_auto")
        }
    }

    /// 移除一台配对过的控制端：先从列表里拿掉（被控端那边晚一拍写回文件），再让它下次重新输配对码
    private func forget(_ p: PairedEntry) {
        pairedList.removeAll { $0.key == p.key }
        app.forgetPairedKey(p.key)
    }

    private func load() {
        server = app.settings.server
        fingerprint = app.settings.fingerprint
        name = app.settings.deviceName
        hostCode = SavedHostCode.load()
        pairedList = PairingFile.paired()
        savedUnlocks = UnlockSecrets.count()
    }

    private func save() {
        var s = app.settings
        let newServer = server.trimmingCharacters(in: .whitespaces)
        let newFp = fingerprint.trimmingCharacters(in: .whitespaces)
        if newServer != s.server || newFp != s.fingerprint {
            // 换了服务器或者重新保存了指纹：忘掉第一次连接时记下的证书
            s.trustServer = nil
            s.trustFp = nil
        }
        s.server = newServer
        s.fingerprint = newFp
        s.deviceName = name.trimmingCharacters(in: .whitespaces)
        app.settings = s
        app.closeSession()
        app.controller.restart()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
