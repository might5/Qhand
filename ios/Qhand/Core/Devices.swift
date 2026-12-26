import Foundation
import Observation

/// 设备卡封面档：和桌面端 `client/src/components/Cover.tsx` 的 `CoverKind` 同一套三档、同一循环顺序。
/// * `auto`（默认）= 真壁纸优先，取不到才落到下一档；
/// * `frame` = 优先用会话画面；
/// * `gradient` = 只用按对端系统配色的渐变。
/// 选哪一档记在**本机**（跟着这台手机走，不跟对方走），和桌面端 `readCover/writeCover` 存本机偏好是同一类东西
enum CoverKind: String, Codable, CaseIterable {
    case auto, frame, gradient

    /// 菜单里点一下换下一档的顺序（桌面端 `CYCLE`）
    static let cycle: [CoverKind] = [.auto, .frame, .gradient]

    /// 下一档（循环：真壁纸 → 画面 → 渐变 → 真壁纸）
    var next: CoverKind {
        let all = Self.cycle
        let i = all.firstIndex(of: self) ?? 0
        return all[(i + 1) % all.count]
    }

    /// 菜单右侧显示的当前档位名（L10n key，对齐桌面端 `coverLabelKey`）
    var labelKey: String {
        switch self {
        case .frame: return "cover_frame"
        case .gradient: return "cover_gradient"
        case .auto: return "cover_auto"
        }
    }
}

/// “我的设备”里的一台设备：连接成功时自动保存，下次点一下就连
struct SavedDevice: Codable, Equatable, Identifiable {
    var code: String
    /// 对方报告的名称
    var name: String
    /// 用户起的名字（优先显示）
    var alias: String = ""
    var hostOs: String = ""
    var lastConnected: Double = 0
    /// 重连凭证（32 位十六进制）
    var resume: String = ""
    /// 对方的端到端加密公钥（64 位十六进制）：之后只认它
    var hostKey: String? = nil
    /// 封面档（本机偏好，默认真壁纸）：菜单里点「封面」循环切换
    var cover: CoverKind = .auto

    var id: String { code }
    var title: String { !alias.isEmpty ? alias : (!name.isEmpty ? name : Code.format(code)) }
    var os: OsKind { OsKind.of(hostOs) }
}

/// 解码写在扩展里而不是结构体里：结构体里一旦出现自定义 `init`，编译器就不再合成逐字段构造器
/// （`SavedDevice(code:name:)` 会编不过），放扩展里两条都能留
extension SavedDevice {
    private enum CodingKeys: String, CodingKey {
        case code, name, alias, hostOs, lastConnected, resume, hostKey, cover
    }

    /// 老存档迁移：`devices.json` 里的条目没有 `cover` 这个键，直接用合成解码会整份解不出来
    /// （`SharedStore.read` 失败返回 nil，设备列表会被当成空的，下一次保存就把老数据洗掉了）。
    /// 所以逐字段用 `decodeIfPresent`，缺的键一律回落到默认值，`cover` 缺失即 `.auto`（真壁纸）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        alias = try c.decodeIfPresent(String.self, forKey: .alias) ?? ""
        hostOs = try c.decodeIfPresent(String.self, forKey: .hostOs) ?? ""
        lastConnected = try c.decodeIfPresent(Double.self, forKey: .lastConnected) ?? 0
        resume = try c.decodeIfPresent(String.self, forKey: .resume) ?? ""
        hostKey = try c.decodeIfPresent(String.self, forKey: .hostKey)
        cover = try c.decodeIfPresent(CoverKind.self, forKey: .cover) ?? .auto
    }

    /// 编码也显式写出来：同一次改动里既给了 `init(from:)`，就把两个方向都钉住，
    /// 不依赖编译器在「解码手写、编码合成」这种混搭下的取舍
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(name, forKey: .name)
        try c.encode(alias, forKey: .alias)
        try c.encode(hostOs, forKey: .hostOs)
        try c.encode(lastConnected, forKey: .lastConnected)
        try c.encode(resume, forKey: .resume)
        try c.encodeIfPresent(hostKey, forKey: .hostKey)
        try c.encode(cover, forKey: .cover)
    }
}

