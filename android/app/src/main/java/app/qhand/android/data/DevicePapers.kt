package app.qhand.android.data

import android.content.Context
import android.graphics.BitmapFactory
import android.util.AtomicFile
import android.util.Base64
import android.util.Log
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.io.File
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * 被控端报上来的桌面壁纸缩略图：那台电脑真实的那张桌面背景，首页的设备卡封面用它。
 *
 * 壁纸跟着会话走：连上之后被控端发一次缩略图（`SessionEvent::Wallpaper`，base64 的 JPEG，最长边 640），
 * 按控制码记下来，卡片按控制码取。收下来的图同时写一份到 `filesDir/papers/`：
 * 只在内存里存的话，进程被系统回收之后壁纸就没了——设备列表还在、封面却是空的，
 * 看着就是「壁纸没存住」。启动时（见 [init]）把盘上那份读回来，之后由下一次连接的新缩略图覆盖。
 * 和 iOS `DevicePapers`、桌面端 `client/src/lib/wallpaper.ts` 同一个做法。
 *
 * 事件在会话的轮询线程上到达（不是主线程），所以这里用 `StateFlow` 而不是 Compose 的 `mutableStateMapOf`。
 */
object DevicePapers {
    /** 最多记几台：连着连很多台时别一直往上涨（盘上也只留这么多张） */
    private const val MAX = 16

    /** 存在应用自己的数据目录下：卸载时系统一并删掉（见 `Stores.kt` 里的 `JsonFile`） */
    private const val DIR = "papers"

    private val lock = Any()
    private val order = ArrayDeque<String>()
    private val _papers = MutableStateFlow<Map<String, ImageBitmap>>(emptyMap())

    /** 存盘的目录；[init] 之前是 null（写不了盘，只记内存） */
    @Volatile
    private var dir: File? = null

    /** 某台电脑的壁纸；没连过、或者对方取不到壁纸时没有 */
    val papers: StateFlow<Map<String, ImageBitmap>> = _papers

    /** 应用启动时调一次（见 `QhandApp.onCreate`）：定下存盘目录，并把上次存的壁纸读回来 */
    fun init(context: Context) {
        val d = File(context.filesDir, DIR)
        d.mkdirs()
        dir = d
        // 按修改时间从旧到新：这就是上次「最久没连 → 刚连过」的顺序
        val files = d.listFiles()
            ?.filter { it.isFile && it.name.endsWith(".jpg") }
            ?.sortedBy { it.lastModified() }
            ?: emptyList()
        if (files.isEmpty()) return
        synchronized(lock) {
            val next = _papers.value.toMutableMap()
            for (f in files) {
                val key = runCatching { URLDecoder.decode(f.name.removeSuffix(".jpg"), "UTF-8") }.getOrNull()
                if (key.isNullOrEmpty() || order.contains(key)) continue
                val bytes = runCatching { f.readBytes() }.getOrNull() ?: continue
                val bitmap = runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) }.getOrNull()
                    ?: continue
                order.addLast(key)
                next[key] = bitmap.asImageBitmap()
            }
            // 盘上比上限还多（上限调小过、或者留着旧版本的文件）：先删最旧的那几张
            while (order.size > MAX) {
                val oldest = order.removeFirst()
                next.remove(oldest)
                forget(oldest)
            }
            _papers.value = next
        }
    }

    /** 记下某台电脑的壁纸（`image` 是 base64 的 JPEG） */
    fun remember(code: String, image: String) {
        if (code.isEmpty() || image.isEmpty()) return
        val bytes = runCatching { Base64.decode(image, Base64.DEFAULT) }.getOrNull() ?: return
        val bitmap = runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) }.getOrNull() ?: return
        val scaled = bitmap.asImageBitmap()
        // 存盘：写的就是收下来那份 JPEG 字节，不解码、不重压（几十 KB，放在会话线程上也够快）
        save(code, bytes)
        synchronized(lock) {
            // 先删再塞：刚连过的排到最后，被挤掉的是最久没连的那台
            order.remove(code)
            order.addLast(code)
            val next = _papers.value.toMutableMap()
            next[code] = scaled
            while (order.size > MAX) {
                val oldest = order.removeFirst()
                next.remove(oldest)
                forget(oldest)
            }
            _papers.value = next
        }
    }

    /** 盘上的文件名：键是控制码，可能带空格，所以过一遍 URL 编码（`+`、`%` 在文件名里都合法） */
    private fun nameOf(key: String): String =
        runCatching { URLEncoder.encode(key, "UTF-8") }.getOrDefault(key) + ".jpg"

    private fun fileOf(key: String): File? = dir?.let { File(it, nameOf(key)) }

    private fun save(key: String, bytes: ByteArray) {
        val file = fileOf(key) ?: return
        val af = AtomicFile(file)
        // startWrite 自己也可能抛（目录没了、磁盘满）：别让它在会话线程上把进程带走
        val out = runCatching { af.startWrite() }.getOrElse {
            Log.w("qhand", "can't open the wallpaper file of $key: $it")
            return
        }
        try {
            out.write(bytes)
            af.finishWrite(out)
        } catch (e: Exception) {
            af.failWrite(out)
            Log.w("qhand", "can't write the wallpaper of $key: $e")
        }
    }

    private fun forget(key: String) {
        val file = fileOf(key) ?: return
        runCatching { AtomicFile(file).delete() }
    }
}
