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
    // 顺序就是键位面板里那几行的排列顺序：先会话本身（键盘 / 声音 / 麦克风 / 同步），
    // 再画面（适应 / 适配当前画面 / 自适应 / 补屏 / 铺满），再替对方按的键（调度中心 / 锁屏 / 截屏 /
    // 强制退出），最后解锁与其余会话动作
    case keyboard, sound, mic, avSync
    case fit, fitNow, adaptive, hidpi, fill
    case mission, lock, screenshot, forceQuit
    case unlock, rotate, display, files, rebuild, minimize

    var id: String { rawValue }

    func title(os: OsKind) -> String {
        switch self {
        case .keyboard: return L.t("menu_keyboard")
        case .sound: return L.t("menu_sound")
        case .mic: return L.t("menu_mic")
        case .avSync: return L.t("av_sync")
        case .fit: return L.t("menu_fit")
        case .fitNow: return L.t("fit_now")
        case .adaptive: return L.t("adaptive_res")
        case .hidpi: return L.t("hidpi")
        // 「窗口满屏」跟 ⌘⇧F、设置页那个开关是同一条路（`SessionController.toggleFillWindows`）
        case .fill: return L.t("menu_fill_windows")
        // 调度中心是 mac 的叫法；Windows / Linux 上同一个键位是「任务视图」
        case .mission: return os == .mac ? L.t("menu_mission") : L.t("menu_task_view")
        case .lock: return L.t("action_lockScreen")
        case .screenshot: return L.t("action_screenshot")
        case .forceQuit: return os == .mac ? L.t("menu_force_quit") : L.t("menu_task_manager")
        case .unlock: return L.t("unlock_menu")
        case .rotate: return L.t("menu_rotate")
        case .display: return L.t("menu_displays")
        case .files: return L.t("menu_files")
        case .rebuild: return L.t("menu_restart_capture")
        case .minimize: return L.t("menu_minimize")
        }
    }

    func icon(os: OsKind, soundOn: Bool = false, micOn: Bool = false) -> String {
        switch self {
        case .keyboard: return "keyboard"
        case .sound: return soundOn ? "speaker.wave.2" : "speaker.slash"
        case .mic: return micOn ? "mic" : "mic.slash"
        case .avSync: return "waveform.path"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .fitNow: return "rectangle.arrowtriangle.2.inward"
        case .adaptive: return "rectangle.inset.filled"
        case .hidpi: return "sparkles"
        case .fill: return "arrow.up.left.and.arrow.down.right"
        case .mission: return "rectangle.3.group"
        case .lock: return "lock"
        case .screenshot: return "camera.viewfinder"
        case .forceQuit: return os == .mac ? "xmark.octagon" : "gauge"
        case .unlock: return "lock.open"
        case .rotate: return "rectangle.landscape.rotate"
        case .display: return "display"
        case .files: return "doc.badge.arrow.up"
        case .rebuild: return "arrow.triangle.2.circlepath"
        case .minimize: return "house"
        }
    }

    /// 这颗动作要按的对方系统组合键（只有「其实是替对方按一下」的那几颗才走这条路）：
    /// 调度中心 / 锁屏 / 截屏 / 强制退出没有 Qhand 自己的命令，只能当成一次按键发过去
    func keyCodes(os: OsKind) -> [String]? {
        switch self {
        case .mission:
            switch os {
            case .mac: return ["ControlLeft", "ArrowUp"]                    // ⌃↑ 调度中心
            case .windows, .linux: return ["MetaLeft", "Tab"]               // Win+Tab 任务视图
            case .android, .ios, .unknown: return nil
            }
        case .lock:
            switch os {
            case .mac: return ["ControlLeft", "MetaLeft", "KeyQ"]           // ⌃⌘Q 锁屏
            case .windows, .linux: return ["MetaLeft", "KeyL"]              // Win+L
            case .android, .ios, .unknown: return nil
            }
        case .screenshot:
            switch os {
            case .mac: return ["MetaLeft", "ShiftLeft", "Digit5"]           // ⇧⌘5 截屏工具
            case .windows, .linux: return ["PrintScreen"]                   // PrtSc
            case .android, .ios, .unknown: return nil
            }
        case .forceQuit:
            switch os {
            case .mac: return ["MetaLeft", "AltLeft", "Escape"]             // ⌥⌘Esc 强制退出
            case .windows, .linux: return ["ControlLeft", "ShiftLeft", "Escape"] // 任务管理器
            case .android, .ios, .unknown: return nil
            }
        default: return nil
        }
    }
}

/// Dock 上的「实时信息」：帧率和延时合成一颗按钮，不按什么，只是报数
///
/// 一开始是两条（帧率一条、延时一条），太占地方；合成一条之后两行小字上下排，
/// 数字比别的按钮小一号，28×28 的格子里放得下。
enum DockMetric: String, CaseIterable, Identifiable {
    case live

    var id: String { rawValue }

    var title: String { L.t("dock_metric_live") }

    var icon: String { "speedometer" }
}