@Observable
final class DeviceStore {
    private(set) var list: [SavedDevice] = []
    private let file = "devices.json"

    /// 刚删掉的那台和它原来待的位置：「移除 + 撤销」时要插回原位。
    /// 顺序由用户手排（`move(_:to:)`），撤销还一律追加到末尾就等于把排好的顺序打乱一次。
    /// 只活在内存里，不落盘——撤销本来也只是同一次前台内的操作
    private var removed: (device: SavedDevice, index: Int)?

    init() {
        // 存档里的数组顺序就是用户排好的顺序，原样读出，不再按 `lastConnected` 重排
        list = SharedStore.read(file, as: [SavedDevice].self) ?? []
    }

    func get(_ code: String) -> SavedDevice? { list.first { $0.code == code } }

    /// 开始会话时记下（名称、系统、凭证、对方公钥）
    ///
    /// **这里不许动顺序**：原来先 `removeAll` 再 `append`，连上的那台就被挪到末尾，紧接着 `save()`
    /// 又按 `lastConnected` 重排——于是每次连接成功，「我的设备」整张表格的顺序都会跳一次。
    /// 现在：已经存过的设备原地改字段（格子不动），只有第一次连上的新设备才追加到末尾
    func connected(code: String, name: String, os: String, resume: String, hostKey: String?) {
        var d = get(code) ?? SavedDevice(code: code, name: name)
        if !name.isEmpty { d.name = name }
        if !os.isEmpty { d.hostOs = os }
        if !resume.isEmpty { d.resume = resume }
        if let hostKey, !hostKey.isEmpty { d.hostKey = hostKey }
        d.lastConnected = Date().timeIntervalSince1970
        if let i = list.firstIndex(where: { $0.code == code }) {
            list[i] = d
        } else {
            list.append(d)
        }
        save()
    }

    /// 长按拖动排序：把这台挪到 `target` 现在待的那一格上
    func move(_ code: String, to target: String) {
        guard code != target,
              let from = list.firstIndex(where: { $0.code == code }),
              let to = list.firstIndex(where: { $0.code == target }) else { return }
        let d = list.remove(at: from)
        list.insert(d, at: min(to, list.count))
        save()
    }

    func rename(_ code: String, to alias: String) {
        guard let i = list.firstIndex(where: { $0.code == code }) else { return }
        list[i].alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    /// 点一下菜单里的「封面」：换到下一档并立刻存盘（桌面端 `nextCover` + `writeCover` 的同一步）
    @discardableResult
    func cycleCover(_ code: String) -> CoverKind? {
        guard let i = list.firstIndex(where: { $0.code == code }) else { return nil }
        list[i].cover = list[i].cover.next
        save()
        return list.first { $0.code == code }?.cover
    }

    func remove(_ code: String) {
        if let i = list.firstIndex(where: { $0.code == code }) {
            removed = (list[i], i)
            list.remove(at: i)
        } else {
            list.removeAll { $0.code == code }
        }
        save()
    }

    /// 撤销移除：插回它原来那一格，不再追加到末尾
    func restore(_ d: SavedDevice) {
        list.removeAll { $0.code == d.code }
        if let r = removed, r.device.code == d.code {
            list.insert(d, at: min(r.index, list.count))
        } else {
            list.append(d)
        }
        removed = nil
        save()
    }

    func clear() {
        list = []
        removed = nil
        save()
    }

    /// 存盘：`list` 的数组顺序就是显示顺序，原样写下去，**不再排序**。
    /// （原来这里带一次 `sort { lastConnected }`，改名、换封面、连接这些动作都会顺手把顺序重排一遍）
    private func save() { SharedStore.write(file, list) }
}
