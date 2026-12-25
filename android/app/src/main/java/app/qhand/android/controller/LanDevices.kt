package app.qhand.android.controller

import org.json.JSONArray

/**
 * 局域网里看得见的一台设备（首页"附近"）。对应 Rust 的 `qhand_mobile::lan::Device`，
 * 字段名和桌面端 `client/src-tauri/src/lan.rs` 的 `Device` 一样。
 *
 * 这些设备**没有控制码**：点一下就用 [addr] 直连（见 [Commands.connectLan]），不经过服务器。
 */
data class LanDevice(
    /** 端到端身份的公钥指纹（十六进制）：同一台设备换了 IP 也还是它 */
    val id: String,
    val name: String,
    val os: String,
    /** `IP:端口`，直连用它 */
    val addr: String,
    /** 它说"可以连我"（那台开着被控端，也不是别的控制端正在用） */
    val accepting: Boolean,
    /** 正被别的控制端用着 */
    val busy: Boolean,
) {
    val title: String get() = name.ifBlank { addr }

    companion object {
        fun list(a: JSONArray?): List<LanDevice> {
            if (a == null) return emptyList()
            return (0 until a.length()).mapNotNull { i ->
                val o = a.optJSONObject(i) ?: return@mapNotNull null
                val addr = o.optString("addr")
                if (addr.isBlank()) return@mapNotNull null
                LanDevice(
                    id = o.optString("id"),
                    name = o.optString("name"),
                    os = o.optString("os"),
                    addr = addr,
                    accepting = o.optBoolean("accepting", false),
                    busy = o.optBoolean("busy", false),
                )
            }
        }
    }
}
