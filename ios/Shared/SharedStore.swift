import Foundation

/// App 和屏幕广播扩展共用的存储：都在 App Group 的共享目录里（没有 App Group 时退回 App 自己的目录，
/// 例如没签名的调试构建；那样扩展读不到，共享本机就用不了）。只有这台设备上 Qhand 自己的两个进程能读，
/// 不备份，卸载应用时系统一并删除。
enum SharedStore {
    static let group: String = (Bundle.main.object(forInfoDictionaryKey: "QhandAppGroup") as? String)
        .flatMap { $0.isEmpty ? nil : $0 } ?? "group.app.qhand.ios"

    static let dir: URL = {
        let fm = FileManager.default
        let base = fm.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("Qhand", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        var u = d
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return d
    }()

    static var hasGroup: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil }

    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    static func read<T: Decodable>(_ name: String, as: T.Type) -> T? {
        guard let d = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    static func write<T: Encodable>(_ name: String, _ v: T) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        try? d.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func readRaw(_ name: String) -> JSON? {
        guard let d = try? Data(contentsOf: url(name)) else { return nil }
        return Json.parse(d)
    }

    static func writeRaw(_ name: String, _ o: Any) {
        try? Json.string(o).data(using: .utf8)?.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func remove(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    // ── 文件名 ──
    static let settingsFile = "settings.json"
    static let identityFile = "identity.json"
    /// 本机做被控端时分配到的控制码和取回它用的密钥
    static let hostCodeFile = "host.json"
    /// 配对码和配对过的控制端（Rust 的 PairingState，原样存、原样传回去）
    static let pairingFile = "pairing.json"
    /// 广播扩展的实时状态（扩展写、App 读）
    static let hostLiveFile = "host-live.json"
    /// App 发给广播扩展的命令
    static let hostCommandFile = "host-command.json"
}

/// 音画同步的缓冲档位（毫秒，0 = 关闭）：和控制台 avsync.ts 的 BUFFER_LEVELS、Android 的 BUFFER_LEVELS_MS 一致
enum AvBuffer {
    /// 四档：关 / 120 / 300 / 500 ms。原来的 80、150 两档和相邻档差不到一帧的抖动余量，
    /// 挑起来只是多两行按钮（面板本来就矮），合并后档位之间分辨率更清楚
    static let levelsMs = [0, 120, 300, 500]
    /// 默认档位：120 ms（声音多缓冲 120 ms 吸收网络抖动，画面跟着推迟同样多，音画仍然对齐）
    static let defaultMs = 120

    /// 把任意值收成档位（设置文件里的旧值、界面传错的值）
    static func clamp(_ value: Int) -> Int {
        var best = levelsMs[0]
        for level in levelsMs where abs(level - value) < abs(best - value) { best = level }
        return best
    }
}

/// 远程控制栏里可以收起来的低频按钮：`id` 记进 `AppSettings.hiddenChips`，`key` 是本地化文案的键。
/// 表放在共享层，是因为控制栏（`OrbToolbar.moreButtons`）和设置页的「控制栏」分组都要读同一份，
/// 两边各写一份迟早会漏掉一个新按钮。
enum ToolbarChips {
    struct Item: Identifiable {
        let id: String
        let key: String
    }

    static let all: [Item] = [
        Item(id: "files", key: "menu_files"),
        Item(id: "fit", key: "menu_fit"),
        Item(id: "restart", key: "menu_restart_capture"),
        Item(id: "unlock", key: "unlock_menu"),
        Item(id: "tips", key: "menu_help"),
        Item(id: "minimize", key: "menu_minimize"),
    ]
}

/// 设置（App 和扩展都读；只有 App 写）
struct AppSettings: Codable, Equatable {
    var server: String = BuildDefaults.server
    var fingerprint: String = BuildDefaults.fingerprint
    /// 第一次连上服务器时记下的证书指纹（指纹留空时）
    var trustServer: String? = nil
    var trustFp: String? = nil
    var deviceName: String = ""
    /// 默认画质预设：码率滑块吸上哪一档就是哪一档，同时决定分辨率上限（见 `Preset`）。
    /// 滑块停在吸附点以外时，码率记在 `bitrateKbps`，分辨率上限仍按这一档
    var preset: String = Preset.default.rawValue
    /// 默认码率（kbps）：0 = 就用 `preset` 那一档的码率；拖到吸附点以外就记在这里
    /// （0.5–30 Mbps 自由值，或 `Preset.rateUnlimitedKbps` = 无限制）
    var bitrateKbps: Int = 0
    /// 默认帧率：只走 `AppSettings.fpsLevels` 四档（与协议 `qhand_proto::session::FPS_LEVELS`、
    /// 桌面端 presets.ts、Android 的 `Settings.fps` 同一套），每次连接都按这一档开始；
    /// 它同时决定被控端采集的节拍与虚拟屏的刷新率。画质档只管分辨率与码率，不再带帧率
    var fps: Int = AppSettings.defaultFps
    /// 选路偏好（「连接默认」之一）：`AppSettings.routes` 里的一个，默认 auto。
    /// 连接时交给 Rust 的 `ConnectOptions.route`；改它只影响下次连接与重连，不打断当前会话
    var route: String = AppSettings.routeAuto
    /// 用户选的编码格式（空 = 自动）
    var codec: String = ""
    /// auto / trackpad / touch
    var touchMode: String = "auto"
    var audio: Bool = true
    var avSync: Bool = false
    /// 音画同步时的缓冲档位（毫秒，0 = 关闭）
    var avBufferMs: Int = AvBuffer.defaultMs
    var localCursor: Bool = true
    /// 自适应分辨率（控制端的开关）：对方是电脑时，补屏用的虚拟显示器按本机屏幕的大小建。默认打开。
    /// 打开时本机横竖屏一转就重报一次可用画面尺寸（对方那块虚拟屏跟着换宽高比）；关掉就只在手动点
    /// 「适配当前画面」时重报。
    var adaptiveRes: Bool = true
    /// 补屏要不要 HiDPI（控制端的开关，默认打开，见 `RemoteSession.reportViewport`）：
    /// 打开时报本机屏幕的物理像素，对方把点数取一半建成 2 倍屏——字大且清晰，代价是帧缓冲是点数平方。
    /// 有些屏（弱机、弱网、对方显示器配得乱）不适合 2 倍屏：关掉就报一半的像素、比例按 1 倍说，
    /// 对方按 1 倍建，点数一样、帧缓冲降到四分之一，画面放大后略软但码率和解码压力都下来了
    var hidpi: Bool = true
    /// 双击悬浮圆钮直接呼出 / 收起键盘（单击仍打开菜单，见 `FloatingMenuButton`）：默认关闭。
    /// 和 Android 的 `Settings.doubleTapKeyboard` 同一项、同一默认值
    var doubleTapKeyboard: Bool = false
    /// 双指滑动的滚动速度：1（最慢）…10（最快），5 是默认。和 Android 的 `Settings.wheelSpeed` 同一语义，
    /// 在 iOS 上作用的是画面上的双指滑动（`Gestures.wheelScale`）
    var wheelSpeed: Int = 5
    /// 双指滑动松手后是否继续滑一段（惯性）：关掉就松手即停
    var touchScrollFling: Bool = true
    /// 首页图库的列数：竖屏最多 2、横屏最多 4（按方向各记一档，转屏后各自保持）。
    /// 首页双指捏合改的就是这两个值，设置页里也能选；读取时按方向再收一次上限
    var homeColsPortrait: Int = 2
    var homeColsLandscape: Int = 4

    /// 横竖屏：不再有「自动旋转」开关，一律跟着系统那把锁（控制中心里的旋转锁定）走 ——
    /// 自己的判断和系统的锁同时生效只会互相打架（旧的 `autoRotate` 键留在存档里，读了也不再使用）
    /// 连上后自动锁定鼠标（工具条上的「锁定鼠标」开关搬到了设置页）
    var mouseLock: Bool = false
    /// 连上后自动开启防窥模式（对方支持时）：工具条上的「防窥模式」开关搬到了设置页
    var privacyOn: Bool = false
    /// 连上后让对方把它的窗口铺满那块屏（「连接默认」之一）：每次连上都照这里的意思告诉对方一次，
    /// 对方收到就照做，不再看它自己配置里那份兜底默认。只有 macOS 被控端有窗口可搬，别的平台会忽略。
    /// 默认打开（和以前一样：连上就是整块桌面）；对方接了大屏、窗口本来摆得开时关掉
    var fillRemote: Bool = true
    /// 远程控制栏里被收起的低频按钮（见 `ToolbarChips.all`）：空数组 = 全部显示
    var hiddenChips: [String] = []
    var tipsShown: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        // 每一项都有默认值：以后加了新的设置，旧文件照样读得出
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        server = (try? c.decode(String.self, forKey: .server)) ?? d.server
        fingerprint = (try? c.decode(String.self, forKey: .fingerprint)) ?? d.fingerprint
        trustServer = try? c.decode(String.self, forKey: .trustServer)
        trustFp = try? c.decode(String.self, forKey: .trustFp)
        deviceName = (try? c.decode(String.self, forKey: .deviceName)) ?? d.deviceName
        preset = (try? c.decode(String.self, forKey: .preset)) ?? d.preset
        bitrateKbps = AppSettings.clampRate((try? c.decode(Int.self, forKey: .bitrateKbps)) ?? d.bitrateKbps)
        // 帧率：没存过（旧版本）就迁移成当时预设自带的那一档，存过但不合法就回到默认档
        if let v = try? c.decode(Int.self, forKey: .fps) {
            fps = AppSettings.fpsLevels.contains(v) ? v : d.fps
        } else {
            fps = Preset.of(preset).fps
        }
        route = (try? c.decode(String.self, forKey: .route)).flatMap { AppSettings.routes.contains($0) ? $0 : nil } ?? d.route
        codec = (try? c.decode(String.self, forKey: .codec)) ?? d.codec
        touchMode = (try? c.decode(String.self, forKey: .touchMode)) ?? d.touchMode
        audio = (try? c.decode(Bool.self, forKey: .audio)) ?? d.audio
        avSync = (try? c.decode(Bool.self, forKey: .avSync)) ?? d.avSync
        // 读不出（旧文件）时用默认档位；存过 0（用户选关闭）就按关闭
        avBufferMs = (try? c.decode(Int.self, forKey: .avBufferMs)).map(AvBuffer.clamp) ?? d.avBufferMs
        localCursor = (try? c.decode(Bool.self, forKey: .localCursor)) ?? d.localCursor
        adaptiveRes = (try? c.decode(Bool.self, forKey: .adaptiveRes)) ?? d.adaptiveRes
        hidpi = (try? c.decode(Bool.self, forKey: .hidpi)) ?? d.hidpi
        doubleTapKeyboard = (try? c.decode(Bool.self, forKey: .doubleTapKeyboard)) ?? d.doubleTapKeyboard
        wheelSpeed = (try? c.decode(Int.self, forKey: .wheelSpeed)).map { min(max($0, 1), 10) } ?? d.wheelSpeed
        touchScrollFling = (try? c.decode(Bool.self, forKey: .touchScrollFling)) ?? d.touchScrollFling
        // 首页列数：竖屏 1–2、横屏 1–4，存档里越界就收到上限（转屏后方向换了也不至于崩版）
        homeColsPortrait = min(max((try? c.decode(Int.self, forKey: .homeColsPortrait)) ?? d.homeColsPortrait, 1), 2)
        homeColsLandscape = min(max((try? c.decode(Int.self, forKey: .homeColsLandscape)) ?? d.homeColsLandscape, 1), 4)
        mouseLock = (try? c.decode(Bool.self, forKey: .mouseLock)) ?? d.mouseLock
        privacyOn = (try? c.decode(Bool.self, forKey: .privacyOn)) ?? d.privacyOn
        fillRemote = (try? c.decode(Bool.self, forKey: .fillRemote)) ?? d.fillRemote
        hiddenChips = (try? c.decode([String].self, forKey: .hiddenChips)) ?? d.hiddenChips
        tipsShown = (try? c.decode(Bool.self, forKey: .tipsShown)) ?? d.tipsShown
    }

    /// 这个控制栏按钮现在显不显示（设置页里一个个开 / 关，见 `ToolbarChips.all`）
    func chipShown(_ id: String) -> Bool { !hiddenChips.contains(id) }

    /// 开 / 关一个控制栏按钮
    mutating func setChip(_ id: String, shown: Bool) {
        var set = Set(hiddenChips)
        if shown { set.remove(id) } else { set.insert(id) }
        hiddenChips = Array(set).sorted()
    }

    static func load() -> AppSettings { SharedStore.read(SharedStore.settingsFile, as: AppSettings.self) ?? AppSettings() }
    func save() { SharedStore.write(SharedStore.settingsFile, self) }

    /// 帧率档位：30 / 60 / 90 / 120，和协议 `qhand_proto::session::FPS_LEVELS`、桌面端 presets.ts、Android 同一套；
    /// 30 档专供长时间挂着看、嫌手机发烫或流量紧的场景，默认仍是最高档
    static let fpsLevels = [30, 60, 90, 120]
    /// 默认帧率：取最高档，屏幕带不动时由被控端吸附到它能跑的那一档
    static let defaultFps = 120

    /// 码率滑块存下来的值收一下：0 = 跟着档位，其余落在 0.5 Mbps–无限制 之间
    /// （同桌面端 conn-defaults.ts 的 `clampRate`、Android 的 `Settings.clampRate`）
    static func clampRate(_ kbps: Int) -> Int {
        if kbps <= 0 { return 0 }
        if kbps >= Preset.rateMaxKbps { return Preset.rateUnlimitedKbps }
        return min(max(kbps, Preset.rateMinKbps), Preset.rateMaxKbps)
    }

    /// 选路偏好：自动（按时延挑）/ 优先直连 / 仅中转，与 Rust 的 `RoutePolicy` 同名
    static let routeAuto = "auto"
    static let routePreferDirect = "preferDirect"
    static let routeRelayOnly = "relayOnly"
    static let routes = [routeAuto, routePreferDirect, routeRelayOnly]

    /// 第一次连上服务器时记下的指纹（交给 Rust）
    var trustJson: Any {
        if let s = trustServer, let f = trustFp, fingerprint.trimmingCharacters(in: .whitespaces).isEmpty {
            return ["server": s, "fp": f]
        }
        return NSNull()
    }
}

/// 编译时写进 Info.plist 的默认服务器（QHAND_SERVER / QHAND_SERVER_FP）
enum BuildDefaults {
    static var server: String { plist("QhandServer") }
    static var fingerprint: String { plist("QhandServerFingerprint") }

    private static func plist(_ k: String) -> String {
        let v = (Bundle.main.object(forInfoDictionaryKey: k) as? String) ?? ""
        return v.hasPrefix("$(") ? "" : v.trimmingCharacters(in: .whitespaces)
    }
}

/// 本机的端到端加密身份（64 位十六进制的私钥）：做控制端、被控端用的是同一个，配对过的设备靠它认出本机
enum IdentityStore {
    struct File: Codable { var key: String }

    static func load() -> String? { SharedStore.read(SharedStore.identityFile, as: File.self)?.key }

    static func save(_ key: String) {
        guard key.count == 64, load() == nil else { return }
        SharedStore.write(SharedStore.identityFile, File(key: key))
    }
}

/// 本机做被控端时的控制码（固定不变，直到用户更换）
struct SavedHostCode: Codable, Equatable {
    var code: Int
    var secret: String

    static func load() -> SavedHostCode? { SharedStore.read(SharedStore.hostCodeFile, as: SavedHostCode.self) }
    func save() { SharedStore.write(SharedStore.hostCodeFile, self) }
    static func clear() { SharedStore.remove(SharedStore.hostCodeFile) }
}

/// 广播扩展的实时状态（扩展每隔一会儿、有变化时写）
struct HostLive: Codable, Equatable {
    struct Viewer: Codable, Equatable, Identifiable {
        var id: String
        var key: String
        var name: String
        var ip: String
        var safety: String
        var justPaired: Bool
    }

    var running = false
    /// 写入的时间（秒）：扩展被系统停掉时来不及写，太旧的状态当作没在共享
    var updated: Double = 0
    /// connecting / connected / disconnected
    var server = "connecting"
    var serverProblem: String? = nil
    var code: Int? = nil
    var pairingCode: String? = nil
    var pairingLocked = false
    var pairedCount = 0
    var viewers: [Viewer] = []
    var watching = false
    var audioActive = false
    var audioFailure: String? = nil

    var isLive: Bool { running && Date().timeIntervalSince1970 - updated < 6 }

    static func load() -> HostLive? { SharedStore.read(SharedStore.hostLiveFile, as: HostLive.self) }
    func save() { SharedStore.write(SharedStore.hostLiveFile, self) }
}

/// App 发给广播扩展的命令
struct HostCommand: Codable {
    var id: String
    /// kickAll / kickSession / newCode / newPairingCode / forgetPaired / forgetPairedKey / stop
    var op: String
    /// 带参数的操作：`kickSession` 是控制端的会话 id（Rust 那边给的十进制数字串），`forgetPairedKey` 是公钥的十六进制
    var arg: String? = nil

    static func send(_ op: String, arg: String? = nil) {
        SharedStore.write(SharedStore.hostCommandFile, HostCommand(id: UUID().uuidString, op: op, arg: arg))
        IPC.post(IPC.hostCommand)
    }
}

/// 配对过的一台控制端（`since` 是 Unix 毫秒，和 Rust 的 `Paired` 一样）
struct PairedEntry: Identifiable, Hashable {
    let key: String
    let name: String
    let since: Double
    var id: String { key }
    var date: Date { Date(timeIntervalSince1970: since / 1000) }
}

/// 配对状态（Rust 的 PairingState：`{code, locked, paired:[{key,name,since}]}`），原样存着
enum PairingFile {
    static func load() -> JSON? { SharedStore.readRaw(SharedStore.pairingFile) }
    static func save(_ state: Any) { SharedStore.writeRaw(SharedStore.pairingFile, state) }
    static var pairedCount: Int { (load()?.arr("paired") ?? []).count }

    /// 配对过的控制端（认的是它们的公钥），按配对时间排序
    static func paired() -> [PairedEntry] {
        (load()?.arr("paired") ?? []).compactMap { e in
            guard let o = e as? JSON, let k = o.str("key") else { return nil }
            return PairedEntry(key: k, name: o.str("name") ?? "", since: (o["since"] as? NSNumber)?.doubleValue ?? 0)
        }.sorted { $0.since < $1.since }
    }

    /// 忘掉配对过的设备（没在共享时直接改文件）
    static func forgetPaired() {
        guard var s = load() else { return }
        s["paired"] = [Any]()
        save(s)
    }

    /// 只忘掉这一台（`key` 是公钥的十六进制），别的还能免码连
    static func forgetOne(_ key: String) {
        guard var s = load() else { return }
        let rest = (s.arr("paired") ?? []).compactMap { $0 as? JSON }.filter { ($0.str("key") ?? "") != key }
        s["paired"] = rest
        save(s)
    }

    /// 换一个配对码：下次开始共享时由 Rust 生成
    static func reset() { SharedStore.remove(SharedStore.pairingFile) }
}

/// 进程之间的通知（Darwin notify）：只是“有变化了，去读文件”
enum IPC {
    static let hostLive = "app.qhand.ios.host.live"
    static let hostCommand = "app.qhand.ios.host.command"

    private final class Box { let f: () -> Void; init(_ f: @escaping () -> Void) { self.f = f } }
    private static var boxes: [String: Box] = [:]
    private static let lock = NSLock()

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }

    /// 观察一个通知（每个名字一个回调，在主线程上调用）
    static func observe(_ name: String, _ f: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        let box = Box(f)
        if let old = boxes[name] {
            CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(old).toOpaque(),
                                               CFNotificationName(name as CFString), nil)
        }
        boxes[name] = box
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(box).toOpaque(), { _, observer, _, _, _ in
            guard let observer else { return }
            let box = Unmanaged<Box>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { box.f() }
        }, name as CFString, nil, .deliverImmediately)
    }
}
