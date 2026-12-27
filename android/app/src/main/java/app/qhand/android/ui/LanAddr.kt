package app.qhand.android.ui

/**
 * 手动输入的局域网地址（电视「＋」弹窗的地址模式用它，手机端同一个入口也复用）。
 *
 * Rust 端 `lan::resolve` 只认 `host:port`（注释写死「局域网入口的端口随系统分配，得带上」，
 * 见 `crates/qhand-mobile/src/lan.rs`），所以这里把用户输入的一行字规整成它认的样子：
 * 只写 IP 补默认端口、IPv6 补方括号；其余写错的一律返回 null，让界面当场说"地址写得不对"，
 * 不必等连一轮才从 Rust 那边拿到英文的 `bad address`——"填错了"和"连不上"是两件事，
 * 前者改地址，后者查对方的设置。
 */
object LanAddr {
    /** 没写端口时补的那个：和桌面端 `DEFAULT_LAN_PORT`、iOS 的 `defaultLanPort` 是同一个数 */
    const val DEFAULT_PORT = 60000

    /** 输入长度上限：最长的 IPv6（39 位）加方括号、再加 5 位端口还留了余量 */
    const val MAX_LENGTH = 48

    /**
     * 返回 Rust 端认的 `host:port`；格式不对返回 null。
     * 空、带空白（复制来的 `adb connect 192.168.1.5:5555`）、带路径的都算填错
     */
    fun parse(raw: String): String? {
        val text = raw.trim()
        if (text.isEmpty() || text.length > MAX_LENGTH) return null
        if (text.any { it.isWhitespace() || it == '/' }) return null

        // 方括号写法：IPv6 带不带端口都认（`[fe80::1]` → `[fe80::1]:60000`）
        if (text.startsWith("[")) {
            val close = text.indexOf(']')
            if (close <= 1) return null
            val host = text.substring(1, close)
            if (!isV6(host)) return null
            val rest = text.substring(close + 1)
            if (rest.isEmpty()) return "[$host]:$DEFAULT_PORT"
            if (!rest.startsWith(":")) return null
            val port = portOf(rest.substring(1)) ?: return null
            return "[$host]:$port"
        }

        // 不带方括号的 IPv6（`fe80::1`）：冒号不止一个，分不清最后一段是端口还是地址的一部分，
        // 整个当作地址、补默认端口（真要换端口就得写成 `[fe80::1]:60000`）
        if (text.count { it == ':' } > 1) return if (isV6(text)) "[$text]:$DEFAULT_PORT" else null

        val colon = text.indexOf(':')
        val host = if (colon < 0) text else text.substring(0, colon)
        val port = if (colon < 0) DEFAULT_PORT else (portOf(text.substring(colon + 1)) ?: return null)
        if (!isV4(host)) return null
        return "$host:$port"
    }

    /** 端口 1..65535（`0`、`65536` 这种是填错，不是"连不上"） */
    private fun portOf(s: String): Int? {
        if (s.isEmpty() || s.length > 5 || !s.all { it.isDigit() }) return null
        return s.toIntOrNull()?.takeIf { it in 1..65535 }
    }

    /** 点分四段的 IPv4：每段都是 1..3 位的 0..255（`1.2.3`、`1.2.3.4.5` 这种当场拦下） */
    private fun isV4(s: String): Boolean {
        val parts = s.split('.')
        if (parts.size != 4) return false
        return parts.all { p -> p.isNotEmpty() && p.length <= 3 && p.all { it.isDigit() } && p.toInt() <= 255 }
    }

    /** 冒号分隔的 IPv6 字面量（不数段数：字符集和形状对了就交给 Rust 的 `SocketAddr` 去认） */
    private fun isV6(s: String): Boolean = s.isNotEmpty() && s.contains(':') &&
        s.all { it.isDigit() || it == ':' || it == '.' || it in 'a'..'f' || it in 'A'..'F' }
}
