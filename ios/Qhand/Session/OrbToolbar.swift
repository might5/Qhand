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
    /// Dock 条上的自定义项（Dock 快捷键页用）：从 `DockStore` 读一次，改完立刻写回
    @State private var dockItems: [DockItem] = []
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
            guard opened > 0 else { return }
            // Dock 上的「＋」要求直达某一页：优先用它，用完就清
            if let p = anchor.pendingPage {
                anchor.pendingPage = nil
                path = [p]
                return
            }
            if let raw = UserDefaults.standard.string(forKey: "QhandOpenPage"),
               let p = OrbPage(rawValue: raw) { path = [p] }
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
        .environment(\.defaultMinListRowHeight, Self.rowHeight)
        // 系统给每行上下各留 ~11：`defaultMinListRowHeight` 只管最小高度，
        // 带 `Toggle` 的行（开关本身 31）照样被顶到 ~50。所以每个 `Section` 自己挂
        // `listRowInsets` 把上下内边距归零，行高才由 `rowHeight` 这一个数说了算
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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
                    Label(L.t("av_sync"), systemImage: "waveform.circle")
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
            } header: {
                Text(L.t("group_common"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

            // 快捷操作：几颗「替对方按一下」的系统键 + 一颗「窗口满屏」开关。
            // 这些组合键以前只能靠外接键盘按出来（⌃↑ / ⌃⌘Q / ⇧⌘5 …），或者自己去 Dock 的自定义面板里
            // 挑出来加上；面板里一行一个说法，点一下就是一次按键
            if !session.viewOnly, systemKeys { quickOps }

            // 会话与窗口：低频，但都是「对这次会话动手」的动作。原来折在自绘的「更多」里，
            // 展开后是一段没有标题的平铺分区，滚动中分不清它和上面哪几行算一类
            if moreVisible {
                Section {
                    moreRows
                } header: {
                    Text(L.t("group_session_window"))
                }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }

            // 设置入口：五个分项页。原来它夹在「常用」和「快捷操作」中间，把动作类行切成两段；
            // 归到最后 —— 先动作、后分项，从上到下一条线读下来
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
                // Dock 快捷键：挑哪几颗动作 / 实时信息 / 组合键放在 Dock 条上
                NavigationLink(value: OrbPage.dockKeys) {
                    Label(L.t("dock_keys_title"), systemImage: "keyboard.badge.ellipsis")
                        .menuRowInk(rowInk)
                }
            } header: {
                Text(L.t("menu_settings"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
                Label(L.t("menu_fill_windows"), systemImage: "square.resize")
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
    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
                Label(L.t("menu_restart_capture"), systemImage: "arrow.counterclockwise")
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

    // ── Dock 快捷键（原来 Dock 上单独那块键位面板，并进这里当二级页） ──
    //
    // 读写都走 `actions.dockItems / setDockItems`：偏好还是那一个 `DockStore`，
    // 写完由控制器通知 Dock 重新载一次，Dock 条上的按钮立刻跟着变。
    // 行与功能面板其它页同一套：系统 List + Section，行高 `rowHeight`。
    private var dockKeys: some View {
        list {
            // 这一页不写说明文字：三组（功能键 / 实时数据 / 系统键位）都是「点一下加上、再点一下拿掉」，
            // 行尾那个 ＋ / ✓ 已经把这件事说清楚了

            Section {
                ForEach(DockAction.allCases) { a in dockActionRow(a) }
            } header: {
                Text(L.t("dock_func_keys"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

            Section {
                ForEach(DockMetric.allCases) { m in dockMetricRow(m) }
            } header: {
                Text(L.t("dock_live_keys"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

            Section {
                ForEach(DockPalette.keys(os: session.os)) { k in dockKeyRow(k) }
            } header: {
                Text(L.t("dock_keys_system"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

            Section {
                Button {
                    applyDock(DockItem.defaults(os: session.os))
                } label: {
                    Text(L.t("dock_keys_reset"))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, minHeight: Self.rowHeight)
                }
                .accessibilityLabel(L.t("dock_keys_reset"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)
        }
        // 进页面时读一次当前列表：之后只跟着本页的增删走，不再每次 body 都去读盘
        .onAppear { dockItems = actions.dockItems() }
    }

    private func applyDock(_ next: [DockItem]) {
        dockItems = next
        actions.setDockItems(next)
    }

    private func toggleDock(_ item: DockItem) {
        applyDock(dockItems.contains(item) ? dockItems.filter { $0 != item } : dockItems + [item])
    }

    private func dockActionRow(_ a: DockAction) -> some View {
        let added = dockItems.contains(.action(a))
        let usable = dockUsable(a)
        return Button {
            guard usable else { return }
            DockHaptic.tap()
            toggleDock(.action(a))
        } label: {
            // 图标两种来源：自绘的三颗（音画同步 / 重建画面 / 补屏）走 Assets，
            // 其余仍是系统符号 —— 与 Dock 条上同一颗按钮共用同一个视图，画法不会分叉
            dockRow(Label {
                Text(a.title(os: session.os))
            } icon: {
                DockActionIcon(action: a, os: session.os, soundOn: session.audioOn, micOn: session.micOn,
                               privacyOn: session.privacyState?.active ?? false)
            },
                    added: added,
                    usable: usable)
        }
        .accessibilityLabel(a.title(os: session.os))
    }

    private func dockMetricRow(_ m: DockMetric) -> some View {
        let added = dockItems.contains(.metric(m))
        return Button {
            DockHaptic.tap()
            toggleDock(.metric(m))
        } label: {
            dockRow(Label(m.title, systemImage: m.icon), added: added, usable: true)
        }
        .accessibilityLabel(m.title)
    }

    private func dockKeyRow(_ k: DockKey) -> some View {
        let added = dockItems.contains(.key(k))
        return Button {
            DockHaptic.tap()
            toggleDock(.key(k))
        } label: {
            dockRow(Text(k.label(os: session.os)), added: added, usable: true)
        }
        .accessibilityLabel(k.label(os: session.os))
    }

    /// 三种行共用的骨架：加着的是强调色文字 + ✓，没加是白字 + ＋，不可用的压暗
    private func dockRow<L: View>(_ label: L, added: Bool, usable: Bool) -> some View {
        HStack(spacing: 8) {
            label
                .font(.system(size: 15))
                .lineLimit(1)
                .foregroundStyle(!usable ? Theme.faint : (added ? Theme.accentText : .white))
            Spacer(minLength: 0)
            Image(systemName: added ? "checkmark" : "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(added ? Theme.accentText : Theme.faint)
        }
        // 同主菜单：内容吃满行高并上下居中，右侧的 ＋ / ✓ 也跟着落在行的中线上
        .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
    }

    /// 这颗动作在对方系统上能不能用（与 Dock 上那颗按钮的暗显口径一致）
    private func dockUsable(_ a: DockAction) -> Bool {
        switch a {
        case .rotate: return actions.rotate != nil
        case .display: return session.displays.count > 1
        case .mission, .lock, .screenshot, .forceQuit: return a.keyCodes(os: session.os) != nil
        case .keyboard: return !session.viewOnly
        case .privacy: return (session.privacyState?.usable ?? false) && !session.viewOnly
        case .mic: return session.micState != nil && !session.viewOnly
        case .unlock: return session.unlockable && !session.viewOnly
        default: return true
        }
    }

    private func title(_ p: OrbPage) -> String {
        switch p {
        case .audio: return L.t("menu_av")
        case .keyboard: return L.t("cat_keyboard")
        case .displays: return L.t("menu_displays")
        case .mouseTouch: return L.t("cat_mouse_touch")
        case .dockKeys: return L.t("dock_keys_title")
        }
    }

    @ViewBuilder
    private func content(_ p: OrbPage) -> some View {
        switch p {
        case .audio: audio
        case .keyboard: keyboard
        case .displays: displays
        case .mouseTouch: mouseTouch
        case .dockKeys: dockKeys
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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
                    // 四档挤在一个分段控件里：只写数字（单位由左侧「帧率」标题交代），读屏仍念完整的「30 fps」
                    ForEach(fpsValues.indices, id: \.self) { k in
                        Text("\(fpsValues[k])").tag(k)
                            .accessibilityLabel(L.t("fps_value", fpsValues[k]))
                    }
                } label: {
                    rowText(L.t("quality_fps"))
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(L.t("quality_rate_hint"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)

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
                    Label(L.t("hidpi"), systemImage: "rectangle.grid.3x2")
                        .menuRowInk(rowInk)
                }
            } footer: {
                Text(L.t("adaptive_res_desc"))
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        }
    }

    private let fpsValues = [30, 60, 90, 120]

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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        }
    }

    // ── 贴 Dock 展开的几何 ──
    //
    // 面板不再是「贴球往外长」那一套：位置与尺寸**直接取键位面板那一块**，由控制器按 Dock 玻璃算好
    // （见 `SessionController.syncOrbAnchor()`）。两块面板因此落在同一个位置上 —— 转屏、换边、
    // Dock 换长短都不用各算一套，也不会再出现「功能面板比键位面板窄一圈、边缘对不上」这类偏差。

    /// 面板里一行的高度：44，和 Dock 条自身的厚度同高，两块面板的行节奏一致
    static let rowHeight: CGFloat = 46

    private let margin: CGFloat = 8

    private struct Spot {
        var x: CGFloat
        var y: CGFloat
        var room: CGFloat
        var width: CGFloat
        var up: Bool
    }

    /// 面板落在哪：**就是键位面板那一块**（位置与尺寸由 `anchor.cardX/cardY/cardW/cardH` 给）。
    /// 这里只做最后一道夹取 —— 屏幕太窄或安全区变大时按安全区内侧兜一下底，别让面板跑出屏幕
    private func placement(_ geo: GeometryProxy) -> Spot {
        let W = geo.size.width, H = geo.size.height
        // 横屏（Dock 竖排）时面板上下本来就顶到 Dock 玻璃的边：底部正好落在 Home 指示条上沿。
        // 这时再按「安全区再往里让 margin」兜一遍，面板会被压短、整体上移，底部跟键位面板
        // 差出那一条（用户看到的就是「横屏还没对上」）。所以横屏只按屏幕物理边界兜底，
        // 竖屏保留 margin —— 竖屏面板底边离 Dock 条还有 `panelGap` 的缝，让这 8pt 不影响对齐
        let slack: CGFloat = anchor.dockVertical ? 0 : margin
        let minX = anchor.leading + slack
        let maxRight = W - anchor.trailing - slack
        let minY = anchor.top + slack
        let maxBottom = H - anchor.bottom - slack
        let limitW = max(maxRight - minX, 120)
        let limitH = max(maxBottom - minY, 120)
        // 转屏那一瞬间还没量到 Dock：先按面板的常规尺寸兜一个，别让面板塌成 0 宽
        let baseW = anchor.cardW > 1 ? anchor.cardW : min(320, limitW)
        let baseH = anchor.cardH > 1 ? anchor.cardH : min(292, limitH)
        let w = min(baseW, limitW)
        let h = min(baseH, limitH)
        let x = min(max(anchor.cardX, minX), max(maxRight - w, minX))
        let y = min(max(anchor.cardY, minY), max(maxBottom - h, minY))
        // 内容一律按底边对齐：竖屏面板是贴着 Dock 条往上长的一块，底边齐 Dock 才对得上键位面板
        return Spot(x: x, y: y, room: h, width: w, up: true)
    }
}

enum OrbPage: String {
    case audio, keyboard, displays, mouseTouch
    /// Dock 快捷键：原来 Dock 上单独一块键位面板，现在并进这里当二级页
    case dockKeys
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
    /// 功能面板该占的那一块（屏幕坐标）：**和键位面板同一个位置、同一套尺寸**。
    /// 竖屏取键位面板那块圆角矩形（宽 = Dock 玻璃内宽、高 `SessionDock.panelHeight`、
    /// 底边离 Dock 条 `SessionDock.panelGap`）；横屏取 Dock 条靠画面那一侧的一块
    /// （宽 `SessionDock.panelWidth`、上下跟玻璃齐平、离条 `panelGap`）
    @Published var cardX: CGFloat = 0
    @Published var cardY: CGFloat = 0
    @Published var cardW: CGFloat = 0
    @Published var cardH: CGFloat = 0
    /// 第几次被打开：浮层现在常驻（进会话就建好、关着时透明），靠这个数每次打开都回到主菜单第一页
    @Published var opens = 0
    /// 这次打开要直接落在哪一页（Dock 上的「＋」要直达快捷键页）；取走即清空
    @Published var pendingPage: OrbPage?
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
            // 行内容吃满 `rowHeight` 并在其中上下居中
            //
            // `listRowInsets` 上下归零之后，行高由 `defaultMinListRowHeight` 顶到 44，
            // 但系统把内容按自己的基线摆进这一行 —— 文字压在分隔线一侧、另一边空一截，
            // 44pt 的行看着像没居中。自己给足高度，多出来的空间由 `frame` 居中分配，
            // 行与行之间的上下留白才对称
            .frame(maxWidth: .infinity, minHeight: OrbToolbar.rowHeight, alignment: .leading)
    }
}
