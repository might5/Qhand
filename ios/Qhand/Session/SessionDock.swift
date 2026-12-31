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
    case keyboard, sound, mic, avSync, privacy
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
        // 防窥模式：对方屏幕全黑、只有这台看得到（开关式的，Dock 上会亮）
        case .privacy: return L.t("privacy_toggle")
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

    func icon(os: OsKind, soundOn: Bool = false, micOn: Bool = false, privacyOn: Bool = false) -> String {
        switch self {
        case .keyboard: return "keyboard"
        case .sound: return soundOn ? "speaker.wave.2" : "speaker.slash"
        case .mic: return micOn ? "mic" : "mic.slash"
        // 三端同一套语义（桌面端 IconEye/IconEyeSlash、Android Visibility/VisibilityOff）：
        // 眼睛 = 看得见（防窥关着），眼睛被划掉且实心 = 对方那块屏黑着（防窥开着）
        case .privacy: return privacyOn ? "eye.slash.fill" : "eye"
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
    /// 点了一颗快捷键之后要弹的那条提示（文案 + 那颗格子在 Dock 里的位置）。
    /// Dock 自己的宿主视图只有 Dock 那么大，气泡画在里面会被裁掉，所以交给控制器画在画面这一层
    var onTip: ((String, CGRect) -> Void)?
    /// 开发用（`-QhandDockTipTest 1`）：自动化里点不到 Dock 上的按钮，
    /// 让 Dock 自己报一条提示出来，用来核对气泡的样子、离按钮的距离、以及按钮挪位之后跟不跟得上
    @Published var demoTip = false
    /// 开发用（`-QhandDockTipStep <n>`）：只报第 n 条，用来按固定时刻截图核对某一条文案
    @Published var demoStep: Int?
}

/// 点完一颗快捷按钮之后那条提示的公共参数（Dock 报位置、控制器画在画面层，两边要对齐口径）
enum DockTip {
    /// 气泡离按钮的距离：手指点完还压在按钮周围一圈，贴太近字就被指尖挡了
    static let gap: CGFloat = 36
    /// 停留多久再淡掉
    static let seconds: TimeInterval = 2.0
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
    /// 拖动排序跨过一格的距离：格子 + 间距（横竖两个方向都是这么大）
    static let reorderStep: CGFloat = cell + stripGap
    /// 松手时位移不到这么多，就当「长按了但没动」——那还是进键位面板
    static let reorderSlop: CGFloat = 10
    /// 键位区里两颗按钮之间的间距：原来是 4，44 高的条里挤得指头容易点错隔壁那颗；
    /// 先拉到 6，再拉到 8 —— 键位区本来就能滑动，放宽的代价只是多滑一点，
    /// 换来的是指头不会在隔壁那颗上落下（角上那颗「＋」跟着一起放宽）
    static let stripGap: CGFloat = 8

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

    // 拖动排序：长按 0.45 秒之后手指一动就是「换位置」，长按之后直接抬手还是进键位面板
    /// 正在被拖的那一颗（nil = 没在拖）：用来把它放大、抬到其它格子上面
    @State private var dragItem: DockItem?
    /// 起拖那一刻它排第几位：目标位置一律按「起点 + 位移跨了几格」算，中途数组一直在变也不会跑偏
    @State private var dragFrom = 0
    /// 长按成立之后，同一次抬手不许再被当成一次点击 —— 否则开面板的同时又把键发给对方了
    @State private var suppressTap = false
    /// 这一次长按之后有没有真的拖开过：拖出去又拖回原位也算在排序，不算「只想开面板」
    @State private var dragMovedFar = false

    /// 每颗格子在 Dock 里的位置：点完之后气泡要贴着它浮出来
    @State private var cellFrames: [String: CGRect] = [:]
    /// 正在跟着的那颗：Dock 可以滚、可以拖着换位，按钮挪了气泡要跟着挪
    @State private var tipItem: String?
    /// 跟着的那颗的文案：滚动时只更新位置，文案照旧
    @State private var tipShownText = ""

    /// 一颗格子在 Dock 里的位置（气泡的锚点）
    private static let tipSpace = "qhand.dock.tip"

    /// 不在 `items` 里、但也要报气泡的一颗：键位区末尾的「+」
    private static let inlineTipID = "dock.plus"

    private var vertical: Bool { host.vertical }

    /// 玻璃四边的留白。横屏贴左时不铺 trailing 那 6pt、改铺 leading，玻璃仍然紧贴屏幕那一边。
    /// 单独拆出来是因为内联的三元嵌套会让 Swift 类型检查超时（CI 上直接报 unable to type-check）。
    private var glassPadding: EdgeInsets {
        if vertical {
            return host.dockOnLeft
                ? EdgeInsets(top: Self.glassInsetSide, leading: Self.glassInsetBottom,
                             bottom: Self.glassInsetSide, trailing: 0)
                : EdgeInsets(top: Self.glassInsetSide, leading: 0,
                             bottom: Self.glassInsetSide, trailing: Self.glassInsetBottom)
        }
        return EdgeInsets(top: 0, leading: Self.glassInsetSide,
                          bottom: Self.glassInsetBottom, trailing: Self.glassInsetSide)
    }

    var body: some View {
        glassView
            // 横屏贴左时不铺 trailing 那 6pt、改铺 leading：玻璃仍然紧贴屏幕那一边
            .padding(glassPadding)
            .onAppear(perform: onAppearAction)
            .onChange(of: session.os, osChanged)
            .onChange(of: panel, panelChanged)
            // 这排格子会滚、也能拖着换位：按钮挪了，正显示着的那条提示跟着挪
            .onChange(of: cellFrames, framesChanged)
            .onChange(of: host.demoTip, demoTipChanged)
            .onChange(of: host.demoStep, demoStepChanged)
            // 功能面板开了：键位面板先收起来（两块面板不叠在同一个位置上）
            .onChange(of: host.featureOpen, featureOpenChanged)
            // 格子的位置按这套命名坐标量，量出来交给控制器去画气泡
            .coordinateSpace(name: Self.tipSpace)
    }

    /// 玻璃分两种：常态是**胶囊**（圆角取半高，就是底部那颗浮着的药丸），
    /// 键位面板展开时换成圆角矩形 —— 那时玻璃长高一截，Capsule 的半径会跟着变成
    /// 半宽，整块被裁成椭圆，面板边上会缺一块。
    /// 分支单独抽出来、观察器一律用具名方法引用，是为了压住 body 的类型推断量：
    /// CI 的 arm64 设备构建会直接报 `unable to type-check this expression in reasonable time`。
    @ViewBuilder private var glassView: some View {
        if panel == .keys {
            content.orbGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            content.orbGlass(Capsule())
        }
    }

    // MARK: 观察器（签名写在这里，body 里只引用名字）

    private func onAppearAction() {
        syncItems()
        if panel == .keys { onPanel(true) }
    }

    private func osChanged(_ old: OsKind, _ new: OsKind) { syncItems() }

    private func panelChanged(_ old: Panel, _ new: Panel) { onPanel(new == .keys) }

    private func framesChanged(_ old: [String: CGRect], _ new: [String: CGRect]) { followTipIfNeeded(new) }

    private func demoTipChanged(_ old: Bool, _ new: Bool) { if new { runDemoLoop(0) } }

    private func demoStepChanged(_ old: Int?, _ new: Int?) { if let s = new { runDemoTip(s) } }

    private func featureOpenChanged(_ old: Bool, _ new: Bool) {
        // 功能面板开了：键位面板先收起来（两块面板不叠在同一个位置上）
        if new, panel != .none { panel = .none }
    }

    // MARK: 功能提示

    /// 点完一颗按钮报一条提示：位置交给控制器（气泡画在画面那一层，Dock 自己这块宿主装不下）
    ///
    /// 记下是哪一颗：这排格子会滚、还能长按拖着换位，按钮一挪气泡得跟着走，
    /// 不能只在按下去那一刻算一次坐标
    private func showTip(_ text: String, of item: String) {
        tipItem = item
        tipShownText = text
        guard let f = cellFrames[item] else { return }
        host.onTip?(text, f)
        DispatchQueue.main.asyncAfter(deadline: .now() + DockTip.seconds) {
            if tipItem == item { tipItem = nil }
        }
    }

    /// 开发用：把 Dock 上会报气泡的那几颗轮流报一遍
    ///
    /// 一条显示 2 秒、隔 2.6 秒换下一条（中间空出 0.6 秒，一眼能看出是新的一条）。
    /// 走的就是真实点击那条路：同样的 `showTip`、同样的格子坐标，只是没人真的按。
    /// 键盘那颗本来就不报，演示里也跳过
    private func runDemoLoop(_ step: Int) {
        // 一共有几条要看 Dock 上实际有几颗动作键（用户可能自己增减过）
        guard step < demoActions.count else { return }
        runDemoTip(step)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { runDemoLoop(step + 1) }
    }

    private var demoActions: [DockAction] {
        items.compactMap { $0.action }.filter { $0 != .keyboard }
    }

    private func runDemoTip(_ step: Int) {
        let actions = demoActions
        guard step < actions.count else { return }
        let a = actions[step]
        showTip(tipText(a, target: targetOn(a)), of: DockItem.action(a).id)
    }

    /// 按钮位置变了（滚动 / 拖动排序 / 转屏后重排）：气泡跟着挪，文案不变
    private func followTipIfNeeded(_ frames: [String: CGRect]) {
        guard let item = tipItem, let f = frames[item] else { return }
        host.onTip?(tipShownText, f)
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
        // 拖着格子换位时这排不许同时滚（两边一起动，手指位置和格子位置就对不上了）
        .scrollDisabled(dragItem != nil)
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
        ForEach(items) { item in
            itemButton(item)
                // 正在被拖的那一颗微微放大、抬到最上层：一排格子长得差不多，没个标记看不出在拖谁
                .scaleEffect(dragItem == item ? 1.14 : 1)
                .zIndex(dragItem == item ? 2 : 0)
                .simultaneousGesture(reorderGesture(item))
                .animation(.easeOut(duration: 0.14), value: dragItem == item)
                // 记下这颗在哪：点完之后气泡要贴着它浮出来
                .background {
                    GeometryReader { g in
                        let f = g.frame(in: .named(Self.tipSpace))
                        Color.clear
                            .onAppear { cellFrames[item.id] = f }
                            .onChange(of: f) { _, nv in cellFrames[item.id] = nv }
                    }
                }
        }
        inlinePlus
    }

    /// Dock 上一颗格子的手势：轻点照旧交给它自己的 Button（做它该做的事），
    /// **长按之后拖动 = 换位置**，长按之后直接抬手 = 打开键位面板（和以前一样）。
    ///
    /// 为什么是「长按 + 拖」而不是直接拖：这排格子外面是 ScrollView，直接拖会被滚动抢走；
    /// 长按成立之后手势才归这里。跨过一整格才换一位，换位时其余格子跟着让位
    private func reorderGesture(_ item: DockItem) -> some Gesture {
        LongPressGesture(minimumDuration: 0.45)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case let .second(true, dragValue) = value, let drag = dragValue else { return }
                if dragItem == nil {
                    dragItem = item
                    dragFrom = items.firstIndex(of: item) ?? 0
                    suppressTap = true
                    dragMovedFar = false
                    DockHaptic.tap()
                }
                let moved = vertical ? drag.translation.height : drag.translation.width
                if abs(moved) >= Self.reorderSlop { dragMovedFar = true }
                let steps = Int((moved / Self.reorderStep).rounded())
                let target = max(0, min(items.count - 1, dragFrom + steps))
                guard let current = items.firstIndex(of: item), current != target else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    items.move(fromOffsets: IndexSet(integer: current),
                               toOffset: target > current ? target + 1 : target)
                }
                // 每跨一格就写回一次：拖到一半手指被系统打断（比如同时来了个系统手势）时，
                // 已经换过的顺序也已经落盘，不会出现「屏幕上换了、退出又弹回去」
                DockStore.save(items)
            }
            .onEnded { value in
                // 长按成立、但一次也没拖开 → 还是「长按进键位面板」那条老路
                if case .second(true, .some) = value, dragMovedFar {
                    // 拖到位置了：写回偏好，下次进来还是这个顺序
                    DockStore.save(items)
                    DockHaptic.tap()
                    dragMovedFar = false
                } else {
                    // 长按了没动：进键位面板（加 / 拿掉哪颗）
                    toggle(.keys)
                }
                dragItem = nil
                // 这次抬手已经用掉了：稍等再放开点击，免得更外一层 Button 把它当成一次点击又执行一遍
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { suppressTap = false }
            }
    }

    /// 键位区最后那一颗「+」：外观和键位同一套尺寸，点开 / 收起键位面板
    private var inlinePlus: some View {
        Button {
            let text = L.t(panel == .keys ? "dock_tip_keys_close" : "dock_tip_keys_open")
            toggle(.keys)
            showTip(text, of: Self.inlineTipID)
        } label: {
            Image(systemName: "plus")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(panel == .keys ? Theme.accentText : .white)
                .frame(minWidth: Self.cell, minHeight: Self.cell)
        }
        .buttonStyle(DockPressStyle())
        .background {
            GeometryReader { g in
                let f = g.frame(in: .named(Self.tipSpace))
                Color.clear
                    .onAppear { cellFrames[Self.inlineTipID] = f }
                    .onChange(of: f) { _, nv in cellFrames[Self.inlineTipID] = nv }
            }
        }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.title) \(fps.map { "\(Int($0.rounded()))" } ?? "--") fps "
                            + (rtt.map { "\(Int($0.rounded())) ms" } ?? ""))
    }

    /// 开关类这一次按下去会落到哪个状态：true = 会打开、false = 会关掉。
    /// 不是开关的返回 nil（气泡只报动作名，不带开 / 关）
    private func targetOn(_ a: DockAction) -> Bool? {
        switch a {
        case .sound: return !session.audioOn
        case .mic: return !session.micOn
        case .avSync: return !session.avSyncOn
        case .privacy: return !(session.privacyState?.active ?? false)
        case .adaptive: return !app.settings.adaptiveRes
        case .hidpi: return !app.settings.hidpi
        case .fill: return !session.fillWindows
        default: return nil
        }
    }

    /// 气泡文案：报的是**按下去会发生什么**（动作），不是现在是什么状态
    ///
    /// 开关类：现在开着，按下去就是关 —— 报「关闭声音」；现在关着，报「打开声音」。
    /// 一次性动作（旋转、截屏、调度中心…）只有名字的地方补成动作短语（「打开键盘」「切换显示器」），
    /// 免得一颗名词按钮点完只弹两个字的标题，看不出是按了会有事还是已经那样了
    private func tipText(_ a: DockAction, target: Bool?) -> String {
        let name = a.title(os: session.os)
        if let on = target {
            // 防窥要对方换好显示器才生效，中间那几秒报「正在打开」，别一按就说打开了
            if a == .privacy, on { return L.t("dock_tip_opening", name) }
            return L.t(on ? "dock_tip_open" : "dock_tip_close", name)
        }
        switch a {
        case .mission:
            return session.os == .mac ? L.t("dock_tip_mission_mac") : L.t("dock_tip_mission_win")
        case .forceQuit:
            return session.os == .mac ? L.t("dock_tip_forcequit_mac") : L.t("dock_tip_forcequit_win")
        case .display: return L.t("dock_tip_display")
        case .unlock: return L.t("dock_tip_unlock")
        case .fit: return L.t("dock_tip_fit")
        // 截屏、锁屏、旋转画面、发送文件、重建画面、回到首页这些标题本身就是动作，直接用
        default: return name
        }
    }

    /// 功能键：图标一颗，按下就做（长按进自定义）
    ///
    /// 对方系统没有这颗键该做的事（旋转、多屏、麦克风、解锁……）时就地变暗、点了不做事：
    /// 留着比藏起来好——换一台被控端时这一排不会整排重排，长按照旧能进来把它拿掉。
    /// 变暗用的是键位面板里同一档 `Theme.faint`，两处看起来是一套
    private func actionButton(_ a: DockAction) -> some View {
        let on = isActive(a)
        let usable = isAvailable(a)
        let ordinal = a == .display ? displayOrdinal : nil
        return Button {
            guard usable, !suppressTap else { return }
            // 目标状态要在按下去**之前**算：麦克风、防窥这类要等对方回话才真的变，
            // 点完回头读状态会读到旧值，气泡就把「正在开」报成「已关」
            let target = targetOn(a)
            perform(a)
            // 键盘叫出来、功能面板弹出来本身就是反馈，不再往上贴一条气泡
            guard a != .keyboard else { return }
            showTip(tipText(a, target: target), of: DockItem.action(a).id)
        } label: {
            // 「显示器」那颗右边跟一个序号：远程有多块屏时，一眼看得出现在看的是第几块
            HStack(spacing: 1) {
                Image(systemName: a.icon(os: session.os, soundOn: session.audioOn, micOn: session.micOn,
                                         privacyOn: session.privacyState?.active ?? false))
                    .scaledFont(size: ordinal == nil ? 19 : 15, weight: .semibold)
                if let n = ordinal {
                    Text("\(n)")
                        .scaledFont(size: 10, weight: .heavy)
                        .monospacedDigit()
                }
            }
                .foregroundStyle(!usable ? Theme.faint : (on ? Theme.accentText : .white))
                .frame(minWidth: Self.cell, minHeight: Self.cell)
        }
        .buttonStyle(DockPressStyle())
        .accessibilityLabel(a.title(os: session.os))
    }

    private func keyButton(_ k: DockKey) -> some View {
        // 键位也走 Button：底色统一交给 `DockPressStyle`，常态一律不铺，按下去才浮一层
        // 只读会话里这些键一颗也发不出去：整排一起暗下来，别让人以为按了会有反应
        let usable = !session.viewOnly
        return Button {
            guard usable, !suppressTap else { return }
            send(k)
            showTip(k.label(os: session.os), of: DockItem.key(k).id)
        } label: {
            Text(k.label(os: session.os))
                .scaledFont(size: 13, weight: .semibold)
                .foregroundStyle(usable ? .white : Theme.faint)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 6)
                .frame(minWidth: Self.cell, minHeight: Self.cell)
                .overlay(alignment: .bottom) {
                    if k.codes.count > 1 { Capsule().fill(.white.opacity(0.5)).frame(width: 12, height: 2).padding(.bottom, 4) }
                }
        }
        .buttonStyle(DockPressStyle())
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
            actions.feature(!on)
        } label: {
            Image(systemName: "circle.grid.2x2")
                .scaledFont(size: 19, weight: .semibold)
                .foregroundStyle(on ? Theme.accentText : .white)
                .frame(width: Self.cell, height: Self.cell)
        }
        .buttonStyle(DockPressStyle(circle: true, active: host.featureOpen))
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
        // 只读会话（对方是手机 / 平板，只让看）里键盘弹出来也发不出去，跟不支持一样暗着
        case .keyboard: return !session.viewOnly
        // 防窥要对方能开（装齐了驱动 / 允许了辅助功能、设置也没关）
        case .privacy: return (session.privacyState?.usable ?? false) && !session.viewOnly
        case .mic: return session.micState != nil && !session.viewOnly
        case .unlock: return session.unlockable && !session.viewOnly
        default: return true
        }
    }

    /// 现在看的是第几块屏（1 起）：只有一块屏时不标，多屏才在「显示器」那颗上带序号
    private var displayOrdinal: Int? {
        guard session.displays.count > 1,
              let i = session.displays.firstIndex(where: { $0.index == session.currentDisplay }) else { return nil }
        return i + 1
    }

    /// 功能键的「亮着」状态：声音 / 麦克风 / 同步 / 自适应 / 补屏 / 铺满这类开关类的才有
    private func isActive(_ a: DockAction) -> Bool {
        switch a {
        case .sound: return session.audioOn
        case .mic: return session.micOn
        case .avSync: return session.avSyncOn
        case .privacy: return session.privacyState?.active ?? false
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
        case .privacy: session.setPrivacy(!(session.privacyState?.active ?? false))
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
                    // 恢复默认从标题栏挪到最底部：原来紧贴右上角那颗叉，手指收起面板时容易连着点到。
                    // 现在要滑到底才够得着，中间隔一条细线，按下去才浮一层白（不加常驻底）
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Theme.faint.opacity(0.25))
                            .frame(height: 1)
                        Button {
                            commit(DockItem.defaults(os: session.os))
                        } label: {
                            Text(L.t("dock_keys_reset"))
                                .scaledFont(size: 12, weight: .medium)
                                .foregroundStyle(Theme.sub)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(DockPressStyle(radius: 11))
                        .accessibilityLabel(L.t("dock_keys_reset"))
                    }
                    .padding(.top, 6)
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
                Image(systemName: a.icon(os: session.os, soundOn: session.audioOn, micOn: session.micOn,
                                         privacyOn: session.privacyState?.active ?? false))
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
    /// 底色画成圆形（右端那颗功能按钮用）而不是圆角方块
    var circle = false
    /// 常显底：功能面板正展开着，入口那颗按钮一直亮着圆底，收起来才消失
    var active = false
    /// 常显底的浓度：常态不该比按下去那一下更亮，所以压一档
    var activeOpacity: Double = 0.16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                let a = configuration.isPressed ? pressedOpacity : (active ? activeOpacity : 0)
                if circle {
                    Circle().fill(Color.white.opacity(a))
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.white.opacity(a))
                }
            }
            .contentShape(circle ? AnyShape(Circle())
                                 : AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)))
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

    /// 往返延迟超过这个数就算差：信号图标转成警示形状，延迟数字也转告警色。
    /// 与 `fps` 低到 24 以下变告警是同一套「先扫一眼就能看出不对」的口径
    static let rttBadMs: Double = 150

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private enum Item: String, CaseIterable, Identifiable {
        case signal, clock, battery, fps, rtt, bitrate
        var id: String { rawValue }
    }

    @State private var battery: Float = -1

    var body: some View {
        // 上下两段等长：VStack 把 `breakLength` 之外的位置平分给这两段
        VStack(spacing: Self.breakLength) {
            segment([.signal, .clock, .battery])
            segment([.fps, .rtt, .bitrate])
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
        // 组间距 8，配合格内「数字 → 单位」只留 1pt：一段排三组时，靠间距差把
        // 「31 + fps」「2 + ms」「2.0 + Mbps」读成三组，而不是六行并列的六个条目
        VStack(spacing: 8) {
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
        case .signal:
            // 连接质量：一格信号图标，按对方回报的往返延迟分档
            //
            // 用图标形状而不是只靠颜色：颜色在玻璃上对比度有限，扫一眼先看形状更实在。
            // 没收到过 stats（刚连上那一下）画淡的 `wifi`，不画斜线 —— 斜线代表断，观感上会误判成掉线
            let rtt = session.stats?.rttMs
            let bad = (rtt ?? 0) > Self.rttBadMs
            Image(systemName: bad ? "wifi.exclamationmark" : "wifi")
                .scaledFont(size: 14, weight: .semibold)
                .frame(minWidth: 30, minHeight: 28)
                .foregroundStyle(session.stats == nil ? Theme.faint : (bad ? Theme.warn : Theme.accentText))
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
            // 组内 -2（字体行高自带留白，归零看着仍空 4pt）
            VStack(spacing: -2) {
                Text(level.map { "\($0)" } ?? "--")
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(low ? Theme.warn : Theme.accentText)
                Text("%")
                    .scaledFont(size: 13, weight: .semibold)
                    .foregroundStyle(Theme.accentText.opacity(0.75))
            }
            .frame(minWidth: 30, minHeight: 28)
        case .fps:
            let fps = session.stats?.fps
            let low = (fps ?? 0) > 0 && (fps ?? 0) < 24
            VStack(spacing: -2) {
                Text(fps.map { "\(Int($0.rounded()))" } ?? "--")
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(low ? Theme.warn : Theme.accentText)
                Text("fps")
                    .scaledFont(size: 12, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        case .rtt:
            let rtt = session.stats?.rttMs
            let high = (rtt ?? 0) > Self.rttBadMs
            VStack(spacing: -2) {
                Text(rtt.map { "\(Int($0.rounded()))" } ?? (session.stats == nil ? "--" : "—"))
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(high ? Theme.warn : Theme.accentText)
                Text("ms")
                    .scaledFont(size: 12, weight: .medium)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        case .bitrate:
            // 码率：被控端实际发出来的流量，跟画质档位写的是两回事（档位是上限，这里是实测）
            //
            // 超过 1000 kbps 换成 Mbps 一位小数：四位数挤在 26pt 宽里会缩到看不清。
            // 单位那行用 10pt 而不是 12pt —— `Mbps` 四个字母在 12pt 下会顶出药丸宽度
            let shown = Self.bitrateText(session.stats?.kbps)
            VStack(spacing: -2) {
                Text(shown.value)
                    .scaledFont(size: 13, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 26)
                    .foregroundStyle(Theme.accentText)
                Text(shown.unit)
                    .scaledFont(size: 10, weight: .medium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 30)
                    .foregroundStyle(Theme.accentText.opacity(0.65))
            }
            .frame(minWidth: 30, minHeight: 28)
        }
    }

    /// 码率文案：≥ 1000 kbps 换成 Mbps（一位小数，省得四位数缩到看不清），否则按 kbps 整数报
    private static func bitrateText(_ kbps: Double?) -> (value: String, unit: String) {
        guard let kbps, kbps > 0 else { return ("--", "kbps") }
        if kbps >= 1000 { return (String(format: "%.1f", kbps / 1000), "Mbps") }
        return ("\(Int(kbps.rounded()))", "kbps")
    }
}

/// Dock 的外壳容器：只把 Dock 自己那层玻璃的触摸留给 Dock，玻璃之外的透明边角放给画面
///
/// 面板改成浮在画面上之后，容器比 Dock 条高出一大块。容器若是普通 `UIView`，
/// `hitTest` 会把整块（连透明边角）都判给它自己，画面下部就点不动了 —— 同 `GameLayerView`。
/// Dock 按钮点完之后弹的那条小提示
///
/// 由控制器挂在**画面那一层**：Dock 的宿主视图只有 Dock 那么大，气泡画在 Dock 自己身上会被裁掉。
/// 只负责长相，位置与淡出都在控制器里按格子坐标算
struct DockTipBubble: View {
    let text: String

    var body: some View {
        // 样式照会话页那条 toast 抄：白字 + 共享玻璃胶囊。自己调一层黑色半透明跟顶部提示条、
        // 状态条、功能面板都不是一套，看着像别处贴来的
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .orbGlass(Capsule())
    }
}

final class DockPassView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}
