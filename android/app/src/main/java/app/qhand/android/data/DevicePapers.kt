package app.qhand.android.data

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * 被控端报上来的桌面壁纸缩略图：那台电脑真实的那张桌面背景，首页的设备卡封面用它。
 *
 * 和桌面端 `client/src/lib/wallpaper.ts` 同一个做法：壁纸跟着会话走——连上之后被控端发一次缩略图
 * （`SessionEvent::Wallpaper`，base64 的 JPEG，最长边 640），按控制码存在内存里，卡片按控制码取。
 * 不写进本机设备列表：一张图几十 KB，丢了也没什么，下次连上就有，卡片退回该系统的渐变底。
 *
 * 事件在会话的轮询线程上到达（不是主线程），所以这里用 `StateFlow` 而不是 Compose 的 `mutableStateMapOf`。
 */
object DevicePapers {
    /** 最多记几台：连着连很多台时别一直往上涨 */
    private const val MAX = 16

    private val lock = Any()
    private val order = ArrayDeque<String>()
    private val _papers = MutableStateFlow<Map<String, ImageBitmap>>(emptyMap())

    /** 某台电脑的壁纸；没连过、或者对方取不到壁纸时没有 */
    val papers: StateFlow<Map<String, ImageBitmap>> = _papers

    /** 记下某台电脑的壁纸（`image` 是 base64 的 JPEG） */
    fun remember(code: String, image: String) {
        if (code.isEmpty() || image.isEmpty()) return
        val bytes = runCatching { Base64.decode(image, Base64.DEFAULT) }.getOrNull() ?: return
        val bitmap = runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) }.getOrNull() ?: return
        val scaled = bitmap.asImageBitmap()
        synchronized(lock) {
            // 先删再塞：刚连过的排到最后，被挤掉的是最久没连的那台
            order.remove(code)
            order.addLast(code)
            val next = _papers.value.toMutableMap()
            next[code] = scaled
            while (order.size > MAX) {
                next.remove(order.removeFirst())
            }
            _papers.value = next
        }
    }
}
