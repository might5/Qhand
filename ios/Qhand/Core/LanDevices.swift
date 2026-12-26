import Foundation
import Observation

/// 局域网里看得见的一台（首页“附近”里的一行，Rust 的 `crate::lan::Device`）。
/// 和 Android 的 `LanDevice.kt`、桌面端的 `lan::Device` 是同一份数据
struct LanDevice: Identifiable, Equatable {
    /// 设备指纹（`fp8`）：列表的稳定身份
    let id: String
    let name: String
    let os: String
    /// `IP:端口`（直连时原样交给 `connectLan`）
    let addr: String
    /// 对方现在接受连接
    let accepting: Bool
    /// 对方正被别的控制端用着
    let busy: Bool

    /// 显示用的名字：对方没报名就退回地址
    var title: String { name.isEmpty ? addr : name }

    /// 能不能点：对方接受连接、而且没被别人占着
    var connectable: Bool { accepting && !busy }
}

extension LanDevice {
    init?(_ j: JSON) {
        guard let addr = j.str("addr"), !addr.isEmpty else { return nil }
        id = j.str("id") ?? addr
        name = j.str("name") ?? ""
        os = j.str("os") ?? ""
        self.addr = addr
        accepting = j.bool("accepting")
        busy = j.bool("busy")
    }

    static func list(_ a: [Any]?) -> [LanDevice] { (a ?? []).compactMap { ($0 as? JSON).flatMap(LanDevice.init) } }

    /// 配对码对话框里拿地址和名字把这一台重建出来（请求里只留了这两样，不需要再发现一次）
    init(addr: String, name: String) {
        id = addr
        self.name = name
        os = ""
        self.addr = addr
        accepting = true
        busy = false
    }
}

/// 局域网直连记下的对方公钥：按地址（`ip:端口`）存。
/// 局域网没有控制码这个"身份"，被控端认的是配对时留下的公钥；不按地址记住它，
/// 每次点“附近”里同一台都要重新输配对码（而且锁屏密码也没处落进钥匙串）。
/// 只在局域网里用：地址换了就当新设备，重新认一次；对方重装过则报 `hostKeyChanged`，
/// 用户输一次配对码就换掉旧的那枚（见 `AppModel.connectLan(forgetKey:)`）
final class LanKeyStore {
    private var map: [String: String] = [:]
    private let file = "lan_keys.json"

    init() { map = SharedStore.read(file, as: [String: String].self) ?? [:] }

    func get(_ addr: String) -> String? {
        guard let k = map[addr], !k.isEmpty else { return nil }
        return k
    }

    func set(_ addr: String, _ key: String?) {
        let k = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty { map.removeValue(forKey: addr) } else { map[addr] = k }
        SharedStore.write(file, map)
    }

    func forget(_ addr: String) { set(addr, nil) }

    func clear() {
        map = [:]
        SharedStore.write(file, map)
    }
}

/// 局域网里连接成功过的一台（首页「附近」的第二档）：只手记连接成功的设备，
/// 发现层过期、或者对方暂时不在同一网络里，它也留在列表上，只是标成不在线。
/// 和 Android 的 `LanSeenStore`、桌面端的 `lib/lanSeen.ts` 是同一份数据
struct LanSeen: Codable, Identifiable, Equatable {
    /// 设备指纹（`fp8`）：和发现列表同一个身份，重启不会变
    let id: String
    var name: String
    var os: String
    /// 最后一次连上的 `IP:端口`：发现层没给出地址时，点它照这个地址连
    var addr: String
    /// 最后一次连上的时间（毫秒），列表按它倒序
    var lastSeen: Double

    var title: String { name.isEmpty ? addr : name }

    /// 现在没被发现到时的行内容：照存档拼一台出来（`accepting`/`busy` 都当不能连，行上标"不在线"）
    var offlineDevice: LanDevice {
        LanDevice(id: id, name: name, os: os, addr: addr, accepting: false, busy: false)
    }
}

/// 「附近」里连接成功过的设备（`lan_seen.json`）：口径是"只收连接成功过的"——
/// 光是出现在发现列表里不算，握过手才记一笔（见 `RemoteSession.onHello`）。
/// 记下来之后卡片不会因为发现层 20 秒过期而消失；用户自己移除才走 `forget`
@Observable
final class LanSeenStore {
    private var map: [String: LanSeen] = [:]
    @ObservationIgnored private let file = "lan_seen.json"

    init() { map = SharedStore.read(file, as: [String: LanSeen].self) ?? [:] }

    /// 连接成功：按设备指纹 upsert，顺手把名字、系统、地址更新成这次握手拿到的
    func seen(id: String, name: String, os: String, addr: String, at: Date = Date()) {
        let key = id.isEmpty ? addr : id
        guard !key.isEmpty else { return }
        // 同一台（指纹相同，或者地址相同）以前留下的旧条目一起并掉，不留重复项
        let old = map[key] ?? map.values.first { $0.addr == addr }
        map.values.filter { $0.id != key && $0.addr == addr }.forEach { map.removeValue(forKey: $0.id) }
        map[key] = LanSeen(id: key, name: name.isEmpty ? (old?.name ?? "") : name,
                           os: os.isEmpty ? (old?.os ?? "") : os, addr: addr,
                           lastSeen: at.timeIntervalSince1970 * 1000)
        SharedStore.write(file, map)
    }

    /// 最近连过的在前面（首页「附近」直接读它，删掉一台界面立刻跟着变）
    var items: [LanSeen] { map.values.sorted { $0.lastSeen > $1.lastSeen } }

    func forget(_ id: String) {
        guard map.removeValue(forKey: id) != nil else { return }
        SharedStore.write(file, map)
    }

    /// 移除之后后悔了：照原样放回去（撤销用，见首页「附近」的 left-slide 移除）
    func restore(_ s: LanSeen) {
        map[s.id] = s
        SharedStore.write(file, map)
    }

    var isEmpty: Bool { map.isEmpty }
}