/// Dock 上的一项：要么是 Qhand 的功能键，要么是对方系统的组合键
enum DockItem: Equatable, Identifiable {
    case action(DockAction)
    case key(DockKey)
    case metric(DockMetric)

    var id: String {
        switch self {
        case let .action(a): return "a:" + a.rawValue
        case let .key(k): return "k:" + k.id
        case let .metric(m): return "m:" + m.rawValue
        }
    }

    var action: DockAction? { if case let .action(a) = self { return a }; return nil }
    var key: DockKey? { if case let .key(k) = self { return k }; return nil }
    var metric: DockMetric? { if case let .metric(m) = self { return m }; return nil }
}

extension DockItem: Codable {
    private enum CodingKeys: String, CodingKey { case type, action, metric, codes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "action": self = .action(try c.decode(DockAction.self, forKey: .action))
        case "key": self = .key(DockKey(codes: try c.decode([String].self, forKey: .codes)))
        // 老数据里还带着 "metric": "fps" / "rtt"，合成一条之后不再区分，读到就当那一颗
        case "metric": self = .metric(.live)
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
        case .metric:
            try c.encode("metric", forKey: .type)
        }
    }
}

extension DockItem {
    /// 默认那几颗：**全是 Qhand 自己的动作**，一颗「发给对方的键」都不放
    ///
    /// 以前默认里还带一颗 Esc。Dock 上那排是「操作这次会话」的快捷键，对方系统的按键属于另一个语义
    /// （要按对方软件的 ⌘C / Esc 是少数场景），全都退到键位面板里按需加，默认这几颗才装得下新加的
    /// 「窗口满屏」「调度中心」。调度中心只有 mac / Windows 有对应键位，其它系统自己会去灰
    static func defaults(os: OsKind) -> [DockItem] {
        _ = os
        return [.action(.keyboard), .action(.sound), .action(.fill), .action(.mission),
                .action(.fit), .action(.rotate)]
    }
}

