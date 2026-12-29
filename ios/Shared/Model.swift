import Foundation

/// 视频编码格式，与 Rust 的 `qhand_proto::session::Codec` 对应（JSON 里是 `wire`，媒体包头里是 `id`）
enum Codec: Int, CaseIterable, Codable, Identifiable {
    case h264 = 0, h265 = 1, av1 = 2

    var id: Int { rawValue }
    var wire: String { ["h264", "h265", "av1"][rawValue] }
    var label: String { ["H264", "H265", "AV1"][rawValue] }
    var short: String { ["H264", "H265", "AV1"][rawValue] }

    /// 信息栏编码项的软硬标识：硬解 `H/W`（橙色高亮）、软解 `S/W`（次要色）
    static func mark(hardware: Bool) -> String { hardware ? "H/W" : "S/W" }

    static func fromWire(_ s: String?) -> Codec? {
        guard let s else { return nil }
        return allCases.first { $0.wire.caseInsensitiveCompare(s) == .orderedSame }
    }

    /// 压缩率从高到低（与桌面控制台相同：AV1 > HEVC > H.264）
    static let priority: [Codec] = [.av1, .h265, .h264]
}

/// 画质设置，与 `QualitySettings` 对应
struct Quality: Equatable {
    var fps: Int
    var kbps: Int
    var maxShort: Int
    var adaptive = true
    var codec: Codec = .h264
    /// 编码格式是手动选的（不是"自动"那一项）：被控端先保住它，出不了画面才降档。
    /// 和桌面控制台一样只在选了具体格式时才发，自动走原来的回退
    var manualCodec = false

    var json: JSON {
        var d: JSON = ["fps": fps, "bitrateKbps": kbps, "maxShort": maxShort, "adaptive": adaptive, "codec": codec.wire]
        if manualCodec { d["manualCodec"] = true }
        return d
    }
}

/// 画质预设：与桌面控制台（client/src/lib/presets.ts）、Android 相同
///
/// 一档只管码率与分辨率上限：帧率是独立的维度（「连接默认」里的帧率行、会话里的帧率行，见
/// `AppSettings.fps` 与 `FPS_LEVELS`），这里的 `fps` 只剩下旧版本「预设自带帧率」的那一档的用途
/// （迁移旧设置、拼说明文字）。
enum Preset: String, CaseIterable, Identifiable {
    case saver, balanced, smooth, hd, native

    var id: String { rawValue }
    /// 帧率只走 60 / 90 / 120 三档（与 `qhand_proto::session::FPS_LEVELS`、桌面控制台一致）：
    /// 这几档同时决定被控端的采集节拍与虚拟屏刷新率，三档以外的值会被协议吸附
    var fps: Int { [60, 60, 90, 120, 120][index] }
    var kbps: Int { [1200, 4000, 8000, 16000, 30000][index] }
    var maxShort: Int { [720, 1080, 1080, 1440, 0][index] }
    private var index: Int { Preset.allCases.firstIndex(of: self)! }

    /// 这一档的码率：最后一档（原画）不封顶，发出去的是 `rateUnlimitedKbps`
    var rateKbps: Int { self == .native ? Preset.rateUnlimitedKbps : kbps }

    /// 这一档的完整画质：帧率不传就用预设自带的（旧行为），传了就用设置里的那一档
    func quality(_ codec: Codec, fps: Int? = nil) -> Quality {
        Quality(fps: fps ?? self.fps, kbps: rateKbps, maxShort: maxShort, adaptive: true, codec: codec)
    }

    static let `default` = Preset.balanced
    static func of(_ id: String?) -> Preset { Preset(rawValue: id ?? "") ?? .default }

    /// 码率滑块（画质面板与「连接默认」共用，三端同一套，见桌面端 presets.ts 的 `RATE_*`）：
    /// 量程 0.5–30 Mbps 连续可调，最右端再往上就是「无限制」；五档预设是滑轨上的五个吸附点，
    /// 拖到档位附近（±0.15 Mbps）就吸过去，吸到哪档就跟着用哪档的分辨率上限，自由值只改码率不动分辨率
    static let rateMinKbps = 500
    static let rateMaxKbps = 30_000
    /// 「无限制」真正发给被控端的码率：协议 clamp 的上限（100 Mbps）
    static let rateUnlimitedKbps = 100_000
    static let rateSnapToleranceKbps = 150

    /// 这个码率贴着哪一档（含最后那一档的无限制）；自由值返回 nil
    static func ofKbps(_ kbps: Int) -> Preset? {
        if kbps >= rateMaxKbps { return .native }
        return allCases.first { abs($0.kbps - kbps) <= rateSnapToleranceKbps }
    }

    /// 滑块位置 → 码率（按 100 kbps 取整；到顶给无上限那个值）
    static func sliderToKbps(_ v: Int) -> Int {
        if v >= rateMaxKbps { return rateUnlimitedKbps }
        return min(max(v, rateMinKbps), rateMaxKbps) / 100 * 100
    }

