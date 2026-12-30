import SwiftUI
import UIKit

// ───────────────────────────── 键位模型 ─────────────────────────────

/// 系统快捷键：一组 HID 键码（修饰键在前），和 `qhand_proto::session` 的 `KeyEvent.code` 同一套名字
///
/// 界面上显示什么由 `KeyMap.label` 拼出来（`["MetaLeft", "KeyC"]` → `⌘C`），所以自定义键位只需要存码，
/// 不用另存一份文案，也不会出现中英切换后名字对不上的情况。
struct DockKey: Codable, Equatable, Identifiable {
    var codes: [String]

    var id: String { codes.joined(separator: "+") }

    func label(os: OsKind) -> String {
        codes.map { KeyMap.label($0, os: os) }.joined()
    }

    /// 按下 / 松开的顺序：修饰键先按、后松（和真人按键一样，不然应用收到的组合键是断的）
    var press: [JSON] { codes.map { Input.key($0, true) } }
    var release: [JSON] { codes.reversed().map { Input.key($0, false) } }
}

/// Dock 上的「功能键」：Qhand 自己的动作，不是对方系统的键盘组合
///
/// 以前 Dock 上那排键全是发给对方的 HID 组合键（Esc / ⌘C …），可 Dock 的用处是**操作这次会话**：
/// 开键盘、关声音、让画面适配、转屏、切显示器、发文件。这些动作原本只长在悬浮菜单里，
/// 每次都要先点球再点两层。现在它们成为 Dock 的主体，系统组合键退到自定义面板里按需加。
enum DockAction: String, Codable, CaseIterable, Identifiable {
    case keyboard, sound, fit, rotate, display, files, rebuild, minimize

    var id: String { rawValue }

    func title(os: OsKind) -> String {
        switch self {
        case .keyboard: return L.t("menu_keyboard")
        case .sound: return L.t("menu_sound")
        case .fit: return L.t("menu_fit")
        case .rotate: return L.t("menu_rotate")
        case .display: return L.t("menu_displays")
        case .files: return L.t("menu_files")
        case .rebuild: return L.t("menu_restart_capture")
        case .minimize: return L.t("menu_minimize")
        }
    }

    func icon(os: OsKind, soundOn: Bool) -> String {
        switch self {
        case .keyboard: return "keyboard"
        case .sound: return soundOn ? "speaker.wave.2" : "speaker.slash"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .rotate: return "rectangle.landscape.rotate"
        case .display: return "display"
        case .files: return "doc.badge.arrow.up"
        case .rebuild: return "arrow.triangle.2.circlepath"
        case .minimize: return "house"
        }
    }
}

/// Dock 上的一项：要么是 Qhand 的功能键，要么是对方系统的组合键
enum DockItem: Equatable, Identifiable {
    case action(DockAction)
    case key(DockKey)

    var id: String {
        switch self {
        case let .action(a): return "a:" + a.rawValue
        case let .key(k): return "k:" + k.id
        }
    }

    var action: DockAction? { if case let .action(a) = self { return a }; return nil }
    var key: DockKey? { if case let .key(k) = self { return k }; return nil }
}

extension DockItem: Codable {
    private enum CodingKeys: String, CodingKey { case type, action, codes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "action": self = .action(try c.decode(DockAction.self, forKey: .action))
        case "key": self = .key(DockKey(codes: try c.decode([String].self, forKey: .codes)))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown DockItem type")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .action(a):
            try c.encode("action", forKey: .type)
            try c.encode(a, forKey: .action)
        case let .key(k):
            try c.encode("key", forKey: .type)
            try c.encode(k.codes, forKey: .codes)
        }
    }
}

extension DockItem {
    /// 默认那几颗：**以功能键为主**（键盘 / 声音 / 适应屏幕 / 旋转）+ 一颗 Esc（退出全屏、关弹窗最常按）
    static func defaults(os: OsKind) -> [DockItem] {
        [.action(.keyboard), .action(.sound), .action(.fit), .action(.rotate), .key(DockKey(codes: ["Escape"]))]
    }
}