/// Dock 上可以加哪些系统快捷键（自定义面板里的候选）
///
/// 分两组：单键（Esc、方向键这种会反复按的）和组合键（复制粘贴那类）。
/// 候选**只留真用得上的那几个**：原来单键 16 个、组合键二十多个，一屏滚两下还挑不完，
/// 挑键比按键本身更费时间。现在单键 10 个、mac 上组合键 15 个，一屏基本看得完。
enum DockPalette {
    static func keys(os: OsKind) -> [DockKey] {
        let single = ["Escape", "Tab", "Enter", "Backspace", "Delete", "Space",
                      "ArrowLeft", "ArrowUp", "ArrowDown", "ArrowRight"].map { DockKey(codes: [$0]) }
        let mod = os == .mac ? "MetaLeft" : "ControlLeft"
        var combos: [DockKey] = []
        for c in ["KeyC", "KeyV", "KeyX", "KeyZ", "KeyA", "KeyF", "KeyW", "KeyQ"] {
            combos.append(DockKey(codes: [mod, c]))
        }
        combos.append(DockKey(codes: ["ShiftLeft", mod, "KeyZ"]))
        combos.append(DockKey(codes: [mod, "Tab"]))
        combos.append(DockKey(codes: ["AltLeft", "Tab"]))
        // 系统级的那几个：以前只长在悬浮菜单的硬编码表里，Dock 自定义里挑不到。
        switch os {
        case .mac:
            combos.append(DockKey(codes: [mod, "Space"]))                       // 聚光灯
            combos.append(DockKey(codes: ["ControlLeft", "ArrowUp"]))           // 调度中心
            combos.append(DockKey(codes: ["ControlLeft", mod, "KeyQ"]))         // 锁屏
            combos.append(DockKey(codes: [mod, "ShiftLeft", "Digit5"]))         // 截屏工具
        case .windows, .linux:
            combos.append(DockKey(codes: ["MetaLeft", "KeyD"]))                // 显示桌面
            combos.append(DockKey(codes: ["MetaLeft", "KeyL"]))                // 锁屏
            combos.append(DockKey(codes: ["AltLeft", "F4"]))                   // 关当前窗口
            combos.append(DockKey(codes: ["ControlLeft", "ShiftLeft", "Escape"])) // 任务管理器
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
    /// 配置的版本号：只在需要动老数据时加一（见 `migrate`）
    private static let versionKey = "QhandDockVersion"
    private static let version = 4

    static func load(os: OsKind) -> [DockItem] {
        var list: [DockItem]?
        if let data = UserDefaults.standard.data(forKey: itemsKey),
           let decoded = try? JSONDecoder().decode([DockItem].self, from: data) {
            list = decoded
        }
        list = migrate(list, os: os)
        return list ?? DockItem.defaults(os: os)
    }

    /// 老配置的整理（版本 3）
    ///
    /// 1. 把 Dock 上「发给对方的键」全部撤掉：那排一格一格的 ⌘C / Esc 曾经是 Dock 的主体，
    ///    现在 Dock 只放 Qhand 自己的动作（键盘 / 声音 / 窗口满屏 / 调度中心 / 适应屏幕 / 旋转 …），
    ///    对方的按键退回键位面板里按需加 —— 一排里混着两种语义，既挤又看不出哪颗是「操作会话」。
    /// 2. 「窗口满屏」「调度中心」这次新加的两颗主动补进去（键盘、声音之后）：这次改版的重点就是
    ///    把它们放到手边，老配置里没有的话不该还得自己去面板里翻。
    /// 只做一次：之后用户自己拿掉的、加回来的都不会再被改动
    private static func migrate(_ list: [DockItem]?, os: OsKind) -> [DockItem]? {
        let v = UserDefaults.standard.integer(forKey: versionKey)
        guard v < version else { return list }
        defer { UserDefaults.standard.set(version, forKey: versionKey) }
        var next = (list ?? DockItem.defaults(os: os)).filter { $0.key == nil }
        if next.isEmpty { next = DockItem.defaults(os: os) }
        // 不按对方系统判断要不要补：Dock 配置是跨设备共用的一份，现在对方是手机不代表以后还是
        // （`mission` 连手机时自己会灰着，用户拿掉就行）
        let added: [DockItem] = [.action(.fill), .action(.mission)]
        for item in added.reversed() where !next.contains(item) {
            next.insert(item, at: min(2, next.count))
        }
        save(next)
        return next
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
    /// 横屏时功能 Dock 是不是贴在**左**侧：灵动岛（物理挖孔）在哪一侧，Dock 就让到另一侧，
    /// 否则挖孔会压住 Dock 上的按钮。状态条恒在 Dock 的另一侧（= 挖孔那一侧）
    @Published var dockOnLeft = false
    /// 功能面板（原来点悬浮球才开的那张卡片）现在开着：合并按钮据此点亮，资源库让位收起来
    @Published var featureOpen = false
}

/// Dock 能触发的会话动作（控制器注入；Dock 自己只管画和点）
struct DockActions {
    var keyboard: () -> Void
    var fit: () -> Void
    /// 「让对方窗口铺满」开 → 关、关 → 开：和 ⌘⇧F、设置页那个开关同一条路
    /// （控制器里的 `toggleFillWindows`，会写回连接默认并立刻告诉对方）
    var fill: () -> Void
    var rotate: (() -> Void)?
    var files: () -> Void
    var rebuild: () -> Void
    var minimize: () -> Void
    var nextDisplay: (() -> Void)?
    /// 功能面板开合：`true` 打开、`false` 收起。面板本身在控制器那层（贴 Dock 右端展开）
    var feature: (Bool) -> Void
}

// ───────────────────────────── Dock ─────────────────────────────

/// 会话里的 Dock：竖屏贴底横排，**横屏转成竖条贴右边**（只换排列方向，不挪到画面底部）
///
/// 四条硬规矩：
/// 1. **Dock 条占着位置**：竖屏扣一条高度、横屏扣一条宽度（见 `SessionController.availableRect()`），
///    被控端那块屏的比例跟着变，画面不会被 Dock 压住一截；
/// 2. **功能键为主体**：Dock 上放的是 Qhand 自己的动作（键盘 / 声音 / 适应屏幕 / 旋转 / 显示器 / 文件 …），
///    对方系统的组合键按需从「＋」里加；
/// 3. **右端只有一颗功能面板按钮**：应用库（资源库）已整体移除，Dock 不再列对方应用 ——
///    点右端那颗就是开 / 收功能面板，不再有「短按资源库、长按面板」的分叉；
/// 4. **自定义面板浮着**：只有「＋」翻出来的键位面板是浮在画面上的（竖屏向上、横屏向左），
///    不从画面里再扣尺寸、也不重报分辨率。
struct SessionDock: View {
    let app: AppModel
    let session: RemoteSession
    let actions: DockActions
    /// 面板开合（只有键位自定义面板会开合；应用库就地展开，不通知宿主）
    var onPanel: (Bool) -> Void
    @ObservedObject var host: DockHostState

    /// Dock 条的厚度（竖屏是高度、横屏是宽度）：画面让出的就是这么多
    ///
    /// 与首页右上那颗系统「已连接」按钮同高（实测 43.5pt）：里面按 3 + 38 + 3 分，
    /// 格子在 38 那条里 32 见方 —— 条越薄，画面能吃的高度越多
    static let barHeight: CGFloat = 44
    /// Dock 里每一格的边长（功能键 / 键名 / 实时信息 / 右端面板按钮共用这一个口径）
    ///
    /// 从 28 放大到 32：Dock 压薄到 44 之后图标显小，但条厚不能再加（画面让位跟着变多），
    /// 只能把条内那圈内边距压到 3、格子吃到 32 —— 这已是 44 条里的极限
    static let cell: CGFloat = 32
    /// 键位区里两颗按钮之间的间距：原来是 4，44 高的条里挤得指头容易点错隔壁那颗；
    /// 拉开到 6 之后一排还是放得下（角上那颗「＋」跟着一起放宽）
    static let stripGap: CGFloat = 6

    /// 键位面板（竖屏向上翻出来时的高度）
    /// 键位面板高度：232 只够原来两段格子；现在多了「实时信息」一段（一行标题 + 一行格子），放到 292
    static let panelHeight: CGFloat = 292
    /// 键位面板（横屏向左翻出来时的宽度）
    static let panelWidth: CGFloat = 320
    /// 面板展开后整块多出来的尺寸：面板本身 + 它与 Dock 条之间那条分隔线
    static let panelBlockHeight: CGFloat = panelHeight + 9
    static let panelBlockWidth: CGFloat = panelWidth + 9
    /// 玻璃贴不到宿主容器的边缘：`body` 上那道 `.padding` 的内缩量（竖屏左右 12、底 6；横屏上下 12、右 6）。
    ///
    /// 宿主布局（`SessionController.layoutDock`）必须把它补回来 —— 否则容器算出来的 21pt 是**容器**的边界，
    /// 玻璃还往里缩 12pt / 6pt，画面上看到的胶囊就比首页标签栏窄一圈、还高 6pt（这就是「对不齐」的原因）
    static let glassInsetSide: CGFloat = 12
    static let glassInsetBottom: CGFloat = 6

    /// 启动时默认展开哪块面板 —— 只在 Xcode 直接调试时认环境变量 `QHAND_DOCK_PANEL`，用来截图核对
    ///
    /// 加 `OS_ACTIVITY_DT_MODE` 这道门槛：devicectl 装到真机上跑时，外面的 shell 环境会原样带进来，
    /// 之前用同一个变量做过截图，真机上每次进会话都自己弹出键位面板。调试开关不该出现在日常使用路径上
    private static func launchPanel() -> Panel {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["OS_ACTIVITY_DT_MODE"] != nil,
              ProcessInfo.processInfo.environment["QHAND_DOCK_PANEL"] == "keys" else { return .none }
        return .keys
        #else
        return .none
        #endif
    }

    private enum Panel: Equatable { case none, keys }

    @State private var items: [DockItem] = []
    // 调试用：QHAND_DOCK_PANEL=keys 时启动就展开键位面板，方便截图核对布局（正常运行为 .none）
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
                content.orbGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                content.orbGlass(Capsule())
            }
        }
        // 横屏贴左时不铺 trailing 那 6pt、改铺 leading：玻璃仍然紧贴屏幕那一边
        .padding(vertical
                 ? (host.dockOnLeft
                    ? EdgeInsets(top: Self.glassInsetSide, leading: Self.glassInsetBottom, bottom: Self.glassInsetSide, trailing: 0)
                    : EdgeInsets(top: Self.glassInsetSide, leading: 0, bottom: Self.glassInsetSide, trailing: Self.glassInsetBottom))
                 : EdgeInsets(top: 0, leading: Self.glassInsetSide, bottom: Self.glassInsetBottom, trailing: Self.glassInsetSide))
        .onAppear {
            syncItems()
            if panel == .keys { onPanel(true) }
        }
        .onChange(of: session.os) { _, _ in syncItems() }
        .onChange(of: panel) { _, new in onPanel(new == .keys) }
        // 功能面板开了：键位面板先收起来（两块面板不叠在同一个位置上）
        .onChange(of: host.featureOpen) { _, open in if open, panel != .none { panel = .none } }
    }

