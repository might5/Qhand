package app.qhand.android.ui.session

import androidx.annotation.StringRes
import app.qhand.android.R
import app.qhand.android.controller.RemoteSession

/**
 * 画面走的那条路对应的文案（HUD 与菜单里的统计行共用）。
 *
 * 被控端报的 `Stats.direct` 只分「直连 / 中转」两种：中转之外又打通了一条直连是 true，
 * 只有中转上那一条就是 false。局域网直连（[RemoteSession.lanAddr] 不为空）走的是
 * `establish_lan`，两端之间从头到尾只有这一条局域网 QUIC 连接，帧全是从它上面来的，
 * 因此 `direct` 恒为 false——只按 direct 判断就会把这条连接显示成「中转」，
 * 而实际一个字节都没经过服务器。所以局域网会话单独成一态，和桌面端的
 * 「局域网直连」、iOS 的 `bar_lan` 同一口径。
 */
@StringRes
internal fun pathLabel(session: RemoteSession, direct: Boolean, hud: Boolean = false): Int = when {
    session.lanAddr != null -> if (hud) R.string.hud_path_lan else R.string.path_lan
    direct -> if (hud) R.string.hud_path_direct else R.string.path_direct
    else -> if (hud) R.string.hud_path_relayed else R.string.path_relayed
}