    /// 码率 → 滑块位置（无限制落在最右端）
    static func kbpsToSlider(_ kbps: Int) -> Int {
        if kbps >= rateMaxKbps { return rateMaxKbps }
        return min(max(kbps, rateMinKbps), rateMaxKbps)
    }

    /// 拖动滑块 → 新的画质：吸上档位就连分辨率上限一起换，停在自由值上只改码率；帧率与编码格式不动
    static func rateToQuality(_ v: Int, _ cur: Quality) -> Quality {
        var q = cur
        if let p = ofKbps(sliderToKbps(v)) {
            q.kbps = p.rateKbps
            q.maxShort = p.maxShort
        } else {
            q.kbps = sliderToKbps(v)
        }
        return q
    }

    /// 码率怎么显示：一位小数 Mbps，无限制就写「无限制」（与桌面端 `rateLabel`、Android 的 `rateLabel` 同一套）
    static func rateLabel(_ kbps: Int) -> String {
        if kbps >= rateMaxKbps { return L.t("quality_unlimited") }
        let mbps = Double(kbps) / 1000
        return mbps >= 10 ? String(format: "%.0f Mbps", mbps) : String(format: "%.1f Mbps", mbps)
    }

    /// 与哪一档一致：只比码率与分辨率上限，帧率是独立维度不参与
    /// （同桌面端的 `matchPreset`、Android 的 `Preset.match`；无限制算最后一档）
    static func match(_ q: Quality) -> Preset? {
        let kbps = q.kbps >= rateMaxKbps ? rateUnlimitedKbps : q.kbps
        return allCases.first { $0.rateKbps == kbps && $0.maxShort == q.maxShort }
    }
}

/// 显示给用户的问题，与 Rust 的 `qhand_link::Problem` 对应（JSON 以 kind 区分）
struct Problem: Equatable, Error {
    var kind: String
    var detail: String? = nil
    var server: Int? = nil
    var client: Int? = nil
    var peer: Int? = nil
    var ours: Int? = nil

    /// 对方有意结束，或者要用户来决定（对方的身份变了、要配对码、版本不兼容），不应该自动重连
    var isFinal: Bool { Problem.final.contains(kind) }

    /// 端到端握手的问题：要用户输入配对码
    var needsPairing: Bool {
        ["pairingRequired", "pairingFailed", "pairingUnavailable", "hostKeyChanged"].contains(kind)
    }

    static let final: Set<String> = [
        "kicked", "codeChanged", "hostKeyChanged", "pairingRequired", "pairingFailed", "pairingUnavailable", "peerIncompatible",
    ]

    static func parse(_ o: JSON?) -> Problem {
        guard let o else { return Problem(kind: "failed", detail: "?") }
        return Problem(kind: o.str("kind") ?? "failed", detail: o.str("detail"), server: o.int("server"),
                       client: o.int("client"), peer: o.int("peer"), ours: o.int("ours"))
    }
}

/// 与中转服务器的连接状态
enum ServerState: Equatable {
    case connecting, connected, disconnected(Problem)

    static func parse(_ o: JSON?) -> ServerState {
        switch o?.str("state") {
        case "connected": return .connected
        case "disconnected": return .disconnected(Problem.parse(o?.obj("reason")))
        default: return .connecting
        }
    }

    var isConnected: Bool { if case .connected = self { return true } else { return false } }
}

struct DisplayInfo: Equatable, Identifiable {
    var index: Int
    var name: String
    var width: Int
    var height: Int
    var primary: Bool
    var id: Int { index }

    var json: JSON { ["index": index, "name": name, "x": 0, "y": 0, "width": width, "height": height, "primary": primary] }

    static func parse(_ o: JSON) -> DisplayInfo {
        DisplayInfo(index: o.int("index") ?? 0, name: o.str("name") ?? "", width: o.int("width") ?? 0,
                    height: o.int("height") ?? 0, primary: o.bool("primary"))
    }

    static func parseList(_ a: [Any]?) -> [DisplayInfo] { (a ?? []).compactMap { $0 as? JSON }.map(parse) }
}

/// 被控端上的一个应用（App 资源库，与 Rust 的 `qhand_proto::session::AppEntry` 对应）
///
/// `id` 是 Bundle Identifier（macOS 上是 `com.apple.Safari`），也可能是 `.app` 的磁盘路径；
/// 启动时原样回传，不在客户端这边猜。
struct AppEntry: Equatable, Identifiable {
    var id: String
    var name: String
    var path: String

