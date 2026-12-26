import SwiftUI
import UIKit

/// 专注模式的浮层菜单：**全部由系统原生控件搭出来**，不再有一处仿制。
///
/// 改前的形态是一张自己画的卡片：自己排的头部行、自己画的返回箭头（圆底 + chevron）、
/// 自己画的 0.5pt 分组线、自己写的 `rowLine` 行骨架 + `chevron.right`、自己实现的胶囊分段控件、
/// 带吸附刻度的自绘滑轨、以及一套 `Layout` 流式布局 + 自量高度滚动。
/// 这一版把这些全部换成系统件：
/// - 整块面板 = `NavigationStack` + `List`（insetGrouped）：分区、行、分隔线、按压缩放、滚动、
///   安全区与 Dynamic Type 全归系统；
/// - 标题与关闭 = `.navigationTitle(设备名)` + `.navigationBarTitleDisplayMode(.inline)` +
///   `ToolbarItem(.cancellationAction)`；
/// - 二级页 = `NavigationLink(value:)` + `.navigationDestination`，返回键是系统导航栏的返回；
/// - 互斥选项 = `Picker(...).pickerStyle(.segmented)`；开关 = `Toggle`；滑轨 = `Slider`；
///   多屏选择 = `Picker(...).pickerStyle(.inline)`（系统打勾）；行内长说明 = `Section` 的 footer；
/// - 玻璃底仍走共享入口 `.orbGlass(_:)`（iOS 26 系统液态玻璃，老系统单层材质），不自己叠高光/描边。
///
/// 放弃了原来的「浮球 `glassEffectID` 形变展开」：卡片改成系统容器后，形变过渡由系统自己不做，
/// 这一层只保留「贴球展开 / 收起」的位置关系（`placement`）。
struct OrbToolbar: View {
    let app: AppModel
    @Bindable var session: RemoteSession
    /// 悬浮球现在的落点：面板贴着球展开（球在哪、往哪边长都由它算）
    @ObservedObject var anchor: OrbAnchor
    let actions: SessionMenuActions

    /// 二级页的导航栈（系统 NavigationStack 的路径）：空 = 主菜单
    @State private var path: [OrbPage] = []
    /// 码率滑块拖动中的位置（kbps 原值）：拖动时只动它，松手才把新画质发给被控端
    @State private var rateDrag: Double?
    @Environment(\.verticalSizeClass) private var vSize

    private var computer: Bool { !session.os.isPhone }

    /// 当前是不是横屏：iPhone 横屏时纵向 size class 是 compact（iPad / 竖屏都是 regular）
    private var landscape: Bool { vSize == .compact }

    /// 菜单行的「墨色」：面板压在深色玻璃底上，系统默认会给 `Button` 行染强调色、给 `NavigationLink` 行
    /// 用另一档颜色、给 `Toggle` / `Picker` 的标签用主色，一屏里出现两三种颜色读不清。
    /// 这里把整行（文字 + `Label` 里的图标）统一钉成白色，规格本身由 `menuRowInk(_:)` 给。
    ///
    /// 作用范围只有「行自己的 `Label` / `Text`」，不碰控件本体：
    /// `Toggle` 的开关、`Picker` 的分段控件与打勾、`Slider` 的滑轨、`ProgressView` 的转圈都保持系统默认配色
    /// （各自的强调色 / 填充色由系统给，硬染白会出现在浅底上看不见的情况）。
    private var rowInk: Color { .white }