/// Dock 上可以加哪些系统快捷键（自定义面板里的候选）
///
/// 分两组：单键（Esc、方向键这种会反复按的）和组合键（复制粘贴那类）。只列真用得上的，
/// 不把整个键盘搬上来 —— 远程操作时找键比按键更费时间。
enum DockPalette {
    static func keys(os: OsKind) -> [DockKey] {
        let single = ["Escape", "Tab", "Enter", "Backspace", "Delete", "Space",
                      "ArrowLeft", "ArrowUp", "ArrowDown", "ArrowRight",
                      "Home", "End", "PageUp", "PageDown", "F2", "F5"].map { DockKey(codes: [$0]) }
        let mod = os == .mac ? "MetaLeft" : "ControlLeft"
        var combos: [DockKey] = []
        for c in ["KeyC", "KeyV", "KeyX", "KeyZ", "KeyA", "KeyS", "KeyF", "KeyW", "KeyQ", "KeyT", "KeyN"] {
            combos.append(DockKey(codes: [mod, c]))
        }
        combos.append(DockKey(codes: ["ShiftLeft", mod, "KeyZ"]))
        combos.append(DockKey(codes: [mod, "Tab"]))
        combos.append(DockKey(codes: ["AltLeft", "Tab"]))
        combos.append(DockKey(codes: [mod, "ArrowLeft"]))
        combos.append(DockKey(codes: [mod, "ArrowRight"]))
        combos.append(DockKey(codes: [mod, "ArrowUp"]))
        combos.append(DockKey(codes: [mod, "ArrowDown"]))
        // 系统级的那几个：以前只长在悬浮菜单的硬编码表里，Dock 自定义里挑不到。
        switch os {
        case .mac:
            combos.append(DockKey(codes: [mod, "Space"]))                       // 聚光灯
            combos.append(DockKey(codes: ["ControlLeft", "ArrowUp"]))           // 调度中心
            combos.append(DockKey(codes: [mod, "AltLeft", "Escape"]))           // 强制退出
            combos.append(DockKey(codes: ["ControlLeft", mod, "KeyQ"]))         // 锁屏
            combos.append(DockKey(codes: [mod, "ShiftLeft", "Digit5"]))         // 截屏工具
            combos.append(DockKey(codes: [mod, "ShiftLeft", "Digit4"]))         // 区域截图
        case .windows, .linux:
            combos.append(DockKey(codes: ["ControlLeft", "AltLeft", "Delete"])) // 安全选项
            combos.append(DockKey(codes: ["MetaLeft"]))                        // Win
            combos.append(DockKey(codes: ["MetaLeft", "KeyD"]))                // 显示桌面
            combos.append(DockKey(codes: ["MetaLeft", "KeyE"]))                // 资源管理器
            combos.append(DockKey(codes: ["MetaLeft", "KeyL"]))                // 锁屏
            combos.append(DockKey(codes: ["AltLeft", "F4"]))                   // 关当前窗口
            combos.append(DockKey(codes: ["ControlLeft", "ShiftLeft", "Escape"])) // 任务管理器
            combos.append(DockKey(codes: ["PrintScreen"]))                     // 截屏
        default:
            break
        }
        return single + combos
    }
}

/// Dock 的用户配置：自定义项存在本机（`UserDefaults`），换设备 / 换被控端都跟着走
enum DockStore {
    private static let itemsKey = "QhandDockItems"
    private static let shownKey = "QhandDockShown"

    static func load(os: OsKind) -> [DockItem] {
        if let data = UserDefaults.standard.data(forKey: itemsKey),
           let list = try? JSONDecoder().decode([DockItem].self, from: data) {
            return list
        }
        return DockItem.defaults(os: os)
    }

