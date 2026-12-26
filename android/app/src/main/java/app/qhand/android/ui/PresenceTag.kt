package app.qhand.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.qhand.android.R
import app.qhand.android.ui.theme.Home

/**
 * 首页"我的设备"的在线状态多久问一次（和桌面端、iOS 一样，只停在首页时才问）。
 * 手机端（`ui/phone/ConnectTab.kt`）和电视端（`ui/tv/TvActivity.kt`）共用这一档节奏。
 */
const val PRESENCE_EVERY_MS = 12_000L

/** 封面底色上压着的文字阴影（等于桌面端 `.hc-body` 的 text-shadow）：两端封面卡共用一份 */
private val presenceShadow = Shadow(color = Color.Black.copy(alpha = 0.45f), offset = Offset(0f, 1f), blurRadius = 4f)

/**
 * 设备名右端的在线标记：一颗小圆点 + 「在线 / 不在线」（和 iOS `PresenceTag` 同一处、同一套口径）。
 *
 * 封面底色明暗不定，绿色只用在在线：不在线退成六成白，压得住又不抢名称。
 * 卡片整体没有合并语义（名称、副行各自播报），所以这里不屏蔽读屏，「在线 / 不在线」照常念出来。
 *
 * @param fontSize 标记文字的字号：手机端 10.5sp（和副行同档），电视端 12sp（远看要认得出来）
 * @param dot 圆点直径：电视端稍大一号
 */
@Composable
fun PresenceTag(online: Boolean, fontSize: TextUnit = 10.5.sp, dot: Dp = 6.dp) {
    val tint = if (online) Home.nearGreen else Color.White.copy(alpha = 0.62f)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(dot)
                .clip(CircleShape)
                .background(tint),
        )
        Spacer(Modifier.width(4.dp))
        Text(
            stringResource(if (online) R.string.device_online else R.string.device_away),
            fontSize = fontSize,
            color = tint,
            maxLines = 1,
            style = TextStyle(shadow = presenceShadow),
        )
    }
}