    /// 纯文字行（快捷键组合）与 `Picker` 标签的文字：和带图标的行用同一套规格，一行里不会「白字 + 另一档色图标」
    private func rowText(_ s: String) -> some View {
        Text(s).menuRowInk(rowInk)
    }

    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        GeometryReader { geo in
            let spot = placement(geo)
            ZStack(alignment: .topLeading) {
                // 点画面空白处收起（下层的远程画面这一下不响应）。先交给统一的 dismiss 栈：
                // 二级页开着就先退一级，栈空了才真的收起浮层
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { if !DismissStack.shared.dismissTop() { actions.close() } }

                panel
                    .frame(width: spot.width, height: spot.room, alignment: spot.up ? .bottom : .top)
                    .offset(x: spot.x, y: spot.y)
            }
        }
        .ignoresSafeArea()
        // 每次打开都回到主菜单（不留上一轮的二级页）
        .onChange(of: anchor.opens) { _, _ in path.removeAll() }
        // 浮层本身是「退一层」的最后一层：二级页开着时先退页，栈空了才收起浮层
        .dismissLayer(DismissStack.Level.bar) {
            actions.close()
            return true
        }
    }

    // ── 面板：系统 NavigationStack + List ──

    private var panel: some View {
        NavigationStack(path: $path) {
            mainList
                .navigationTitle(displayName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // 关闭：系统导航栏的取消位（原来是自己画的 30pt X 玻璃圆钮）
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            actions.close()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(L.t("close"))
                    }
                }
                .navigationDestination(for: OrbPage.self) { p in
                    content(p)
                        .navigationTitle(title(p))
                        .navigationBarTitleDisplayMode(.inline)
                }
        }
        .clipShape(shape)
        .orbGlass(shape)
        // 二级页占一层：点空白 / 退一层时先回主菜单，浮层留着
        .dismissLayer(DismissStack.Level.panel, enabled: !path.isEmpty) {
            path.removeLast()
            return true
        }
    }

    /// 一块系统 List：背景透明让玻璃透出来（不自己画底），分区与分隔线交给系统
    private func list<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        List {
            content()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .environment(\.defaultMinListRowHeight, 40)
    }

    // ── 主菜单 ──

    private var mainList: some View {
        list {
            // 运行信息（帧率 / 延时 / 码率 / 直连中转 / 分辨率 / 编码格式）：
            // 原来是一套自写流式 `Layout` 排版，现在一段系统 Text 自己换行
            if let line = statsLine {
                Section {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                if !session.viewOnly {
                    Button {
                        actions.keyboard()
                    } label: {
                        Label(L.t("menu_keyboard"), systemImage: "keyboard")
                            .menuRowInk(rowInk)
                    }
                }
                Toggle(isOn: Binding(get: { session.audioOn }, set: { _ in session.setAudio(!session.audioOn) })) {
                    Label(L.t("menu_sound"), systemImage: session.audioOn ? "speaker.wave.2" : "speaker.slash")
                        .menuRowInk(rowInk)
                }
                Toggle(isOn: Binding(get: { session.avSyncOn }, set: { _ in session.setAvSync(!session.avSyncOn) })) {
                    Label(L.t("av_sync"), systemImage: "waveform.path")
                        .menuRowInk(rowInk)
                }
                if let r = actions.rotate {
                    Button {
                        r()
                    } label: {
                        Label(landscape ? L.t("menu_to_portrait") : L.t("menu_to_landscape"),
                              systemImage: landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                            .menuRowInk(rowInk)
                    }
                }
            }

            // 进二级页的四行：标签同样是白字白图标（`NavigationLink` 默认给的是另一档强调色，
            // 和上面的 `Button` 行混在一起就是「两种颜色」的来源）；右端 chevron 由系统画，不动
            Section {
                NavigationLink(value: OrbPage.audio) {
                    Label(L.t("menu_av"), systemImage: "sparkles.tv")
                        .menuRowInk(rowInk)
                }
                if !session.os.isPhone {
                    NavigationLink(value: OrbPage.mouseTouch) {
                        Label(L.t("cat_mouse_touch"), systemImage: "cursorarrow.rays")
                            .menuRowInk(rowInk)
                    }
                }
                if !session.viewOnly {
                    NavigationLink(value: OrbPage.keyboard) {
                        Label(L.t("cat_keyboard"), systemImage: "command")
                            .menuRowInk(rowInk)
                    }
                }
                if session.displays.count > 1 {
                    NavigationLink(value: OrbPage.displays) {
                        Label(L.t("menu_displays"), systemImage: "display.2")
                            .menuRowInk(rowInk)
                    }
                }
            }

            // 低频项（原来折在自绘的「更多」展开里）：系统 List 直接平铺成一个分区
            if moreVisible {
                Section {
                    moreRows
                }
            }

            Section {
                // 断开用的是「离开这台机器」（矩形 + 向右箭头），和网页端电源菜单同一语义。
                // 这一行是唯一不跟 `rowInk` 走的：危险项要红。`role: .destructive` 只把文字染红、图标仍走
                // 系统默认色，所以这里显式给整行同一个红（图标跟着文字，不再一红一白）
                Button(role: .destructive) {
                    actions.disconnect()
                } label: {
                    Label(L.t("disconnect"), systemImage: "rectangle.portrait.and.arrow.right")
                        .menuRowInk(.red)
                }
            }
        }
    }

    /// 「更多」里还剩下至少一项可显示：全都被隐藏时这一区不出现
    private var moreVisible: Bool {
        (computer && app.settings.chipShown("restart"))
            || (session.unlockable && !session.viewOnly && app.settings.chipShown("unlock"))
            || (!session.viewOnly && app.settings.chipShown("files"))
            || app.settings.chipShown("fit")
            || app.settings.chipShown("tips")
            || app.settings.chipShown("minimize")
    }

    // 「更多」里的行同样是白字白图标（六行全是 `Button`，系统默认会把按钮文字染成强调色）
    @ViewBuilder
    private var moreRows: some View {
        if computer, app.settings.chipShown("restart") {
            Button { actions.rebuildCapture() } label: {
                Label(L.t("menu_restart_capture"), systemImage: "arrow.clockwise")
                    .menuRowInk(rowInk)
            }
        }
        if session.unlockable, !session.viewOnly, app.settings.chipShown("unlock") {
            Button { session.askUnlock(nil) } label: {
                Label(L.t("unlock_menu"), systemImage: "lock.open")
                    .menuRowInk(rowInk)
            }
        }
        if !session.viewOnly, app.settings.chipShown("files") {
            Button { actions.files() } label: {
                Label(L.t("menu_files"), systemImage: "doc.badge.arrow.up")
                    .menuRowInk(rowInk)
            }
        }
        if app.settings.chipShown("fit") {
            Button { actions.fit() } label: {
                Label(L.t("menu_fit"), systemImage: "arrow.down.right.and.arrow.up.left")
                    .menuRowInk(rowInk)
            }
        }
        if app.settings.chipShown("tips") {
            Button { actions.tips() } label: {
                Label(L.t("menu_help"), systemImage: "hand.raised")
                    .menuRowInk(rowInk)
            }
        }
        if app.settings.chipShown("minimize") {
            Button { actions.minimize() } label: {
                Label(L.t("menu_minimize"), systemImage: "house")
                    .menuRowInk(rowInk)
            }
        }
    }

    /// 状态条上显示的名字：没有主机名就退回控制码
    private var displayName: String {
        session.hostName.isEmpty ? Code.format(session.code) : session.hostName
    }

    /// 头部运行信息：fps、延时、码率、直连 / 中转、分辨率、编码格式六项拼成一段文字，
    /// 装不下由系统自动换行（不再自绘流式布局）。控制码不显示。
    private var statsLine: String? {
        var parts: [String] = []
        if let st = session.stats {
            parts.append("\(Int(st.fps.rounded())) fps")
            if let r = st.rttMs { parts.append("\(Int(r.rounded())) ms") }
            parts.append(st.kbps >= 1000
                ? String(format: "%.1f Mbps", st.kbps / 1000)
                : "\(Int(st.kbps.rounded())) kbps")
            // 走的路：局域网直连的会话只有这一条局域网连接，被控端的 direct 恒为 false，不能当「中转」显示
            parts.append(session.lanAddr != nil ? L.t("bar_lan") : (st.direct ? L.t("bar_direct") : L.t("bar_via")))
            if st.width > 0, st.height > 0 { parts.append("\(st.width)×\(st.height) px") }
        }
        // 编码格式：优先用被控端报上来的实际编码，还没收到（连接中）就用设置里的格式
        if let e = session.encoder {
            parts.append(e.codec.label + " " + Codec.mark(hardware: e.hardware))
        } else {
            parts.append(session.quality.codec.label)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // ── 二级页 ──

    private func title(_ p: OrbPage) -> String {
        switch p {
        case .audio: return L.t("menu_av")
        case .keyboard: return L.t("cat_keyboard")
        case .displays: return L.t("menu_displays")
        case .mouseTouch: return L.t("cat_mouse_touch")
        }
    }

    @ViewBuilder
    private func content(_ p: OrbPage) -> some View {
        switch p {
        case .audio: audio
        case .keyboard: keyboard
        case .displays: displays
        case .mouseTouch: mouseTouch
        }
    }

    // 鼠标与触控：操作方式（触控板 / 触屏）→ 锁定鼠标 → 本机光标 → 双指滑动的速度与惯性。
    // 全部是系统 Picker / Toggle，说明走 Section footer
    private var mouseTouch: some View {
        let speeds = [2, 5, 9]
        return list {
            Section {
                Picker(selection: Binding(
                    get: { app.settings.touchMode },
                    set: { app.settings.touchMode = $0 }
                )) {
                    // 三档与设置页一致（自动 = 控制电脑用触控板、控制手机用触屏）
                    Text(L.t("mode_auto")).tag("auto")
                    Text(L.t("mode_trackpad")).tag("trackpad")
                    Text(L.t("mode_touch")).tag("touch")
                } label: {
                    rowText(L.t("touch_mode"))
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(modeHint)
            }

            Section {
                if !session.viewOnly {
                    Toggle(isOn: Binding(get: { session.mouseLock }, set: { v in
                        session.mouseLock = v
                        app.settings.mouseLock = v
                    })) {
                        Label(L.t(session.mouseLock ? "menu_mouse_lock_on" : "menu_mouse_lock_off"),
                              systemImage: "cursorarrow.motionlines")
                            .menuRowInk(rowInk)
                    }
                }
                Toggle(isOn: Binding(get: { app.settings.localCursor },
                                     set: { app.settings.localCursor = $0 })) {
                    Label(L.t("local_cursor"), systemImage: "cursorarrow")
                        .menuRowInk(rowInk)
                }
            } footer: {
                Text(L.t("local_cursor_desc"))
            }

            Section {
                Picker(selection: Binding(
                    get: { speeds.firstIndex(of: app.settings.wheelSpeed) ?? 1 },
                    set: { app.settings.wheelSpeed = speeds[$0] }
                )) {
                    Text(L.t("speed_slow")).tag(0)
                    Text(L.t("speed_normal")).tag(1)
                    Text(L.t("speed_fast")).tag(2)
                } label: {
                    rowText(L.t("wheel_speed"))
                }
                .pickerStyle(.segmented)
                Toggle(isOn: Binding(get: { app.settings.touchScrollFling },
                                     set: { app.settings.touchScrollFling = $0 })) {
                    Label(L.t("touch_scroll_fling"), systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .menuRowInk(rowInk)
                }
            } footer: {
                Text(L.t("touch_scroll_fling_desc"))
            }
        }
    }

    /// 操作方式那一行下面的说明：跟着当前档位换（三档都说清楚，和设置页同一套文案）
    private var modeHint: String {
        switch app.settings.touchMode {
        case "touch": return L.t("mode_touch_desc")
        case "trackpad": return L.t("mode_trackpad_desc")
        default: return L.t("mode_auto_desc")
        }
    }

    // 声音与画质：声音（麦克风、同步缓冲）→ 画质（码率滑轨 + 帧率）→ 编码 → 控制端两项开关。
    // 播放声音开关在主菜单那一行，这一页不再重复
    private var audio: some View {
        list {
            Section {
                if session.micState != nil, !session.viewOnly {
                    Toggle(isOn: Binding(get: { session.micOn }, set: { _ in session.setMic(!session.micOn) })) {
                        Label(L.t("menu_mic"), systemImage: "mic")
                            .menuRowInk(rowInk)
                    }
                }
                if session.avSyncOn {
                    Picker(selection: Binding(
                        get: { AvBuffer.levelsMs.firstIndex(of: session.avBufferMs) ?? 0 },
                        set: { session.setAvBufferMs(AvBuffer.levelsMs[$0]) }
                    )) {
                        ForEach(AvBuffer.levelsMs.indices, id: \.self) { k in
                            Text(AvBuffer.levelsMs[k] == 0 ? L.t("av_buffer_off")
                                                           : L.t("av_buffer_ms", AvBuffer.levelsMs[k])).tag(k)
                        }
                    } label: {
                        rowText(L.t("av_buffer"))
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                Text(L.t("mic_row_desc"))
            }

            Section {
                // 码率：系统 Slider（0.5–30 Mbps）。原来滑轨下面那排吸附刻度是自己画的，
                // 现在只留一行摘要 —— 档位说明 / 分辨率 · 帧率 · 码率
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        rowText(L.t("group_picture"))
                        Spacer()
                        Text(Preset.rateLabel(Preset.sliderToKbps(Int(shownRate))))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(get: { shownRate }, set: { rateDrag = $0 }),
                        in: Double(Preset.rateMinKbps)...Double(Preset.rateMaxKbps),
                        step: 100
                    ) { editing in
                        if !editing {
                            commitRate(Int(rateDrag ?? shownRate))
                            rateDrag = nil
                        }
                    }
                    Text(captionFor(snappedPreset))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Picker(selection: Binding(
                    get: { fpsValues.firstIndex(of: session.quality.fps) ?? 0 },
                    set: { applyFps(fpsValues[$0]) }
                )) {
                    ForEach(fpsValues.indices, id: \.self) { k in
                        Text(L.t("fps_value", fpsValues[k])).tag(k)
                    }
                } label: {
                    rowText(L.t("quality_fps"))
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(L.t("quality_rate_hint"))
            }

            let usable = session.usableCodecs
            let auto = app.settings.codec.isEmpty || !usable.contains(where: { $0.wire == app.settings.codec })
            Section {
                Picker(selection: Binding(
                    get: {
                        auto ? -1 : (usable.firstIndex(where: { $0.wire == session.quality.codec.wire }) ?? -1)
                    },
                    set: { k in
                        if k < 0 { session.setCodec(nil) } else { session.setCodec(usable[k]) }
                    }
                )) {
                    Text(L.t("codec_auto_value", usable.first?.short ?? "H.264")).tag(-1)
                    ForEach(usable.indices, id: \.self) { k in
                        Text(usable[k].label).tag(k)
                    }
                } label: {
                    rowText(L.t("group_codec"))
                }
                .pickerStyle(.segmented)
            } footer: {
                if let e = session.encoder {
                    Text(L.t("encoder_info", e.codec.label, e.width, e.height, e.name,
                             e.hardware ? L.t("hardware") : L.t("software")))
                } else {
                    Text(L.t("codec_desc"))
                }
            }

            Section {
                // 手机上一转屏就得用它重报尺寸
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Button { session.fitViewport() } label: {
                        Label(L.t("fit_now"), systemImage: "rectangle.arrowtriangle.2.inward")
                            .menuRowInk(rowInk)
                    }
                }
                Toggle(isOn: Binding(get: { app.settings.adaptiveRes }, set: { v in
                    app.settings.adaptiveRes = v
                    session.pushAdaptive()
                })) {
                    Label(L.t("adaptive_res"), systemImage: "rectangle.inset.filled")
                        .menuRowInk(rowInk)
                }
                Toggle(isOn: Binding(get: { app.settings.hidpi }, set: { v in
                    app.settings.hidpi = v
                    session.hidpiChanged()
                })) {
                    Label(L.t("hidpi"), systemImage: "sparkles")
                        .menuRowInk(rowInk)
                }
            } footer: {
                Text(L.t("adaptive_res_desc"))
            }
        }
    }

    private let fpsValues = [60, 90, 120]

    /// 滑块现在显示的位置（kbps 原值）
    private var shownRate: Double {
        rateDrag ?? Double(Preset.kbpsToSlider(session.quality.kbps))
    }

    /// 当前吸在哪一档预设上（自由值时为 nil）
    private var snappedPreset: Preset? {
        Preset.ofKbps(Preset.sliderToKbps(Int(shownRate)))
    }

    /// 滑块松手：只改码率（吸上档位时连分辨率上限一起换），帧率与编码格式原样带着；
    /// 同时记进「连接默认」，下次连接按这个码率开始
    private func commitRate(_ v: Int) {
        let kbps = Preset.sliderToKbps(v)
        var q = Preset.rateToQuality(v, session.quality)
        q.manualCodec = session.quality.manualCodec
        session.setQuality(q)
        if let p = Preset.ofKbps(kbps) {
            app.settings.preset = p.rawValue
            app.settings.bitrateKbps = 0
        } else {
            app.settings.bitrateKbps = kbps
        }
    }

    /// 滑块下面那行摘要：吸上档位就报档位说明，自由值就把分辨率、帧率、码率列出来
    private func captionFor(_ snapped: Preset?) -> String {
        if let p = snapped { return L.t("preset_\(p.rawValue)_desc") }
        let q = session.quality
        let res = q.maxShort == 0 ? L.t("quality_res_original") : "\(q.maxShort)p"
        return "\(res) · \(q.fps) fps · \(Preset.rateLabel(q.kbps))"
    }

    /// 改帧率：其余值原样带着，编码格式的选择方式也不动
    private func applyFps(_ fps: Int) {
        let cur = session.quality
        var q = Quality(fps: fps, kbps: cur.kbps, maxShort: cur.maxShort,
                        adaptive: cur.adaptive, codec: cur.codec)
        q.manualCodec = cur.manualCodec
        session.setQuality(q)
    }

    // 键盘与输入：双击浮标开关键盘 → 剪贴板 → 快捷键（对方给的系统操作 + 按系统预设的组合）
    private var keyboard: some View {
        list {
            Section {
                Toggle(isOn: Binding(get: { app.settings.doubleTapKeyboard },
                                     set: { app.settings.doubleTapKeyboard = $0 })) {
                    Label(L.t("double_tap_keyboard"), systemImage: "hand.tap")
                        .menuRowInk(rowInk)
                }
            } footer: {
                Text(L.t("double_tap_keyboard_desc"))
            }

            Section {
                Button {
                    guard let text = UIPasteboard.general.string, !text.isEmpty else {
                        app.show(L.t("clipboard_empty"))
                        return
                    }
                    session.sendClipboard(text)
                    app.show(L.t("clipboard_sent"))
                    path.removeAll()
                } label: {
                    Label(L.t("clipboard_send"), systemImage: "doc.on.clipboard")
                        .menuRowInk(rowInk)
                }
                Button {
                    guard let text = UIPasteboard.general.string, !text.isEmpty else {
                        app.show(L.t("clipboard_empty"))
                        return
                    }
                    session.typeText(text)
                    path.removeAll()
                } label: {
                    Label(L.t("clipboard_type"), systemImage: "keyboard.badge.ellipsis")
                        .menuRowInk(rowInk)
                }
            } header: {
                Text(L.t("clipboard_send_desc"))
            }

            if !combos.isEmpty || !(session.hello?.actions.isEmpty ?? true) {
                // 快捷键两段：系统操作与组合键都是纯文字按钮，同样换成白字（原来是强调色）
                Section {
                    if let list = session.hello?.actions, !list.isEmpty {
                        ForEach(list, id: \.self) { a in
                            Button {
                                session.system(a)
                                path.removeAll()
                            } label: {
                                Text(L.t("action_\(a.rawValue)"))
                                    .menuRowInk(rowInk)
                            }
                        }
                    }
                    ForEach(combos, id: \.0) { key, codes in
                        Button {
                            session.input(Input.chord(codes))
                            path.removeAll()
                        } label: {
                            Text(L.t(key))
                                .menuRowInk(rowInk)
                        }
                    }
                }
            }
        }
    }

    private var combos: [(String, [String])] {
        switch session.os {
        case .mac:
            return [("combo_cmd_tab", ["MetaLeft", "Tab"]), ("combo_spotlight", ["MetaLeft", "Space"]),
                    ("combo_mission_control", ["ControlLeft", "ArrowUp"]), ("combo_cmd_w", ["MetaLeft", "KeyW"]),
                    ("combo_cmd_q", ["MetaLeft", "KeyQ"]), ("combo_force_quit", ["MetaLeft", "AltLeft", "Escape"]),
                    ("combo_lock_mac", ["ControlLeft", "MetaLeft", "KeyQ"]), ("combo_screenshot_mac", ["MetaLeft", "ShiftLeft", "Digit5"]),
                    ("combo_copy_mac", ["MetaLeft", "KeyC"]), ("combo_paste_mac", ["MetaLeft", "KeyV"]), ("combo_undo_mac", ["MetaLeft", "KeyZ"])]
        case .android, .ios:
            return []
        default:
            return [("combo_ctrl_alt_del", ["ControlLeft", "AltLeft", "Delete"]), ("combo_alt_tab", ["AltLeft", "Tab"]),
                    ("combo_win", ["MetaLeft"]), ("combo_win_d", ["MetaLeft", "KeyD"]), ("combo_win_e", ["MetaLeft", "KeyE"]),
                    ("combo_win_l", ["MetaLeft", "KeyL"]), ("combo_alt_f4", ["AltLeft", "F4"]),
                    ("combo_task_manager", ["ControlLeft", "ShiftLeft", "Escape"]), ("combo_copy", ["ControlLeft", "KeyC"]),
                    ("combo_paste", ["ControlLeft", "KeyV"]), ("combo_undo", ["ControlLeft", "KeyZ"]), ("combo_print_screen", ["PrintScreen"])]
        }
    }

    // 显示器：对方有多块屏时才能切。系统 inline Picker 自带打勾，不再自己画单选圈 / 对勾
    @ViewBuilder
    private var displays: some View {
        list {
            Section {
                Picker(L.t("menu_displays"), selection: Binding(
                    get: { session.currentDisplay },
                    set: { session.selectDisplay($0) }
                )) {
                    ForEach(session.displays) { d in
                        Text(d.name.isEmpty ? L.t("display_n", d.index + 1) : d.name).menuRowInk(rowInk).tag(d.index)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                if let d = session.displays.first(where: { $0.index == session.currentDisplay }),
                   d.width > 0, d.height > 0 {
                    Text("\(d.width)×\(d.height)\(d.primary ? " · " + L.t("display_primary") : "")")
                }
            }
        }
    }

    // ── 贴球展开的几何（版式保留，控件全部换成系统件） ──

    private let cardMax: CGFloat = 360
    private let minCard: CGFloat = 232
    private let gap: CGFloat = 8
    private let margin: CGFloat = 8

    private struct Spot {
        var x: CGFloat
        var y: CGFloat
        var room: CGFloat
        var width: CGFloat
        var up: Bool
    }

    private func cardWidth(_ geo: GeometryProxy) -> CGFloat {
        min(cardMax, max(0, geo.size.width - margin * 2 - anchor.leading - anchor.trailing))
    }

    /// 贴球展开：
    /// - 横向：球在右半屏就铺在球左边，在左半屏就铺在球右边，卡片边和球边只隔 `gap`；
    /// - 纵向：球在屏幕上半就向下铺、下半就向上铺，上下都够时优先向下；
    /// - 卡片横向被安全区夹回去、正好骑在球上时，改成在球的上下方展开。
    private func placement(_ geo: GeometryProxy) -> Spot {
        let W = geo.size.width, H = geo.size.height
        let top = anchor.top, bottom = anchor.bottom
        let leftEdge = anchor.leading, rightEdge = anchor.trailing
        let r = max(anchor.radius, 23)
        let ball = CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2)
        let minX = leftEdge + margin
        let maxRight = W - rightEdge - margin
        let roomRight = maxRight - (ball.maxX + gap)
        let roomLeft = (ball.minX - gap) - minX
        let preferRight = anchor.right ? (roomRight >= minCard || roomRight >= roomLeft)
                                       : (roomRight > roomLeft)
        let sideRoom = preferRight ? roomRight : roomLeft
        let w = min(cardWidth(geo), max(minCard, sideRoom))
        let x = max(minX, preferRight ? (ball.maxX + gap) : (ball.minX - gap - w))
        let riding = x < ball.maxX + gap && x + w > ball.minX - gap
        let down = H - bottom - margin - ball.maxY
        let up = ball.minY - top - margin
        if down >= up {
            let y = riding ? ball.maxY + gap : max(ball.minY, top + margin)
            return Spot(x: x, y: y, room: max(180, H - bottom - margin - y), width: w, up: false)
        }
        let limit = riding ? ball.minY - gap : ball.maxY
        let y = top + margin
        return Spot(x: x, y: y, room: max(180, limit - y), width: w, up: true)
    }
}

enum OrbPage: String {
    case audio, keyboard, displays, mouseTouch
}

/// 悬浮球在屏幕上的位置（球贴在左边还是右边、球心的高度、安全区）：球被拖动或转屏后刷新，浮层跟着重排
final class OrbAnchor: ObservableObject {
    @Published var y: CGFloat = 0
    /// 球心横坐标与球半径：浮层按它贴到球的里侧，球拖到哪里浮层就跟到哪里
    @Published var x: CGFloat = 0
    @Published var radius: CGFloat = 23
    @Published var right = true
    @Published var top: CGFloat = 0
    @Published var bottom: CGFloat = 0
    /// 横屏时的左右安全区（刘海 / 圆角那一侧）：浮层整体 `.ignoresSafeArea()`，胶囊两端要按它让开
    @Published var leading: CGFloat = 0
    @Published var trailing: CGFloat = 0
    /// 第几次被打开：浮层现在常驻（进会话就建好、关着时透明），靠这个数每次打开都回到主菜单第一页
    @Published var opens = 0
}

private extension View {
    /// 菜单行的唯一规格：`body` 字号 + regular 字重 + 单色符号渲染 + 指定墨色。
    ///
    /// 套在整行上（`Label` / `Text` / `Toggle` 的标签 / `Picker` 的标签）而不是只染文字，
    /// 所以 `Label` 里的 SF Symbol 与文字一定同色同尺寸，不会出现「文字白了、图标还是默认色」。
    /// 只作用在行内容上，`Toggle` 的开关、`Picker` 的分段控件、`Slider` 的滑轨照旧是系统外观。
    func menuRowInk(_ color: Color) -> some View {
        font(.body)
            .fontWeight(.regular)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(color)
    }
}