    static func save(_ items: [DockItem]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: itemsKey)
    }

    /// Dock 显不显示（菜单里可以关掉，画面就能用满整个屏幕）
    static var shown: Bool {
        get { UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: shownKey) }
    }
}

/// Dock 的宿主状态：横屏时 Dock 竖着贴右边，这一位由控制器在布局时推
final class DockHostState: ObservableObject {
    @Published var vertical = false
}

/// Dock 能触发的会话动作（控制器注入；Dock 自己只管画和点）
struct DockActions {
    var keyboard: () -> Void
    var fit: () -> Void
    var rotate: (() -> Void)?
    var files: () -> Void
    var rebuild: () -> Void
    var minimize: () -> Void
    var nextDisplay: (() -> Void)?
}

// ───────────────────────────── Dock ─────────────────────────────

/// 会话里的 Dock：竖屏贴底横排，**横屏转成竖条贴右边**（只换排列方向，不挪到画面底部）
///
/// 四条硬规矩：
/// 1. **Dock 条占着位置**：竖屏扣一条高度、横屏扣一条宽度（见 `SessionController.availableRect()`），
///    被控端那块屏的比例跟着变，画面不会被 Dock 压住一截；
/// 2. **功能键为主体**：Dock 上放的是 Qhand 自己的动作（键盘 / 声音 / 适应屏幕 / 旋转 / 显示器 / 文件 …），
///    对方系统的组合键按需从「＋」里加；
/// 3. **应用库在 Dock 条里就地展开**：点右边的格子按钮，键位区整块换成应用图标（同一个高度 /
///    同一个宽度），向左盖住键位区，不再另开一个面板、不再把玻璃顶高一截；
/// 4. **自定义面板浮着**：只有「＋」翻出来的键位面板是浮在画面上的（竖屏向上、横屏向左），
///    不从画面里再扣尺寸、也不重报分辨率。
struct SessionDock: View {
    let session: RemoteSession
    let actions: DockActions
    /// 面板开合（只有键位自定义面板会开合；应用库就地展开，不通知宿主）
    var onPanel: (Bool) -> Void
    @ObservedObject var host: DockHostState

    /// Dock 条的厚度（竖屏是高度、横屏是宽度）：画面让出的就是这么多
    static let barHeight: CGFloat = 72
    /// 键位面板（竖屏向上翻出来时的高度）
    static let panelHeight: CGFloat = 232
    /// 键位面板（横屏向左翻出来时的宽度）
    static let panelWidth: CGFloat = 320
    /// 面板展开后整块多出来的尺寸：面板本身 + 它与 Dock 条之间那条分隔线
    static let panelBlockHeight: CGFloat = panelHeight + 9
    static let panelBlockWidth: CGFloat = panelWidth + 9

    /// 启动时默认展开哪块面板 —— 只在设了环境变量 `QHAND_DOCK_PANEL` 时生效，用来截图核对
    private static func launchPanel() -> Panel {
        switch ProcessInfo.processInfo.environment["QHAND_DOCK_PANEL"] {
        case "apps": return .apps
        case "keys": return .keys
        default: return .none
        }
    }

    private enum Panel: Equatable { case none, apps, keys }

    @State private var items: [DockItem] = []
    // 调试用：QHAND_DOCK_PANEL=apps|keys 时启动就展开对应面板，方便截图核对布局（正常运行为 .none）
    @State private var panel: Panel = SessionDock.launchPanel()
    /// 上次按被控端系统生成默认项时的系统：换了系统（连了另一台）才重排默认项
    @State private var syncedOs: OsKind = .unknown

    private var vertical: Bool { host.vertical }