    static func parse(_ o: JSON) -> AppEntry? {
        guard let id = o.str("id"), !id.isEmpty else { return nil }
        let path = o.str("path") ?? ""
        let name = o.str("name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return AppEntry(id: id, name: name.isEmpty ? (path as NSString).lastPathComponent : name, path: path)
    }

    static func parseList(_ a: [Any]?) -> [AppEntry] {
        (a ?? []).compactMap { $0 as? JSON }.compactMap(parse)
    }
}

/// 系统操作，与 Rust 的 `qhand_proto::session::SystemAction` 对应
enum SystemAction: String, CaseIterable {
    case back, home, recents, notifications, quickSettings, screenshot, lockScreen, powerMenu, volumeUp, volumeDown
    /// 让被控端把采集器重开一次（系统采集流会静默失效，靠它救画面）
    case restartCapture
}

/// 被控端是哪种系统：决定默认的操作方式、快捷键和导航键
enum OsKind: String {
    case windows, mac, linux, android, ios, unknown = ""

    static func fromWire(_ s: String?) -> OsKind {
        guard let s, !s.isEmpty else { return .unknown }
        return OsKind(rawValue: s) ?? .unknown
    }

    static func of(_ os: String?) -> OsKind {
        let s = (os ?? "").lowercased()
        if s.hasPrefix("android") { return .android }
        if s.hasPrefix("ios") || s.hasPrefix("ipados") || s.contains("iphone") || s.contains("ipad") { return .ios }
        if s.contains("windows") { return .windows }
        if s.contains("mac") || s.contains("os x") { return .mac }
        return s.trimmingCharacters(in: .whitespaces).isEmpty ? .unknown : .linux
    }

    var isPhone: Bool { self == .android || self == .ios }

    var symbol: String {
        switch self {
        case .windows: return "pc"
        case .mac: return "laptopcomputer"
        case .linux: return "desktopcomputer"
        case .android: return "smartphone"
        case .ios: return "iphone"
        case .unknown: return "display"
        }
    }
}

/// 被控端的防窥模式（会话事件 `privacy` 的 `state`），与 Rust 的 `qhand_proto::session::PrivacyState` 对应。
/// 对方是装了虚拟显示器驱动的 Windows、允许了“辅助功能”的 Mac 时才会说；不支持的被控端不说，界面也就没有这个开关
enum PrivacyState: String, CaseIterable {
    /// 开不了：Windows 没装虚拟显示器驱动 / 不是为所有用户安装的；Mac 没允许“辅助功能”
    case unavailable
    /// 被控端的设置不允许（config.toml 的 privacy_mode）
    case notAllowed
    case off
    /// 正在打开（Windows 换成虚拟显示器要几秒钟）
    case starting
    case on
    /// 刚才没能打开（对方已经恢复原样），detail 是原因
    case failed

    /// 不认识的（对方版本新增的；Rust 那边已经报成 unavailable，这里再保险一次）当作开不了
    static func fromWire(_ s: String?) -> PrivacyState { s.flatMap(PrivacyState.init(rawValue:)) ?? .unavailable }

    /// 开关是开着的：开着或者正在打开
    var active: Bool { self == .on || self == .starting }
    /// 这台被控端能开（开关可以点）
    var usable: Bool { self != .unavailable && self != .notAllowed }
}

struct HostHello {
    var hostname: String
    var os: String
    var version: String
    var displays: [DisplayInfo]
    var current: Int
    var codecs: [Codec]
    var platform: OsKind
    var touch: Bool
    var actions: [SystemAction]
    /// 对方开着"允许远程解锁本机屏幕"（旧版本没有这一项：按不支持对待）
    var unlock: Bool = false
}

struct EncoderInfo: Equatable {
    var codec: Codec
    var name: String
    var hardware: Bool
    var width: Int
    var height: Int
}

/// 被控端发来的提示（`NoticeView`）。`active`：`awdl` 的（对方 Mac 走 Wi-Fi、AWDL 开着；false 是撤下）
struct Notice: Equatable {
    var kind: String
    var detail: String?
    var screen = false
    var input = false
    var active = false
}

struct Stats: Equatable {
    var fps: Double
    var kbps: Double
    var rttMs: Double?
    var width: Int
    var height: Int
    var direct: Bool
}

enum Code {
    /// 用户输入的控制码 → 6 位数字（允许空格 / 短横线），不合法返回 nil。规则与 `qhand_proto::parse_code` 相同
    static func parse(_ input: String) -> String? {
        let digits = input.filter { !$0.isWhitespace && $0 != "-" }
        guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isNumber }), digits.first != "0" else { return nil }
        return digits
    }

    /// 从任意文本里找出一个控制码（例如粘贴的是“控制码：123 456”）
    static func find(_ text: String?) -> String? {
        guard let text, text.count <= 200 else { return nil }
        let re = try! NSRegularExpression(pattern: #"(?<!\d)([1-9]\d{2})[\s-]?(\d{3})(?!\d)"#)
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1)) + ns.substring(with: m.range(at: 2))
    }

    static func format(_ code: String) -> String {
        code.count == 6 ? "\(code.prefix(3)) \(code.suffix(3))" : code
    }
}