    /// 玻璃里面的东西：面板（只在键位自定义时出现）+ Dock 条本身，整体贴容器底边
    private var content: some View {
        Group {
            if vertical {
                // 横屏：键位面板一律**朝画面那侧**翻出来 —— Dock 贴右就往左长，贴左就往右长
                HStack(spacing: 0) {
                    if panel == .keys && !host.dockOnLeft {
                        keysPanel
                        Rectangle()
                            .fill(Color.adaptiveStroke(normal: 0.14, high: 0.26))
                            .frame(width: 1)
                            .padding(.vertical, 10)
                            .padding(.trailing, 8)
                    }
                    bar
                    if panel == .keys && host.dockOnLeft {
                        Rectangle()
                            .fill(Color.adaptiveStroke(normal: 0.14, high: 0.26))
                            .frame(width: 1)
                            .padding(.vertical, 10)
                            .padding(.leading, 8)
                        keysPanel
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: host.dockOnLeft ? .topLeading : .topTrailing)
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
                VStack(spacing: 6) {
                    scrollArea
                    divider
                    mergeButton
                }
                // 贴底那一端多留 10：键位区里的格子自带 `scrollArea` 的 3pt 内边距，
                // 加起来离玻璃 13pt；右端那颗按钮没有那层内边距，只按 6 留就到了玻璃圆角上，
                // 胶囊在这一端的圆角往内收十几点，按钮看着就快被挤出去。
                // 厚度方向（leading / trailing）只留 3：44 减去 38 的滚动区，格子才吃得到 32
                .padding(EdgeInsets(top: 6, leading: 3, bottom: 10, trailing: 3))
                .frame(width: Self.barHeight)
            } else {
                HStack(spacing: 6) {
                    scrollArea
                    divider
                    mergeButton
                }
                // 右端（面板按钮那一端）同理多留 10，和左边键盘格子对齐成同一道 13pt 边距；
                // 上下只留 3：44 减去 38 的滚动区，格子才吃得到 32
                .padding(EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 10))
                .frame(height: Self.barHeight)
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.adaptiveStroke(normal: 0.16, high: 0.3))
            .frame(width: vertical ? 22 : 1, height: vertical ? 1 : 22)
    }

    /// 键位区 / 应用库区：同一块地方，点「应用」就地换成图标，高度（宽度）一点都不变
    private var scrollArea: some View {
        ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
            Group {
                // 用 Lazy 容器：应用库里可能有上百格，非 Lazy 会让每一格同时 `onAppear`，
                // 一展开面板就把几百个图标请求一口气甩给被控端，对方来不及回，界面就整排空块。
                // 换成 Lazy 之后只有真正滚进视野的格子才去要图标（每格自己 `onAppear` 里发）
                if vertical {
                    LazyVStack(spacing: Self.stripGap) { stripContent }
                } else {
                    LazyHStack(spacing: Self.stripGap) { stripContent }
                }
            }
            .padding(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: vertical ? 38 : nil, height: vertical ? nil : 38)
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["QHAND_DOCK_SCROLL_END"] != nil ? .trailing : .topLeading)
        // 上一行是调试用：设了 `QHAND_DOCK_SCROLL_END` 就把键位区直接滑到末尾，方便截图核对
        .mask {
            // 两边收一下边：滑动时不要贴着圆角被裁成半截
            if vertical {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 6)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 6)
                }
            } else {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 8)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 8)
                }
            }
        }
    }

    @ViewBuilder
    private var stripContent: some View {
        ForEach(items) { item in itemButton(item) }
        inlinePlus
    }

    /// 键位区最后那一颗「+」：外观和键位同一套尺寸，点开 / 收起键位面板
    private var inlinePlus: some View {
        Button {
            toggle(.keys)
        } label: {
            Image(systemName: "plus")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(panel == .keys ? Theme.accentText : .white)
                .frame(minWidth: Self.cell, minHeight: Self.cell)
        }
        .buttonStyle(DockPressStyle())
        .accessibilityLabel(L.t("dock_keys_title"))
    }

    private func toggle(_ p: Panel) {
        panel = panel == p ? .none : p
    }

    @ViewBuilder
    private func itemButton(_ item: DockItem) -> some View {
        switch item {
        case let .action(a):
            actionButton(a)
        case let .key(k):
            keyButton(k)
        case let .metric(m):
            metricCell(m)
        }
    }

    /// 实时信息：帧率与延时上下两行，数字小一号；按不动什么，长按照旧进键位面板好拿掉
    private func metricCell(_ m: DockMetric) -> some View {
        let fps = session.stats?.fps
        let rtt = session.stats?.rttMs
        let fpsLow = (fps ?? 0) > 0 && (fps ?? 0) < 24
        let rttHigh = (rtt ?? 0) > 150
        return VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(fps.map { "\(Int($0.rounded()))" } ?? "--")
                    .scaledFont(size: 11, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(fpsLow ? Theme.warn : Theme.accentText)
                Text("fps")
                    .scaledFont(size: 7.5, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(rtt.map { "\(Int($0.rounded()))" } ?? (session.stats == nil ? "--" : "—"))
                    .scaledFont(size: 11, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(rttHigh ? Theme.warn : Theme.accentText)
                Text("ms")
                    .scaledFont(size: 7.5, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
        }
                .frame(minWidth: Self.cell, minHeight: Self.cell)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.45) { toggle(.keys) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.title) \(fps.map { "\(Int($0.rounded()))" } ?? "--") fps "
                            + (rtt.map { "\(Int($0.rounded())) ms" } ?? ""))
    }

    /// 功能键：图标一颗，按下就做（长按进自定义）
    private func actionButton(_ a: DockAction) -> some View {
        let on = isActive(a)
        return Button {
            perform(a)
        } label: {
            Image(systemName: a.icon(os: session.os, soundOn: session.audioOn, micOn: session.micOn))
                .scaledFont(size: 19, weight: .semibold)
                .foregroundStyle(on ? Theme.accentText : .white)
                .frame(minWidth: Self.cell, minHeight: Self.cell)
        }
        .buttonStyle(DockPressStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in toggle(.keys) })
        .accessibilityLabel(a.title(os: session.os))
    }

    private func keyButton(_ k: DockKey) -> some View {
        // 键位也走 Button：底色统一交给 `DockPressStyle`，常态一律不铺，按下去才浮一层
        Button {
            send(k)
        } label: {
            Text(k.label(os: session.os))
                .scaledFont(size: 13, weight: .semibold)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 6)
                .frame(minWidth: Self.cell, minHeight: Self.cell)
                .overlay(alignment: .bottom) {
                    if k.codes.count > 1 { Capsule().fill(.white.opacity(0.5)).frame(width: 12, height: 2).padding(.bottom, 4) }
                }
        }
        .buttonStyle(DockPressStyle())
        // 长按进自定义（板上谁都记不住哪颗键要改，给一条不用进设置的路）
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in toggle(.keys) })
        .accessibilityLabel(k.label(os: session.os))
    }

    /// 右端那颗：开 / 收功能面板
    ///
    /// 以前它是「资源库 + 功能面板」合并按钮，按对方系统分短按 / 长按两条路。
    /// 资源库（对方应用列表 + 图标）已整体移除：远程操作真要用对方某个应用，在画面上直接点更快，
    /// 这一排图标既占地方，又要额外拉列表、逐格拉图标。现在它只剩一件事 —— 短按开 / 收功能面板。
    private var mergeButton: some View {
        let on = host.featureOpen
        return Button {
            actions.feature(!host.featureOpen)
        } label: {
            Image(systemName: "circle.grid.2x2")
                .scaledFont(size: 19, weight: .semibold)
                .foregroundStyle(on ? Theme.accentText : .white)
                .frame(width: Self.cell, height: Self.cell)
        }
        .buttonStyle(DockPressStyle())
        .accessibilityLabel(L.t("menu_more"))
    }

        private func send(_ k: DockKey) {
        session.input(k.press + k.release, now: true)
    }

    /// 这颗功能键现在能不能用：
    /// - 旋转要 iPhone，显示器要对方有多块屏；
    /// - 调度中心 / 锁屏 / 截屏 / 强制退出要对方系统有这个键位（手机被控端没有）；
    /// - 麦克风要对方报过麦克风状态、解锁要对方允许远程解锁，两者都只在能操作时才有意义
    private func isAvailable(_ a: DockAction) -> Bool {
        switch a {
        case .rotate: return actions.rotate != nil
        case .display: return actions.nextDisplay != nil && session.displays.count > 1
        case .mission, .lock, .screenshot, .forceQuit: return a.keyCodes(os: session.os) != nil
        case .mic: return session.micState != nil && !session.viewOnly
        case .unlock: return session.unlockable && !session.viewOnly
        default: return true
        }
    }

    /// 功能键的「亮着」状态：声音 / 麦克风 / 同步 / 自适应 / 补屏 / 铺满这类开关类的才有
    private func isActive(_ a: DockAction) -> Bool {
        switch a {
        case .sound: return session.audioOn
        case .mic: return session.micOn
        case .avSync: return session.avSyncOn
        case .adaptive: return app.settings.adaptiveRes
        case .hidpi: return app.settings.hidpi
        case .fill: return session.fillWindows
        default: return false
        }
    }

    private func perform(_ a: DockAction) {
        // 除了「实时信息」那种只看不按的，每颗键按下去都回一下触感：远程画面本身有延迟，
        // 手指按下去到画面变化之间那一段全靠这一下确认「点到了」
        DockHaptic.tap()
        switch a {
        case .keyboard: actions.keyboard()
        case .sound: session.setAudio(!session.audioOn)
        case .mic: session.setMic(!session.micOn)
        case .avSync: session.setAvSync(!session.avSyncOn)
        case .fit: actions.fit()
        case .fitNow: session.fitViewport()
        case .adaptive:
            app.settings.adaptiveRes.toggle()
            session.pushAdaptive()
        case .hidpi:
            app.settings.hidpi.toggle()
            session.hidpiChanged()
        case .fill: actions.fill()
        case .unlock: session.askUnlock(nil)
        // 这几颗没有 Qhand 命令，只能替对方按一下它的系统组合键
        case .mission, .lock, .screenshot, .forceQuit:
            if let codes = a.keyCodes(os: session.os) { send(DockKey(codes: codes)) }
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
                    DockHaptic.tap()
                    commit(DockItem.defaults(os: session.os))
                } label: {
                    Text(L.t("dock_keys_reset"))
                        .scaledFont(size: 12, weight: .medium)
                        .foregroundStyle(Theme.sub)
                }
                .buttonStyle(.plain)
                // 右上角一个叉：不用再跑回 Dock 上找回那颗「＋」才能收起面板。
                // 外观跟功能面板导航栏那颗一致：30pt 圆 + 一层玻璃底（`.orbGlass` 同一个入口），
                // 按下走 Dock 的同一个按压样式（白色浮层 + 缩放 + 触感）
                Button {
                    DockHaptic.tap()
                    toggle(.keys)
                } label: {
                    Image(systemName: "xmark")
                        .scaledFont(size: 13, weight: .semibold)
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(DockPressStyle(radius: 15))
                .orbGlass(Circle())
                .accessibilityLabel(L.t("close"))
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
                    // 实时信息：帧率、延时，和功能键一样点一下加上
                    Text(L.t("dock_live_keys"))
                        .scaledFont(size: 11, weight: .semibold)
                        .foregroundStyle(Theme.faint)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(DockMetric.allCases) { m in metricChip(m) }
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

    /// 实时信息的格子：加着就亮，点一下加 / 再点一下拿掉
    private func metricChip(_ m: DockMetric) -> some View {
        let added = items.contains(.metric(m))
        return Button {
            toggleItem(.metric(m))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: m.icon)
                    .scaledFont(size: 12, weight: .semibold)
                Text(m.title)
                    .scaledFont(size: 12, weight: .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(added ? Theme.accentText : .white)
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(DockPressStyle(radius: 11))
        .accessibilityLabel(m.title)
    }

    private func actionChip(_ a: DockAction) -> some View {
        let added = items.contains(.action(a))
        let usable = isAvailable(a)
        return Button {
            guard usable else { return }
            toggleItem(.action(a))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: a.icon(os: session.os, soundOn: session.audioOn, micOn: session.micOn))
                    .scaledFont(size: 12, weight: .semibold)
                Text(a.title(os: session.os))
                    .scaledFont(size: 12, weight: .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(!usable ? Theme.faint : (added ? Theme.accentText : .white))
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(DockPressStyle(radius: 11))
        .accessibilityLabel(a.title(os: session.os))
    }

    private func keyChip(_ k: DockKey) -> some View {
        let added = items.contains(.key(k))
        return Button {
            toggleItem(.key(k))
        } label: {
            Text(k.label(os: session.os))
                .scaledFont(size: 14, weight: .semibold)
                .foregroundStyle(added ? Theme.accentText : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(DockPressStyle(radius: 11))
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

/// Dock 的按压触感：整排按钮（含键位面板里的小格子）共用一支轻触发生器
///
/// 常驻一支而不是每次现建：`UIImpactFeedbackGenerator` 现建要等 Taptic Engine 起来，
/// 第一次按常常没感觉；常驻这支在按下前 `prepare()`，下一次按就能立刻响（真机才响，模拟器无感）
enum DockHaptic {
    private static let light = UIImpactFeedbackGenerator(style: .light)

    /// 按钮按下去那一下：轻、短，只用来确认「点到了」
    static func tap() {
        light.prepare()
        light.impactOccurred(intensity: 0.75)
    }
}

/// Dock 里所有按钮的按压样式：**常态不铺矩形底**，指头压下去那一刻才浮出那一层白。
///
/// 以前每颗键都常驻一块半透明白的圆角方块，一整排看过去像一排格子（不是 Dock 该有的样子）。
/// 现在底色只跟「按没按下」走：按下 0.22 白 + 轻微缩小，松开立刻回到全透明。
/// 「已经开着」这种状态改用图标 / 文字颜色（`Theme.accentText`）表达，不再靠一层常驻的底
///
/// 触感也挂在这里：Dock 上的功能键、键位、右端面板按钮、键位面板里的候选格子全都走这一个
/// `ButtonStyle`，一处加上，整圈按钮一起有反馈
private struct DockPressStyle: ButtonStyle {
    /// 圆角：Dock 条上是 8，键位面板里的小格子是 11
    var radius: CGFloat = 8
    /// 按下那一下浮出的白：面板里的小格子面积小，压低一点不刺眼
    var pressedOpacity: Double = 0.22

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? pressedOpacity : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            // 按下那一刻震一下（抬起不震）：远程画面本身有延迟，这一下就是「点到了」的回执
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { DockHaptic.tap() }
            }
    }
}

// ───────────────────── 横屏左侧那条「只报数」的玻璃条 ─────────────────────

/// 横屏时画面左侧那条只显示状态的玻璃条：与右侧功能 Dock 同样厚 44、同样长、同样贴边，
/// 里面不放按钮，只放时间 / 电量 / 帧率 / 延时 —— 左右各一条，画面正好居中对称
///
/// 为什么要自己画：iPhone 横屏属「垂直紧凑」，UIKit 默认把状态栏藏掉，而且 iOS 13 之后
/// 连 `prefersStatusBarHidden = false` 都不认了（实测：加了覆盖、编译装机、转横屏，顶部照样空白）。
/// 所以横屏想看时间电量，只能自己摆一条出来。
///
/// 灵动岛在横屏会转到屏幕某一侧的中部（实测本体 36.7 × 88.7pt，距边 14pt、**垂直居中**）。
/// 所以条**固定从中间断开**成上下两条短的，断口按「灵动岛长度 + 两侧各 12pt 呼吸位」挖：
///
/// - 不管是左横屏还是右横屏，灵动岛都在侧边的垂直中段，这个断口一次就能躲开两个方向；
/// - 上下两段等长，左侧看上去就是对称的一对，跟右侧那条完整的功能 Dock 也不打架。
///
/// 不按 `interfaceOrientation` 判左右：横屏时安全区左右都是 62pt，系统不区分哪侧是灵动岛，
/// 方向枚举又极易反过来，与其赌一个方向，不如把中间常年空出来 —— 视觉一样，还不会压到。
struct SessionStatusRail: View {
    let session: RemoteSession
    /// 跟着 Dock 的宿主状态走：`dockOnLeft` 为真说明功能 Dock 在左边，那这条状态条就在右边
    @ObservedObject var host: DockHostState

    /// 状态条自己是不是贴在左边（= 功能 Dock 不在左边）
    private var onLeft: Bool { !host.dockOnLeft }

    /// 玻璃自身的内缩：长度方向两端跟 `SessionDock` 同一套口径（6pt），
    /// 厚度方向那道 leading 内缩由宿主布局补回来（见 `SessionController.layoutStatusRail`）
    static let glassInsetSide = SessionDock.glassInsetSide
    static let glassInsetEnd = SessionDock.glassInsetBottom

    /// 玻璃厚度 = 灵动岛（TrueDepth 相机区）的厚度 36.67pt
    ///
    /// 不再跟右侧功能 Dock 的 44 走：右边那条是功能条，装得下按钮就行；左边这条要跟灵动岛
    /// 排成同一列 —— 三颗药丸（上段 / 灵动岛 / 下段）同宽、同一条竖线、间距相等。
    ///
    /// 机型之间不一样：iPhone 18 Pro 的模拟器把灵动岛画成 88.7 × 36.7；iPhone Air 的模拟器画的是
    /// 125.33 × 36.67、距顶 20pt，跟 Apple 尺寸表（230 − 2 × 52.33 / 250 − 2 × 62.33 都是 125.34）一致。
    /// 这条按 iPhone Air 的口径来（420 × 912pt，相机区 125.34 宽、距边 20pt）
    static let glassThickness: CGFloat = 36.67
    /// 灵动岛离屏幕侧边的距离：iPhone Air 竖屏时相机区距顶 20pt（模拟器实测），转成横屏就是距侧边 20pt。
    /// 玻璃左沿也落在这条线上，与相机区左沿重合
    static let islandInset: CGFloat = 20

    /// 灵动岛本体长度 125.34pt（真机相机区；iPhone 18 Pro 的模拟器只画 88.7，按那个做会短一截）与两侧呼吸位
    ///
    /// 断口 = 本体长度 + 两侧各 12pt：这样「上段底 → 灵动岛顶」与「灵动岛底 → 下段顶」
    /// 都是 12pt，三颗药丸间距相同，且都落在屏幕的垂直中线上
    static let islandLength: CGFloat = 125.34
    static let islandGap: CGFloat = 12
    /// 断口总长
    static var breakLength: CGFloat { islandLength + 2 * islandGap }

    /// 两颗药丸在长度方向两端各退多少：上段的顶、下段的底一起往挖孔方向收，
    /// 不让药丸一直顶到屏幕上下边（断口和挖孔的 12pt 间距不变）
    static let railEndInset: CGFloat = 6

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private enum Item: String, CaseIterable, Identifiable {
        case clock, battery, fps, rtt
        var id: String { rawValue }
    }

    @State private var battery: Float = -1

    var body: some View {
        // 上下两段等长：VStack 把 `breakLength` 之外的位置平分给这两段
        VStack(spacing: Self.breakLength) {
            segment([.clock, .battery])
            segment([.fps, .rtt])
        }
        // 厚度方向往屏幕边收 `glassInsetSide`（贴哪边就收哪边），长度方向两端各 `glassInsetEnd`
        .padding(EdgeInsets(top: Self.glassInsetEnd + Self.railEndInset,
                            leading: onLeft ? Self.glassInsetSide : 0,
                            bottom: Self.glassInsetEnd + Self.railEndInset,
                            trailing: onLeft ? 0 : Self.glassInsetSide))
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            battery = UIDevice.current.batteryLevel
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            battery = UIDevice.current.batteryLevel
        }
    }

    /// 一段玻璃：里面若干格子竖着排，玻璃自己按 `Capsule` 画（跟 Dock 常态那颗一样）
    private func segment(_ items: [Item]) -> some View {
        VStack(spacing: 2) {
            ForEach(items) { item in
                cell(item)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .orbGlass(Capsule())
    }

    @ViewBuilder
    private func cell(_ item: Item) -> some View {
        switch item {
        case .clock:
            // 秒级刷新：分钟跳的时候不用重新 layout 整条，只有这一格自己变
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(Self.clock.string(from: ctx.date))
                    .scaledFont(size: 12, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 32)
                    .foregroundStyle(Theme.accentText)
            }
            .frame(minWidth: 30, minHeight: 28)
        case .battery:
            // 电量：跟帧率那几个格子同一套排法，大数字 + 小单位；模拟器读不到就报 "--"
            let level = battery >= 0 ? Int((battery * 100).rounded()) : nil
            let low = (level ?? 100) <= 20
            VStack(spacing: 2) {
                Text(level.map { "\($0)" } ?? "--")
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(low ? Theme.warn : Theme.accentText)
                Text("%")
                    .scaledFont(size: 10, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        case .fps:
            let fps = session.stats?.fps
            let low = (fps ?? 0) > 0 && (fps ?? 0) < 24
            VStack(spacing: 2) {
                Text(fps.map { "\(Int($0.rounded()))" } ?? "--")
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(low ? Theme.warn : Theme.accentText)
                Text("fps")
                    .scaledFont(size: 10, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        case .rtt:
            let rtt = session.stats?.rttMs
            let high = (rtt ?? 0) > 150
            VStack(spacing: 2) {
                Text(rtt.map { "\(Int($0.rounded()))" } ?? (session.stats == nil ? "--" : "—"))
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(high ? Theme.warn : Theme.accentText)
                Text("ms")
                    .scaledFont(size: 10, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        }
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