    var body: some View {
        Group {
            // 玻璃分两种：常态是**胶囊**（圆角取半高，就是底部那颗浮着的药丸），
            // 键位面板展开时换成圆角矩形 —— 那时玻璃长高一截，Capsule 的半径会跟着变成
            // 半宽，整块被裁成椭圆，面板边上会缺一块
            if panel == .keys {
                content.orbGlass(RoundedRectangle(cornerRadius: 36, style: .continuous))
            } else {
                content.orbGlass(Capsule())
            }
        }
        .padding(vertical
                 ? EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 6)
                 : EdgeInsets(top: 0, leading: 12, bottom: 6, trailing: 12))
        .onAppear {
            syncItems()
            if panel == .keys { onPanel(true) }
            if panel == .apps { session.refreshApps() }
        }
        .onChange(of: session.os) { _, _ in syncItems() }
        .onChange(of: panel) { _, new in onPanel(new == .keys) }
    }

    /// 玻璃里面的东西：面板（只在键位自定义时出现）+ Dock 条本身，整体贴容器底边
    private var content: some View {
        Group {
            if vertical {
                // 横屏：Dock 竖条贴右边，键位面板往**左**翻出来（同一块玻璃里向左长）
                HStack(spacing: 0) {
                    if panel == .keys {
                        keysPanel
                        Rectangle()
                            .fill(Color.adaptiveStroke(normal: 0.14, high: 0.26))
                            .frame(width: 1)
                            .padding(.vertical, 10)
                            .padding(.trailing, 8)
                    }
                    bar
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            } else {
                // 竖屏：Dock 横条贴底，键位面板向上翻出来
                VStack(spacing: 0) {
                    if panel == .keys {
                        keysPanel
                        Rectangle()
                            .fill(Color.adaptiveStroke(normal: 0.14, high: 0.26))
                            .frame(height: 1)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                    }
                    bar
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    // MARK: 配置同步

    private func syncItems() {
        let os = session.os
        guard os != syncedOs else { return }
        syncedOs = os
        items = DockStore.load(os: os)
    }

    private func commit(_ list: [DockItem]) {
        items = list
        DockStore.save(list)
    }

    // MARK: Dock 条

    private var bar: some View {
        Group {
            if vertical {
                VStack(spacing: 8) {
                    scrollArea
                    divider
                    appsGridButton
                }
                .padding(8)
                .frame(width: Self.barHeight)
            } else {
                HStack(spacing: 8) {
                    scrollArea
                    divider
                    appsGridButton
                }
                .padding(8)
                .frame(height: Self.barHeight)
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.adaptiveStroke(normal: 0.16, high: 0.3))
            .frame(width: vertical ? 32 : 1, height: vertical ? 1 : 32)
    }

    /// 键位区 / 应用库区：同一块地方，点「应用」就地换成图标，高度（宽度）一点都不变
    private var scrollArea: some View {
        ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
            Group {
                // 用 Lazy 容器：应用库里可能有上百格，非 Lazy 会让每一格同时 `onAppear`，
                // 一展开面板就把几百个图标请求一口气甩给被控端，对方来不及回，界面就整排空块。
                // 换成 Lazy 之后只有真正滚进视野的格子才去要图标（每格自己 `onAppear` 里发）
                if vertical {
                    LazyVStack(spacing: 6) { stripContent }
                } else {
                    LazyHStack(spacing: 6) { stripContent }
                }
            }
            .padding(8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: vertical ? 56 : nil, height: vertical ? nil : 56)
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["QHAND_DOCK_SCROLL_END"] != nil ? .trailing : .topLeading)
        // 上一行是调试用：设了 `QHAND_DOCK_SCROLL_END` 就把键位区直接滑到末尾，方便截图核对
        .mask {
            // 两边收一下边：滑动时不要贴着圆角被裁成半截
            if vertical {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 8)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 8)
                }
            } else {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                }
            }
        }
    }

    @ViewBuilder
    private var stripContent: some View {
        if panel == .apps {
            appsInline
        } else {
            ForEach(items) { item in itemButton(item) }
            inlinePlus
        }
    }

    /// 应用库就地展开：**同一排位置**换成应用图标，向左铺开盖住键位区
    @ViewBuilder
    private var appsInline: some View {
        if let apps = session.apps {
            if apps.isEmpty {
                Text(L.t("dock_apps_empty"))
                    .scaledFont(size: 11)
                    .foregroundStyle(Theme.faint)
                    .frame(width: vertical ? nil : 120, height: vertical ? 56 : nil)
            } else {
                ForEach(apps) { a in appIconCell(a) }
            }
        } else {
            ProgressView()
                .frame(width: 44, height: 44)
        }
    }

    private func appIconCell(_ a: AppEntry) -> some View {
        Button {
            session.launchApp(a)
            panel = .none
        } label: {
            ZStack {
                // 图标就是图标：不再垫一层白色圆角底、也不再留 3pt 内缩。
                // 以前那层底是给「还没取到图标」的空位做占位的，代价是每个真实图标外面都套了一圈方框，
                // 看起来像图标自己被裁掉了一圈 —— 应用图标本身已经是圆角方块，套框纯属多余
                if let img = session.appIcons[a.id] {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                } else {
                    // 图标还没到（正在取 / 对方取不到）：只留一个淡淡的通用符号，不铺底色
                    Image(systemName: "app.fill")
                        .scaledFont(size: 26, weight: .regular)
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(DockPressStyle())
        .accessibilityLabel(a.name)
        // 滚到这一格才要图标：列表可能上百个，一次全要是白占带宽
        .onAppear { session.requestAppIcon(a.id) }
    }

    /// 键位区最后那一颗「+」：外观和键位同一套尺寸，点开 / 收起键位面板
    private var inlinePlus: some View {
        Button {
            toggle(.keys)
        } label: {
            Image(systemName: "plus")
                .scaledFont(size: 17, weight: .semibold)
                .foregroundStyle(panel == .keys ? Theme.accentText : .white)
                .frame(minWidth: 46, minHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(panel == .keys ? 0.3 : 0.14))
                )
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t("dock_keys_title"))
    }

    private func toggle(_ p: Panel) {
        panel = panel == p ? .none : p
        if panel == .apps { session.refreshApps() }
    }

    @ViewBuilder
    private func itemButton(_ item: DockItem) -> some View {
        switch item {
        case let .action(a):
            actionButton(a)
        case let .key(k):
            keyButton(k)
        }
    }

    /// 功能键：图标一颗，按下就做（长按进自定义）
    private func actionButton(_ a: DockAction) -> some View {
        let on = isActive(a)
        return Button {
            perform(a)
        } label: {
            Image(systemName: a.icon(os: session.os, soundOn: session.audioOn))
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(on ? Theme.accentText : .white)
                .frame(minWidth: 46, minHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(on ? 0.26 : 0.14))
                )
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in toggle(.keys) })
        .accessibilityLabel(a.title(os: session.os))
    }

    private func keyButton(_ k: DockKey) -> some View {
        Text(k.label(os: session.os))
            .scaledFont(size: 15, weight: .semibold)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 12)
            .frame(minWidth: 46, minHeight: 46)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(0.14))
            )
            .overlay(alignment: .bottom) {
                if k.codes.count > 1 { Capsule().fill(.white.opacity(0.5)).frame(width: 12, height: 2).padding(.bottom, 4) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            // 点一下发键（按下 + 松开一起发，远程那边收到的是完整的一次击键）
            .onTapGesture { send(k) }
            // 长按进自定义（板上谁都记不住哪颗键要改，给一条不用进设置的路）
            .onLongPressGesture(minimumDuration: 0.45) { toggle(.keys) }
            .accessibilityLabel(k.label(os: session.os))
    }

    private var appsGridButton: some View {
        Button {
            toggle(.apps)
        } label: {
            Image(systemName: "square.grid.2x2")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(panel == .apps ? Theme.accentText : .white)
                .frame(width: 48, height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(panel == .apps ? 0.22 : 0.10))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t("dock_apps"))
    }

    private func send(_ k: DockKey) {
        session.input(k.press + k.release, now: true)
    }

    /// 这颗功能键现在能不能用：旋转要 iPhone、显示器要对方有多块屏
    private func isAvailable(_ a: DockAction) -> Bool {
        switch a {
        case .rotate: return actions.rotate != nil
        case .display: return actions.nextDisplay != nil && session.displays.count > 1
        default: return true
        }
    }

    /// 功能键的「亮着」状态：声音开着、画面已经适配这类才有
    private func isActive(_ a: DockAction) -> Bool {
        switch a {
        case .sound: return session.audioOn
        default: return false
        }
    }

    private func perform(_ a: DockAction) {
        switch a {
        case .keyboard: actions.keyboard()
        case .sound: session.setAudio(!session.audioOn)
        case .fit: actions.fit()
        case .rotate: actions.rotate?()
        case .display: actions.nextDisplay?()
        case .files: actions.files()
        case .rebuild: actions.rebuild()
        case .minimize: actions.minimize()
        }
    }

    // MARK: 键位面板（自定义）

    private var keysPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L.t("dock_keys_title"))
                    .scaledFont(size: 13, weight: .semibold)
                    .foregroundStyle(Theme.sub)
                Text(L.t("dock_keys_hint"))
                    .scaledFont(size: 11)
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
                Spacer()
                Button {
                    commit(DockItem.defaults(os: session.os))
                } label: {
                    Text(L.t("dock_keys_reset"))
                        .scaledFont(size: 12, weight: .medium)
                        .foregroundStyle(Theme.sub)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 功能键：Qhand 自己的动作，点一下加上 / 再点一下拿掉
                    Text(L.t("dock_func_keys"))
                        .scaledFont(size: 11, weight: .semibold)
                        .foregroundStyle(Theme.faint)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(DockAction.allCases) { a in actionChip(a) }
                    }
                    // 对方系统的组合键：常用那几个，需要时自己加
                    Text(L.t("dock_keys_system"))
                        .scaledFont(size: 11, weight: .semibold)
                        .foregroundStyle(Theme.faint)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(DockPalette.keys(os: session.os)) { k in keyChip(k) }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .frame(width: vertical ? Self.panelWidth : nil, height: vertical ? nil : Self.panelHeight)
    }

    private func actionChip(_ a: DockAction) -> some View {
        let added = items.contains(.action(a))
        let usable = isAvailable(a)
        return Button {
            guard usable else { return }
            toggleItem(.action(a))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: a.icon(os: session.os, soundOn: session.audioOn))
                    .scaledFont(size: 12, weight: .semibold)
                Text(a.title(os: session.os))
                    .scaledFont(size: 12, weight: .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(!usable ? Theme.faint : (added ? Theme.accentText : .white))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(added ? 0.24 : 0.10))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a.title(os: session.os))
    }

    private func keyChip(_ k: DockKey) -> some View {
        let added = items.contains(.key(k))
        return Text(k.label(os: session.os))
            .scaledFont(size: 14, weight: .semibold)
            .foregroundStyle(added ? Theme.accentText : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(added ? 0.24 : 0.10))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .onTapGesture { toggleItem(.key(k)) }
            .accessibilityLabel(k.label(os: session.os))
    }

    private func toggleItem(_ item: DockItem) {
        if items.contains(item) {
            commit(items.filter { $0 != item })
        } else {
            commit(items + [item])
        }
    }
}

/// Dock 上的图标键按下时缩一点（和 iOS Dock 的按压反馈一致，不额外加高光）
private struct DockPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Dock 的外壳容器：只把 Dock 自己那层玻璃的触摸留给 Dock，玻璃之外的透明边角放给画面
///
/// 面板改成浮在画面上之后，容器比 Dock 条高出一大块。容器若是普通 `UIView`，
/// `hitTest` 会把整块（连透明边角）都判给它自己，画面下部就点不动了 —— 同 `GameLayerView`。
final class DockPassView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}
