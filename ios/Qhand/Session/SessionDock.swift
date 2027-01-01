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
        // 音画同步：圆框套波形 = 音频回路本身。跟声音用的 speaker.wave.2（喇叭 + 声波）区分开，
        // 圆框这一层让它在 20pt 下不会跟音量键读成同一颗
        case .avSync: return "waveform.circle"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .fitNow: return "rectangle.arrowtriangle.2.inward"
        case .adaptive: return "rectangle.inset.filled"
        // 高分辨率补屏：3×2 像素格 = 一块屏里像素更密。
        // 不要换回 sparkles —— 那颗读起来是「优化 / 美化」，看不出跟分辨率有关
        case .hidpi: return "rectangle.grid.3x2"
        // 窗口满屏：虚线框里的双向斜箭头 = 把窗口撑满那块屏
        case .fill: return "square.resize"
        case .mission: return "rectangle.3.group"
        case .lock: return "lock"
        case .screenshot: return "camera.viewfinder"
        case .forceQuit: return os == .mac ? "xmark.octagon" : "gauge"
        case .unlock: return "lock.open"
        case .rotate: return "rectangle.landscape.rotate"
        case .display: return "display"
        case .files: return "doc.badge.arrow.up"
        // 重建画面：逆时针返回箭头 = 重新采一次画面。
        // 单向逆时针与「刷新」用的顺时针 arrow.clockwise 区分开，避免读成刷新界面/重连
        case .rebuild: return "arrow.counterclockwise"
        case .minimize: return "house"
        }
    }

    /// 自绘矢量图标（Assets.xcassets 里的 imageset 名）；返回 nil 的动作走系统符号 `icon(...)`
    ///
    /// 三颗自绘图形（音画同步 / 重建画面 / 高分辨率补屏）已经**停用**，一律返回 nil，
    /// 图标回落 `icon(...)` 的系统符号：`waveform.circle`、`arrow.counterclockwise`、
    /// `rectangle.grid.3x2`。对应的 imageset 仍留在 Assets.xcassets 里（没有删），要恢复只把下面三行注释放开
    var assetIcon: String? {
        switch self {
        // case .avSync: return "DockAVSync"
        // case .rebuild: return "DockRebuild"
        // case .hidpi: return "DockHiDPI"
        default: return nil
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

/// 功能键的图标：有自绘矢量就用它，没有就退回系统符号（两条路都当模板图着色）
///
/// Dock 条和键位面板（`OrbToolbar` 里那一行行的 `Label`）共用这一个视图，
/// 免得以后换图形要改两处、或者两处画得不一样
struct DockActionIcon: View {
    let action: DockAction
    let os: OsKind
    var soundOn = false
    var micOn = false
    var privacyOn = false

    var body: some View {
        if let name = action.assetIcon {
            // 描边图形放在 24 的格子里，缩到 20 后笔画粗细与旁边系统符号接近
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: action.icon(os: os, soundOn: soundOn, micOn: micOn, privacyOn: privacyOn))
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
    /// 功能面板的快捷键页改过 Dock 列表就 +1：Dock 据此重读偏好，条上的按钮立刻跟上
    @Published var reloadToken = 0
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
    /// 打开功能面板并直达快捷键页：原来 Dock 上单独那块键位面板只剩这一条入口
    var dockKeys: () -> Void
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
/// 4. **快捷键并进功能面板**：Dock 上不再单独翻一块键位面板，「＋」与长按不动都直接开
///    功能面板的快捷键页（`OrbToolbar` 的二级页）；Dock 条厚度不随任何面板变化。
struct SessionDock: View {
    let app: AppModel
    let session: RemoteSession
    let actions: DockActions
    @ObservedObject var host: DockHostState

    /// Dock 条的厚度（竖屏是高度、横屏是宽度）：画面让出的就是这么多
    ///
    /// 与首页右上那颗系统「已连接」按钮同高（实测 43.5pt）：里面按 3 + 38 + 3 分，
    /// 格子在 38 那条里 32 见方 —— 条越薄，画面能吃的高度越多
    static let barHeight: CGFloat = 44
    /// 功能面板上沿离屏幕上边（安全区顶）至少留这么多：竖屏面板按横屏宽高比加高后，
    /// 别让它一路顶到屏幕顶上，上面还要留出画面
    static let panelTopGap: CGFloat = 8
    /// Dock 里每一格的边长（功能键 / 键名 / 实时信息 / 右端面板按钮共用这一个口径）
    ///
    /// 从 28 放大到 32：Dock 压薄到 44 之后图标显小，但条厚不能再加（画面让位跟着变多），
    /// 只能把条内那圈内边距压到 3、格子吃到 32 —— 这已是 44 条里的极限
    static let cell: CGFloat = 32
    /// 长按多久才算「要排序」，而不是想滚一排或者想点一下
    ///
    /// 0.45 → 0.7 → 1.0：手指在 Dock 上稍微停一下就成立，紧接着一动就变成换位置，
    /// 想滑这排反而滑不动。一秒之后才认「要排序」，滑动一定先赢；
    /// 到点那一下有震动告诉手指「现在可以拖了」（见 `reorderGesture`）
    static let reorderHold: TimeInterval = 1.0
    /// 拖动排序跨过一格的距离：格子 + 间距（横竖两个方向都是这么大）
    static let reorderStep: CGFloat = cell + stripGap
    /// 松手时位移不到这么多，就当「长按了但没动」——那还是进键位面板
    static let reorderSlop: CGFloat = 10
    /// 抬手之后惯性滑行多久：按系统给的落点滑过去，收尾用减速曲线，手感接近原生滚动
    static let glideDuration: TimeInterval = 0.42
    /// 键位区里两颗按钮之间的间距：4 → 6 → 8 → 12 → 14
    ///
    /// 条里那圈格子挨得太近，手指在 Dock 上一滑，十有八九先蹭到隔壁那颗。
    /// 键位区本来就能滑，放宽的代价只是多滑一点，换来的是「想滑就滑、想点就点」不互相误伤
    /// （角上那颗「＋」跟着一起放宽；`reorderStep` 由它算，拖动换位的门槛自动同步）
    static let stripGap: CGFloat = 14

    /// 功能面板的高度：232 只够原来两段格子；多了「实时信息」那段，放到 292
    /// （原来 Dock 上那块键位面板的尺寸，现在这块报给功能面板用）
    static let panelHeight: CGFloat = 292
    /// 功能面板的宽度（横屏时它贴在 Dock 条靠画面那一侧）
    static let panelWidth: CGFloat = 320
    /// 功能面板与 Dock 条之间那道 9pt 缝，露出来的是画面
    static let panelGap: CGFloat = 9
    /// 玻璃贴不到宿主容器的边缘：`body` 上那道 `.padding` 的内缩量（竖屏左右 12、底 6；横屏上下 12、右 6）。
    ///
    /// 宿主布局（`SessionController.layoutDock`）必须把它补回来 —— 否则容器算出来的 21pt 是**容器**的边界，
    /// 玻璃还往里缩 12pt / 6pt，画面上看到的胶囊就比首页标签栏窄一圈、还高 6pt（这就是「对不齐」的原因）
    static let glassInsetSide: CGFloat = 12
    static let glassInsetBottom: CGFloat = 6

    @State private var items: [DockItem] = []
    /// 上次按被控端系统生成默认项时的系统：换了系统（连了另一台）才重排默认项
    @State private var syncedOs: OsKind = .unknown

    // 拖动排序：长按 `reorderHold` 之后手指一动就是「换位置」，长按之后直接抬手还是进键位面板
    /// 正在被拖的那一颗（nil = 没在拖）：用来把它放大、抬到其它格子上面
    @State private var dragItem: DockItem?
    /// 拖动排序的手势正按在手上。用 `@GestureState` 而不是跟着 `dragItem` 走：手指抬起、
    /// 手势被外面的滚动抢走时它自己会复位，`scrollDisabled` 不会因为一次没收尾的拖动
    /// 一直卡在「这排不许滚」——以前滑不动就是这个原因
    @GestureState private var reordering = false
    /// 起拖那一刻它排第几位：目标位置一律按「起点 + 位移跨了几格」算，中途数组一直在变也不会跑偏
    @State private var dragFrom = 0
    /// 手指现在把这一颗拖到第几位（松手才真的落位）
    ///
    /// 拖动途中**不改 `items`**：以前是每跨一格就 `items.move` 一次，格子一换位，
    /// 挂在格子上的这根手势会被 SwiftUI 重新挂到新的位置、接着就断了 ——
    /// 用户摸到的就是「拖两三格就拖不动、得松手重来」。现在顺序只在松手那一刻动一次，
    /// 手势所在的那颗一直待在原地，手指不松就能一直拖到第一个或最后一个
    @State private var dragTarget = 0
    /// 手指相对按下点的位移（正数 = 往排面的后面拖）：只有被拖那一颗跟着手指走
    @State private var dragShift: CGFloat = 0
    /// 起拖那一刻滚到哪了：拖动到看不见的格子时条会自己滚，被拖那颗的视觉位移要扣掉滚动的量，
    /// 否则一滚它就飞出手指下面
    @State private var dragScrollBase: CGFloat = 0
    /// 长按成立之后，同一次抬手不许再被当成一次点击 —— 否则开面板的同时又把键发给对方了
    @State private var suppressTap = false
    /// 到这一刻之前都不算点击：滑动中途、以及抬手之后的惯性滑行里，抬手一律不算点它
    ///
    /// 手指是从格子上滑过去的，不是要去按它；少了这一道，一路滑到底之后
    /// 起点那颗会自己再执行一遍动作（滑过声音键，声音就跟着关了）。
    /// 用截止时刻而不是布尔：万一手势被系统打断、`onEnded` 没来，这个值也会自己过期，
    /// 不会把整排按钮永久锁死
    @State private var scrollBlockedUntil = Date.distantPast
    /// 上一次震过的那一档：滚轮式反馈只在跨档时响一下，停在一格中间不再连响
    @State private var lastNotch = 0
    /// 手指正顶在某一头（越界拉着）：只在这一刻震一下，一直顶着不再连响
    @State private var hittingEdge = false

    /// 这期间抬手不算点击
    private var recentlyScrolled: Bool { Date() < scrollBlockedUntil }

    /// 滚轮的一档有多长：正好一格 + 一道缝，滑过一格震一下
    private static var tickStep: CGFloat { cell + stripGap }
    /// 这一次长按之后有没有真的拖开过：拖出去又拖回原位也算在排序，不算「只想开面板」
    @State private var dragMovedFar = false

    /// 每颗格子在 Dock 里的位置：点完之后气泡要贴着它浮出来
    @State private var cellFrames: [String: CGRect] = [:]
    /// 这一排现在滚到哪了（正数 = 往前滚了多少）：自己画的滚动，不再用 `ScrollView`
    @State private var scrollOffset: CGFloat = 0
    /// 排面总长（横屏量宽、竖屏量高）：量出来才知道能滚多远
    @State private var contentLength: CGFloat = 0
    /// 眼睛看得见的那一段长度
    @State private var viewportLength: CGFloat = 0
    /// 这一次拖动的起点位移：手指落下那一刻的 `scrollOffset`
    @State private var scrollBase: CGFloat?
    /// 调试用：设了 `QHAND_DOCK_SCROLL_END` 就把键位区直接滑到末尾，方便截图核对
    @State private var scrollEndPending = ProcessInfo.processInfo.environment["QHAND_DOCK_SCROLL_END"] != nil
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
            // 这排格子会滚、也能拖着换位：按钮挪了，正显示着的那条提示跟着挪
            .onChange(of: cellFrames, framesChanged)
            .onChange(of: host.demoTip, demoTipChanged)
            .onChange(of: host.demoStep, demoStepChanged)
            // 功能面板的快捷键页改了列表：重新读一遍偏好，条上的按钮立刻跟着变
            .onChange(of: host.reloadToken, reloadChanged)
            // 格子的位置按这套命名坐标量，量出来交给控制器去画气泡
            .coordinateSpace(name: Self.tipSpace)
    }

    /// 玻璃层：现在只有 Dock 条一条胶囊（快捷键面板搬进功能面板了）
    ///
    /// 玻璃这里不能省 —— 少了 `.orbGlass` 这条 Dock 就成了一排裸按钮浮在画面上，
    /// 跟旁边的状态药丸、功能面板都不是一套。快捷键面板搬走后不再需要圆角矩形那一支，
    /// 常态就是**胶囊**（圆角取半高，即底部那颗浮着的药丸）。
    ///
    /// 这层跳板留着是为了压住 `body` 的类型推断量 —— 分支一律抽成具名属性/方法，
    /// CI 的 arm64 构建才不会报 `unable to type-check this expression in reasonable time`
    @ViewBuilder private var glassView: some View {
        content.orbGlass(Capsule())
    }

    // MARK: 观察器（签名写在这里，body 里只引用名字）

    private func onAppearAction() {
        syncItems()
    }

    private func osChanged(_ old: OsKind, _ new: OsKind) { syncItems() }

    private func framesChanged(_ old: [String: CGRect], _ new: [String: CGRect]) { followTipIfNeeded(new) }

    private func demoTipChanged(_ old: Bool, _ new: Bool) { if new { runDemoLoop(0) } }

    private func demoStepChanged(_ old: Int?, _ new: Int?) { if let s = new { runDemoTip(s) } }

    private func reloadChanged(_ old: Int, _ new: Int) { reloadFromStore() }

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

    /// 玻璃里面只剩 Dock 条本身（快捷键面板已经并进功能面板，不再往画面上翻东西）
    private var content: some View {
        bar
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: vertical ? (host.dockOnLeft ? .topLeading : .topTrailing) : .bottom)
    }

    // MARK: 配置同步

    private func syncItems() {
        let os = session.os
        guard os != syncedOs else { return }
        syncedOs = os
        items = DockStore.load(os: os)
    }

    /// 宿主令牌变了 = 功能面板的快捷键页动过列表：重新读偏好，条上按钮立刻跟着变
    private func reloadFromStore() {
        syncedOs = session.os
        items = DockStore.load(os: session.os)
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
    ///
    /// 这里不用 `ScrollView`：这排每颗格子上都挂着「长按 → 拖」的换位手势，`ScrollView`
    /// 一旦发现内容里有手势参与者，它自己的 pan 就抢不到触摸 —— 上一版正是这样，点、长按、
    /// 拖动都正常，唯独横竖两个方向都滑不动。所以滚动自己画：一根自己的 `DragGesture`
    /// 推动 `offset`，触摸只经过自己这两套手势，没有第三方来抢。
    private var scrollArea: some View {
        GeometryReader { g in
            let viewport = vertical ? g.size.height : g.size.width
            Group {
                if vertical {
                    VStack(spacing: Self.stripGap) { stripContent }
                } else {
                    HStack(spacing: Self.stripGap) { stripContent }
                }
            }
            .padding(3)
            // 整条内容都算「可摸」：格子之间那 8pt 缝、两端的渐隐都是透明的，
            // 手指落在缝上原先不算落在内容上，滑动起不来 —— 一按就得先滑到图标上
            .contentShape(Rectangle())
            .background {
                // 量这一排到底有多长：能滚多远 = 它减掉眼睛看得见的那一段
                GeometryReader { cg in
                    Color.clear
                        .onAppear {
                            syncLengths(content: vertical ? cg.size.height : cg.size.width,
                                        viewport: viewport)
                        }
                        .onChange(of: cg.size) { _, size in
                            syncLengths(content: vertical ? size.height : size.width,
                                        viewport: viewport)
                        }
                }
            }
            .offset(x: vertical ? 0 : -scrollOffset, y: vertical ? -scrollOffset : 0)
            .onChange(of: viewport) { _, v in syncLengths(content: contentLength, viewport: v) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: vertical ? 38 : nil, height: vertical ? nil : 38)
        // 滑出去的那截自己裁：以前这一步是 `ScrollView` 做的
        .clipped()
        // 整条都归这根手势管：位移超过 8 才开始滚 —— 轻点、长按都还在格子上，不会被它抢走
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.tipSpace))
                .onChanged { v in
                    // 正在拖着换位：这时手指的意思不是「滚」，两件事不能一起做
                    guard dragItem == nil else { return }
                    // 每挪一帧就把屏蔽推后：抬手那一刻由 `recentlyScrolled` 判「这是滑到这儿，
                    // 不是按它」—— 点击判定与抬手同时发生，只能靠这个时刻兜住
                    scrollBlockedUntil = Date().addingTimeInterval(0.2)
                    if scrollBase == nil { scrollBase = scrollOffset }
                    let moved = vertical ? v.translation.height : v.translation.width
                    let raw = (scrollBase ?? 0) - moved
                    // 拖出两头之外不再硬停：按橡皮筋让出去一小截（越拖越涩），手指摸得出「到头了」
                    scrollOffset = rubberBand(raw)
                    let atEdge = raw < -0.5 || raw > maxScroll + 0.5
                    if atEdge != hittingEdge {
                        hittingEdge = atEdge
                        // 刚顶上去那一下震：提示「已经到底，后面没有了」
                        if atEdge { DockHaptic.edge() }
                    }
                }
                .onEnded { v in
                    let base = scrollBase ?? scrollOffset
                    scrollBase = nil
                    guard dragItem == nil else { return }
                    hittingEdge = false
                    scrollBlockedUntil = Date().addingTimeInterval(0.2)
                    // 顶在两头之外：弹回边界，弹性收尾 —— 和系统滚动撞到头的反馈同一套感觉
                    if scrollOffset < 0 || scrollOffset > maxScroll {
                        let home = min(max(0, scrollOffset), maxScroll)
                        scrollBlockedUntil = Date().addingTimeInterval(Self.glideDuration)
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.7)) {
                            scrollOffset = home
                        }
                        return
                    }
                    // 惯性：系统已经算好了这一甩该停在哪，按它滑过去，再用减速曲线收尾。
                    // 自己攒速度逐帧衰减也行，但 `predictedEndTranslation` 就是系统给的那套，
                    // 手感本来就一致，还省得维护
                    let predicted = vertical ? v.predictedEndTranslation.height
                                            : v.predictedEndTranslation.width
                    let target = min(max(0, base - predicted), maxScroll)
                    guard abs(target - scrollOffset) > 1 else { return }
                    // 滑行期间还在动：这半秒里抬手同样不算点击
                    scrollBlockedUntil = Date().addingTimeInterval(Self.glideDuration + 0.2)
                    withAnimation(.timingCurve(0.16, 0.84, 0.22, 1.0, duration: Self.glideDuration)) {
                        scrollOffset = target
                    }
                }
        )
        // 每跨过一档轻震一下：手感对齐时钟里拨计时器那种滚轮（一格一记，不停不响）
        .onChange(of: scrollOffset) { _, _ in
            // 拖着格子时排面是被拖动带着滚的，不是用户在滑：这时不该响
            guard dragItem == nil else { return }
            // 按夹回来的位置算档：越界那几十点不该再多震一记
            let shown = min(max(0, scrollOffset), maxScroll)
            let notch = Int((shown / Self.tickStep).rounded())
            guard notch != lastNotch else { return }
            lastNotch = notch
            DockHaptic.tick()
        }
        // 手势收尾（含被打断）：放大着的那颗跟着复原，别让它一直悬在那儿
        .onChange(of: reordering) { _, active in
            if !active {
                // 手势被系统抢走（比如拖到屏幕边缘触发了系统的边缘手势）时 `onEnded` 不会来：
                // 已经算出来的落点照落一次，别让用户白拖一趟
                if dragItem != nil { applyDrag() }
                dragItem = nil
                dragShift = 0
                dragTarget = dragFrom
            }
        }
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

    /// 这一排最多能滚多远：排面比看得见的那一段还短，就一点都不能滚
    private var maxScroll: CGFloat { max(0, contentLength - viewportLength) }

    /// 橡皮筋：拖到两头之外时只让出去一小截，而且越拖越涩
    ///
    /// 系统的口径是「越界越多、让得越少，最多让出可见长度的一小部分」；这里用 0.45 的阻尼
    /// 加 36pt 上限 —— Dock 只有 44 厚，让太多就把整条格子推没了，看着像 Bug
    private func rubberBand(_ raw: CGFloat) -> CGFloat {
        if raw < 0 { return -rubber(-raw) }
        if raw > maxScroll { return maxScroll + rubber(raw - maxScroll) }
        return raw
    }

    private func rubber(_ over: CGFloat) -> CGFloat {
        min(36, over * 0.45)
    }

    /// 量到新的排面长度 / 可见长度就收一下口：换了横竖、加了删了格子，原来的位移可能已经越界
    private func syncLengths(content: CGFloat, viewport: CGFloat) {
        contentLength = content
        viewportLength = viewport
        let far = max(0, content - viewport)
        if scrollEndPending {
            scrollEndPending = false
            scrollOffset = far
            return
        }
        scrollOffset = min(max(0, scrollOffset), far)
        // 收口是布局自己动的手，不该响：把档位一并记上，免得下一次真滑先补一记
        lastNotch = Int((scrollOffset / Self.tickStep).rounded())
    }

    @ViewBuilder
    private var stripContent: some View {
        ForEach(items) { item in
            itemButton(item)
                // 正在被拖的那一颗微微放大、抬到最上层：一排格子长得差不多，没个标记看不出在拖谁
                .scaleEffect(dragItem == item ? 1.14 : 1)
                .zIndex(dragItem == item ? 2 : 0)
                // 拖动中：被拖的那颗跟手走，其它格子让位挪一格。
                // 被拖那颗不能带动画（要跟手），让位那几格要带动画（才像「让」出来）
                .offset(dragOffset(of: item))
                .animation(dragItem == nil || dragItem == item ? nil : .easeOut(duration: 0.16),
                           value: dragTarget)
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
        LongPressGesture(minimumDuration: Self.reorderHold)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($reordering) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .onChanged { value in
                // 长按刚好到点时值是 `.second(true, nil)`（手指还按着、还没划）：这一刻就认下是哪一颗，
                // 顺手震一下 —— 不用等手指动起来才知道「可以拖了」
                guard case let .second(true, dragValue) = value else { return }
                if dragItem == nil {
                    dragItem = item
                    dragFrom = items.firstIndex(of: item) ?? 0
                    dragTarget = dragFrom
                    dragShift = 0
                    dragScrollBase = scrollOffset
                    suppressTap = true
                    dragMovedFar = false
                    // 强震动：隔着手指也要能摸出「现在可以拖了」
                    DockHaptic.hold()
                }
                guard let drag = dragValue else { return }
                let moved = vertical ? drag.translation.height : drag.translation.width
                if abs(moved) >= Self.reorderSlop { dragMovedFar = true }
                // 只记「拖到第几位 + 跟手位移」：顺序留到松手再动，见 `dragTarget` 的说明
                dragShift = moved
                let steps = Int((moved / Self.reorderStep).rounded())
                dragTarget = max(0, min(items.count - 1, dragFrom + steps))
                followDrag(moved)
            }
            .onEnded { value in
                // 长按成立、但一次也没拖开 → 还是「长按进键位面板」那条老路
                if case .second(true, .some) = value, dragMovedFar {
                    applyDrag()
                    DockHaptic.tap()
                    dragMovedFar = false
                } else {
                    // 长按了没动：开功能面板并直达快捷键页（加 / 拿掉哪颗）
                    DockHaptic.tap()
                    actions.dockKeys()
                }
                dragItem = nil
                dragShift = 0
                dragTarget = dragFrom
                // 这次抬手已经用掉了：稍等再放开点击，免得更外一层 Button 把它当成一次点击又执行一遍
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { suppressTap = false }
            }
    }

    /// 松手落位：把被拖的那一颗一次挪到 `dragTarget`，写回偏好
    ///
    /// 拖动途中一格都不挪（否则手势会被重挂、拖两格就断），所以这里必须把「跟手位移」
    /// 和「让位平移」一起收回来，落位才不会有一下跳动
    private func applyDrag() {
        guard dragItem != nil else { return }
        if dragTarget != dragFrom, items.indices.contains(dragFrom) {
            withAnimation(.easeOut(duration: 0.2)) {
                items.move(fromOffsets: IndexSet(integer: dragFrom),
                           toOffset: dragTarget > dragFrom ? dragTarget + 1 : dragTarget)
                // 落位和「清掉跟手位移 / 让位」放在同一段动画里：分开做的话
                // offset 会先瞬间归零，看着像跳了一下
                dragItem = nil
                dragShift = 0
            }
            // 写回偏好：下次进来还是这个顺序
            DockStore.save(items)
        } else {
            dragItem = nil
            dragShift = 0
        }
        dragTarget = dragFrom
    }

    /// 拖动途中这一格该偏多少：被拖的那颗跟手，其余格子按「让位」站到各自的新位置
    private func dragOffset(of item: DockItem) -> CGSize {
        guard dragItem != nil else { return .zero }
        let d: CGFloat
        if dragItem == item {
            // 扣掉自动滚动带走的位移：排面滚了，手指还在原处，被拖那颗不该跟着滚走
            d = dragShift - (scrollOffset - dragScrollBase)
        } else {
            d = shiftWhileDragging(item)
        }
        return vertical ? CGSize(width: 0, height: d) : CGSize(width: d, height: 0)
    }

    /// 拖动时排面自己跟着滚：手指拖到看不见的那几格，条就滚过去
    ///
    /// 只靠手指位移是拖不到末尾的 —— 一屏装得下七八格，而这排格子可能有二十来颗。
    /// 「手指现在拖到内容里的哪个位置」= 起点那一格的位置 + 位移，它一越过可视区就把滚动跟上，
    /// 上下限就是排面两端，所以手指不松就能一直拖到第一颗或最后一颗
    private func followDrag(_ moved: CGFloat) {
        // 边距只留 4：格子本来就贴在可视区边上时不该被「滚一下」，只有真拖出去才滚
        let edge: CGFloat = 4
        let pos = CGFloat(dragFrom) * Self.reorderStep + moved
        var next = scrollOffset
        if pos < scrollOffset + edge { next = pos - edge }
        else if pos > scrollOffset + viewportLength - edge { next = pos - viewportLength + edge }
        next = min(max(0, next), maxScroll)
        if abs(next - scrollOffset) > 0.5 { scrollOffset = next }
    }

    /// 让位：从 `dragFrom` 往 `dragTarget` 拖的时候，中间那几格统一挪开一格
    private func shiftWhileDragging(_ item: DockItem) -> CGFloat {
        guard dragItem != nil, dragItem != item,
              let i = items.firstIndex(of: item) else { return 0 }
        if dragFrom < dragTarget, i > dragFrom, i <= dragTarget { return -Self.reorderStep }
        if dragFrom > dragTarget, i >= dragTarget, i < dragFrom { return Self.reorderStep }
        return 0
    }

    /// 键位区最后那一颗「+」：外观和键位同一套尺寸，点开 / 收起键位面板
    private var inlinePlus: some View {
        Button {
            guard !recentlyScrolled else { return }
            // 「＋」不再翻自己的面板：直接开功能面板、落在快捷键页
            actions.dockKeys()
        } label: {
            Image(systemName: "plus")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(.white)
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
            guard usable, !suppressTap, !recentlyScrolled else { return }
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
                // 自绘的三颗（音画同步 / 重建画面 / 补屏）按 20×20 摆，
                // 其余仍是系统符号、跟着字号放大；序号只跟「显示器」有关，那几颗走字号那条路
                if a.assetIcon != nil {
                    DockActionIcon(action: a, os: session.os, soundOn: session.audioOn, micOn: session.micOn,
                                   privacyOn: session.privacyState?.active ?? false)
                } else {
                    Image(systemName: a.icon(os: session.os, soundOn: session.audioOn, micOn: session.micOn,
                                             privacyOn: session.privacyState?.active ?? false))
                        .scaledFont(size: ordinal == nil ? 19 : 15, weight: .semibold)
                }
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
            guard usable, !suppressTap, !recentlyScrolled else { return }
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

}

/// Dock 的按压触感：整排按钮（含键位面板里的小格子）共用一支轻触发生器
///
/// 常驻一支而不是每次现建：`UIImpactFeedbackGenerator` 现建要等 Taptic Engine 起来，
/// 第一次按常常没感觉；常驻这支在按下前 `prepare()`，下一次按就能立刻响（真机才响，模拟器无感）
enum DockHaptic {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    /// 长按到点用的那支：重冲击，跟按按钮的轻触分开两支发生器，互不冲淡
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    /// 滑动时一格一记：这就是时钟里拨计时器用的那一档（`UISelectionFeedbackGenerator`）
    private static let selection = UISelectionFeedbackGenerator()
    /// 滑到两头那一下：比 `light` 硬、比 `heavy` 轻，短促一记
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)

    /// 按钮按下去那一下：轻、短，只用来确认「点到了」
    static func tap() {
        light.prepare()
        light.impactOccurred(intensity: 0.75)
    }

    /// 手指在 Dock 上滑过一格：**跟时钟里拨计时器一样**，一格一记轻响
    ///
    /// 用 `selection` 这一档而不是冲击：它天生就是「选择发生变化」，轻、短、密，
    /// 连着滑过十几格也不会吵；响完立刻 `prepare()`，下一格不用等 Taptic Engine 起来
    static func tick() {
        selection.selectionChanged()
        selection.prepare()
    }

    /// 滑到这一排的两头了：硬一点的短促一记 —— 意思是「到头了，后面没有了」
    ///
    /// 只在手指刚顶上去那一刻响，一直顶住不再连响（见 `hittingEdge`）
    static func edge() {
        rigid.prepare()
        rigid.impactOccurred(intensity: 0.85)
    }

    /// 长按满一秒、可以拖了：重冲击满强度，再补一记短促的
    ///
    /// `light` 那档在 Dock 上贴着手掌根根本摸不出来 —— 这一下要让人不用看屏幕就知道
    /// 「门槛到了、可以拖」。两记之间隔 0.11 秒，是「可以了」的节奏，不是连续嗡嗡
    static func hold() {
        heavy.prepare()
        heavy.impactOccurred(intensity: 1.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            heavy.prepare()
            heavy.impactOccurred(intensity: 0.9)
        }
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

    /// 三颗格子的墨色跟右侧功能 Dock 同一档：正常内容是白字（Dock 上的按钮也是 `.white`），
    /// 只有「不对」的档（低电、低帧、高延迟）转告警色、还没拿到数据时转淡色。
    /// 这两档留着颜色是有信息的，不是装饰：扫一眼就能看出哪一格不正常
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
                .foregroundStyle(session.stats == nil ? Theme.faint : (bad ? Theme.warn : .white))
        case .clock:
            // 秒级刷新：分钟跳的时候不用重新 layout 整条，只有这一格自己变
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(Self.clock.string(from: ctx.date))
                    .scaledFont(size: 12, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 32)
                    .foregroundStyle(.white)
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
                    .foregroundStyle(low ? Theme.warn : .white)
                Text("%")
                    .scaledFont(size: 13, weight: .semibold)
                    .foregroundStyle(.white.opacity(0.75))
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
                    .foregroundStyle(low ? Theme.warn : .white)
                Text("fps")
                    .scaledFont(size: 12, weight: .medium)
                    .foregroundStyle(.white.opacity(0.65))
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
                    .foregroundStyle(high ? Theme.warn : .white)
                Text("ms")
                    .scaledFont(size: 12, weight: .medium)
                    .foregroundStyle(.white.opacity(0.65))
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
                    .foregroundStyle(.white)
                Text(shown.unit)
                    .scaledFont(size: 10, weight: .medium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 30)
                    .foregroundStyle(.white.opacity(0.65))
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
