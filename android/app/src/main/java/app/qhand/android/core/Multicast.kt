package app.qhand.android.core

import android.content.Context
import android.net.wifi.WifiManager
import android.util.Log

/**
 * Wi-Fi 的组播/广播接收锁（MulticastLock）。
 *
 * Android 的 Wi-Fi 省电默认会把组播和广播包滤掉（屏幕熄灭之后尤其明显），而局域网发现靠的正是
 * 这两种包：mDNS 的公告（`_qhand._tcp`）和 UDP 广播（见 Rust 端的 `discover`）。不拿这把锁的话，
 * 别人可能在连接页里一直不出现，或者自己收不到别人的查询。
 *
 * 拿一次、整个进程持有：被控端在后台共享、控制端在连接页停留都要用，退出进程时系统自动释放。
 */
object Multicast {
    private var lock: WifiManager.MulticastLock? = null

    /** 应用启动时调一次（见 `QhandApp.onCreate`）。没有 Wi-Fi（比如电视插网线）时什么也不做 */
    fun acquire(context: Context) {
        if (lock != null) return
        lock = runCatching {
            val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                ?: return@runCatching null
            wifi.createMulticastLock("qhand-lan")?.apply {
                // 不计数：将来再加人拿锁也不会把这一次抵掉
                setReferenceCounted(false)
                acquire()
            }
        }.onFailure { Log.w("qhand", "can't take the multicast lock: $it") }.getOrNull()
        if (lock == null) Log.i("qhand", "no multicast lock: LAN discovery may miss announcements")
    }

    /** 确定不再需要时放掉（正常退出不用管，进程结束系统会收回去） */
    fun release() {
        runCatching { lock?.takeIf { it.isHeld }?.release() }
        lock = null
    }
}
