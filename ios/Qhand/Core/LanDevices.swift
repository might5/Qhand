import Foundation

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
}
