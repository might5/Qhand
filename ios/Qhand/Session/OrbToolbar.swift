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
        //
        // 顺带一个自测钩子：`-QhandOpenPage audio|keyboard|displays|mouseTouch` 打开面板后直接进二级页。
        // 模拟器窗口拿不到触摸注入，二级页的返回键只能靠它验（不设这个键时完全不生效）
        .onChange(of: anchor.opens) { _, opened in
            path.removeAll()
            guard opened > 0,
                  let raw = UserDefaults.standard.string(forKey: "QhandOpenPage"),
                  let p = OrbPage(rawValue: raw) else { return }
            path = [p]
        }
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
                    // 断开：原来压在列表最下面一段，得滚到底才够得着，挪到右上角。
                    // 带文字不只用箭头：那个「矩形 + 右箭头」光看图容易被当成返回或退出面板。
                    // 这里是显式 HStack 而不是 `Label` + `.titleAndIcon` —— 导航栏里的 Label 只画图标
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .destructive) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            actions.disconnect()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(L.t("disconnect"))
                                    .font(.system(size: 15))
                            }
                        }
                    }
                }
                .navigationDestination(for: OrbPage.self) { p in
                    content(p)
                        .navigationTitle(title(p))
                        .navigationBarTitleDisplayMode(.inline)
                }
        }
        // 横屏时这行比竖屏厚 14pt：竖屏面板顶→导航栏底 64pt，横屏 78pt，多出来的一段在导航栏上方（面板顶与导航栏之间）。
        // 这里在裁剪层**内侧**把 NavigationStack 上提 14pt，这行厚度回到竖屏口径；
        // 被裁的是面板顶上那段空白，不是内容 —— 放在 `clipShape` 之后会顶出面板，所以必须在之前
        .padding(.top, landscape ? -14 : 0)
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
        // 面板只有一块不大的玻璃，行与行、组与组之间没必要留成系统默认那么松：
        // `.insetGrouped` 的组间距默认约 35pt（同 ConnectView 附近列表的口径），
        // 这里压到 10；行高同时从 44 压到 36。二者都还是系统件，只是收掉留白
        .listSectionSpacing(10)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .environment(\.defaultMinListRowHeight, 36)
        // 列表顶部到第一行之间那段空白不是组的间距，是 `insetGrouped` 给滚动内容的上边距（约 35pt），
        // `.listSectionSpacing` 管不到。用 `contentMargins` 单独收到 0，导航栏底就贴着第一行了
        .contentMargins(.top, 0, for: .scrollContent)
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

            // 快捷操作：几颗「替对方按一下」的系统键 + 一颗「窗口满屏」开关。
            // 这些组合键以前只能靠外接键盘按出来（⌃↑ / ⌃⌘Q / ⇧⌘5 …），或者自己去 Dock 的自定义面板里
            // 挑出来加上；面板里一行一个说法，点一下就是一次按键
            if !session.viewOnly, systemKeys { quickOps }

            // 低频项（原来折在自绘的「更多」展开里）：系统 List 直接平铺成一个分区
            if moreVisible {
                Section {
                    moreRows
                }
            }
        }
    }

    /// 对方的系统上有没有这几颗「系统级」组合键可发：mac 与 Windows / Linux 各有一套，手机被控端没有
    private var systemKeys: Bool {
        switch session.os {
        case .mac, .windows, .linux: return true
        default: return false
        }
    }

    /// 快捷操作那一节：窗口满屏（开关）+ 调度中心 / 锁屏 / 截屏 / 强制退出（一次按键）
    @ViewBuilder
    private var quickOps: some View {
        Section {
            Toggle(isOn: Binding(get: { session.fillWindows }, set: { _ in actions.fillWindows() })) {
                Label(L.t("menu_fill_windows"), systemImage: "arrow.up.left.and.arrow.down.right")
                    .menuRowInk(rowInk)
            }
            // 调度中心是 mac 的叫法，Windows / Linux 上同一个位置是「任务视图」
            quickKey(session.os == .mac ? L.t("menu_mission") : L.t("menu_task_view"),
                     "rectangle.3.group", missionCodes)
            if session.os == .mac {
                quickKey(L.t("action_lockScreen"), "lock", ["ControlLeft", "MetaLeft", "KeyQ"])
                quickKey(L.t("action_screenshot"), "camera.viewfinder", ["MetaLeft", "ShiftLeft", "Digit5"])
                quickKey(L.t("menu_force_quit"), "xmark.octagon", ["MetaLeft", "AltLeft", "Escape"])
            } else {
                quickKey(L.t("action_lockScreen"), "lock", ["MetaLeft", "KeyL"])
                quickKey(L.t("action_screenshot"), "camera.viewfinder", ["PrintScreen"])
                quickKey(L.t("menu_task_manager"), "gauge", ["ControlLeft", "ShiftLeft", "Escape"])
            }
        } header: {
            Text(L.t("menu_quick_ops"))
        } footer: {
            Text(L.t("menu_quick_ops_desc"))
        }
    }

    /// 调度中心 / 任务视图的键位：mac 是 ⌃↑，Windows / Linux 是 Win+Tab
    private var missionCodes: [String] {
        session.os == .mac ? ["ControlLeft", "ArrowUp"] : ["MetaLeft", "Tab"]
    }

    /// 面板里「替对方按一下」的一行：发一组 HID 键（和 Dock 上那颗 `DockAction.mission` 同一套），
    /// 发完收起面板 —— 屏幕上要能看到对方的反应，面板挡在那儿就什么也看不见
    private func quickKey(_ title: String, _ icon: String, _ codes: [String]) -> some View {
        Button {
            let k = DockKey(codes: codes)
            session.input(k.press + k.release, now: true)
            DockHaptic.tap()
            actions.close()
        } label: {
            Label(title, systemImage: icon)
                .menuRowInk(rowInk)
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
            // 只读会话（对方是手机）里没有麦克风开关；音画同步关着时也没有缓冲档位可以选。
            // 两个都没有时这一节只剩一行说明小字、没有任何控件，看着像漏了按钮 —— 整节不出现；
            // 麦克风那行不在时，说明文字也跟着不出现（说明讲的就是那一行）
            if (!session.viewOnly && session.micState != nil) || session.avSyncOn {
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
                    if session.micState != nil, !session.viewOnly {
                        Text(L.t("mic_row_desc"))
                    }
                }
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

    // 键盘与输入：剪贴板 → 快捷键（对方给的系统操作 + 按系统预设的组合）
    private var keyboard: some View {
        list {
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
                    ForEach(combos) { k in
                        Button {
                            session.input(Input.chord(k.codes))
                            path.removeAll()
                        } label: {
                            Text(k.label(os: session.os))
                                .menuRowInk(rowInk)
                        }
                    }
                } footer: {
                    Text(L.t("menu_keys_shared"))
                }
            }
        }
    }

    /// 悬浮菜单里的系统快捷键：整份清单（`DockPalette`）
    ///
    /// Dock 改成放功能键之后，Dock 上那份「我加的几颗」不再是快捷键清单的全部，
    /// 菜单这里必须回到完整清单，否则聚光灯、任务管理器这类就再也点不到了。
    private var combos: [DockKey] {
        DockPalette.keys(os: session.os)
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
    /// 向上展开时的最大高度：入口现在挂在屏幕底部的 Dock 上，不限高的话卡片会一路铺到屏幕顶，
    /// 一张面板盖掉大半个画面。封在 520pt，二级页里面自己滚
    private let cardMaxHeight: CGFloat = 520
    private let gap: CGFloat = 12
    private let margin: CGFloat = 8

    private struct Spot {
        var x: CGFloat
        var y: CGFloat
        var room: CGFloat
        var width: CGFloat
        var up: Bool
    }

    /// 面板宽度：横屏与竖屏取同一个数值，转屏时面板宽度不跳。
    ///
    /// 竖屏 Dock 横在底部、入口按钮在最右端，面板就铺在按钮左侧那段；
    /// 横屏 Dock 竖排，横向其实还有更宽的空间，但两块面板一样宽看着才是一套东西，
    /// 所以宽度按屏幕**短边**算，跟方向无关（Air 的 420 短边 → 330pt）。
    /// `pocket` 是入口按钮那一侧占掉的固定一段：Dock 玻璃内缩 6 + 条内 padding 10 + 按钮半宽 15
    /// + 球半径 23 + gap 12 + margin 8 + Dock 容器右边距 16
    private let panelPocket: CGFloat = 90

    private func panelWidth(_ geo: GeometryProxy) -> CGFloat {
        let short = min(geo.size.width, geo.size.height)
        return min(cardMax, max(minCard, short - panelPocket))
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
        let w = panelWidth(geo)
        var x = max(minX, min(maxRight - w, ball.minX - gap - w))
        // 入口按钮的外侧边沿：竖屏是右边沿（面板右边缘与它共线），横屏是下边沿（面板底边与它共线）
        let edgeX = anchor.x + anchor.radius
        let edgeY = anchor.y + anchor.radius
        if !anchor.dockVertical {
            // 竖屏 Dock 横在屏幕底，入口按钮固定在 Dock 最右端：面板宁可整体往右挪，
            // 也让右边缘跟按钮右边沿落在同一条竖线上（宽度不变，左侧留白多一点）
            x = max(minX, min(maxRight, edgeX) - w)
        }
        // 横屏 Dock 是贴右的竖条：面板向左展开时右边沿不许越过玻璃左边（要留出一道 gap）
        if anchor.dockVertical {
            if anchor.dockOnLeft {
                // Dock 贴左：面板朝右展开，左边沿不许越过玻璃右边
                x = min(maxRight - w, max(x, anchor.dockOuter + gap))
            } else {
                x = max(minX, min(x, anchor.dockOuter - gap - w))
            }
        }
        let riding = x < ball.maxX + gap && x + w > ball.minX - gap
        let down = H - bottom - margin - ball.maxY
        let up = ball.minY - top - margin
        if down >= up {
            let y = riding ? ball.maxY + gap : max(ball.minY, top + margin)
            return Spot(x: x, y: y, room: max(180, H - bottom - margin - y), width: w, up: false)
        }
        // 上方展开：**贴着按钮上沿往上长**，高度按 `cardMaxHeight` 封顶
        // （原来是「从屏幕顶 margin 开始铺到按钮上方」，球在屏幕中下部时卡片会顶到最上面、
        //  高度能占掉整屏；现在入口固定在 Dock 上，改成贴按钮、限高，二级页在里面滚）
        // 竖屏 Dock 贴着屏幕底：面板底边取「按钮上沿」和「Dock 玻璃顶边」里更高的那条，
        // 再留一道 gap —— 只按按钮框算会压进玻璃 2pt，看着就是面板跟 Dock 叠在一起
        // 横屏 Dock 是贴着屏幕一侧的竖条、入口按钮在它最底端：面板底边与按钮下边沿共线，
        // 面板左下角正好落在按钮那一格上。竖屏仍按 Dock 玻璃顶边让开
        var limit = riding ? ball.minY - gap : (anchor.dockVertical ? edgeY : ball.maxY)
        if !anchor.dockVertical { limit = min(limit, anchor.dockOuter - gap) }
        let room = min(max(180, limit - (top + margin)), cardMaxHeight)
        return Spot(x: x, y: limit - room, room: room, width: w, up: true)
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
    /// Dock 玻璃靠画面那一侧的边界：竖屏是玻璃顶边的 y、横屏是玻璃左边的 x。
    /// 面板贴 Dock 展开时不许越过这条线 —— 以前按按钮框算，面板底部会压进 Dock 玻璃 2pt（看着就是叠在一起）
    @Published var dockOuter: CGFloat = 0
    /// Dock 现在是不是竖排（横屏时贴着某一侧竖着）：决定 `dockOuter` 是横坐标还是纵坐标
    @Published var dockVertical = false
    /// 横屏时 Dock 是不是贴左边（灵动岛在右）：面板要改朝右边展开
    @Published var dockOnLeft = false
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
