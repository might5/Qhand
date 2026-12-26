package app.qhand.android

import android.app.Application
import android.app.UiModeManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import app.qhand.android.controller.ControllerClient
import app.qhand.android.controller.RemoteSession
import app.qhand.android.core.CrashLog
import app.qhand.android.core.Multicast
import app.qhand.android.core.Native
import app.qhand.android.data.DevicePapers
import app.qhand.android.data.DeviceStore
import app.qhand.android.data.LanKeyStore
import app.qhand.android.data.LanSeenStore
import app.qhand.android.data.GameStore
import app.qhand.android.data.HostCodeStore
import app.qhand.android.data.PairingStore
import app.qhand.android.data.Settings
import app.qhand.android.data.SettingsStore
import app.qhand.android.host.HostService
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

class QhandApp : Application() {
    lateinit var settings: SettingsStore
        private set
    lateinit var devices: DeviceStore
        private set
    /** 局域网直连按地址记下的对方公钥：下次点"附近"里同一台就不用再输配对码 */
    lateinit var lanKeys: LanKeyStore
    /** 「附近」里连接成功过的设备：发现层过期后卡片也不消失，改成标"不在线"（口径：只收连成功过的） */
    lateinit var lanSeen: LanSeenStore
        private set
    lateinit var hostCodes: HostCodeStore
        private set
    lateinit var pairing: PairingStore
        private set

    /** 游戏按键的方案（控制电脑时叠在画面上的按钮） */
    lateinit var games: GameStore
        private set
    lateinit var controller: ControllerClient
        private set
    lateinit var clipboard: Clipboard
        private set

    private val _session = MutableStateFlow<RemoteSession?>(null)

    /** 当前的远程会话（同一时间只有一个） */
    val session: StateFlow<RemoteSession?> = _session.asStateFlow()

    override fun onCreate() {
        super.onCreate()
        // 最先装上：之后哪里崩了（包括加载 Rust 库）都记得下来
        CrashLog.install(this)
        instance = this
        Native.init(if (BuildConfig.DEBUG) "debug,quinn=info,rustls=info" else "info,quinn=warn")
        // 局域网发现要收到组播/广播包：先把 Wi-Fi 那把锁拿在手里（见 core/Multicast）
        Multicast.acquire(this)
        settings = SettingsStore(this)
        devices = DeviceStore(this)
        lanKeys = LanKeyStore(this)
        lanSeen = LanSeenStore(this)
        // 首页设备卡的真壁纸（上次连上时被控端发来的缩略图）：把盘上那份读回来，
        // 进程被系统回收之后再打开 App，卡片不用重新连一次也有壁纸（见 DevicePapers.init）
        DevicePapers.init(this)
        hostCodes = HostCodeStore(this)
        pairing = PairingStore(this)
        games = GameStore(this)
        controller = ControllerClient(settings)
        clipboard = Clipboard(this)

        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) = controller.setForeground(true)
            override fun onStop(owner: LifecycleOwner) = controller.setForeground(false)
        })
    }

    /**
     * 连接一台设备（之前的会话会先关掉）。`pairing`：用户输入的配对码（对方要求配对，或者对方的身份变了、
     * 要重新配对：配对码认的就是对方，连上之后记下对方现在的公钥）
     */
    fun startSession(
        code: String,
        viewOnly: Boolean,
        pairing: String? = null,
        forgetKey: Boolean = false,
    ): RemoteSession {
        android.util.Log.i("qhand", "connecting to $code${if (viewOnly) " (view only)" else ""}")
        _session.value?.close()
        val saved = devices.get(code)
        // `forgetKey`：对方的身份变了（重装过 / 换了机器），用户输码认可新身份后扔掉旧公钥，不然永远对不上
        val s = RemoteSession(this, code, saved?.resume, viewOnly, if (forgetKey) null else saved?.hostKey, pairing)
        _session.value = s
        s.start()
        return s
    }

    /**
     * 直连局域网里的一台（首页"附近"，见 [app.qhand.android.controller.LanDevice]）：不经过服务器、没有控制码。
     * 它不进"我的设备"，也不会在对方离线时等它上线——列表本来就在说它还在不在
     */
    fun startLanSession(
        addr: String,
        name: String,
        viewOnly: Boolean = false,
        pairing: String? = null,
        forgetKey: Boolean = false,
        /** 发现层给的设备指纹：连上成功时按它记进「附近」的存档（没有就用地址兜底） */
        peerId: String? = null,
    ): RemoteSession {
        android.util.Log.i("qhand", "connecting to $addr (nearby)")
        _session.value?.close()
        // 按地址记着的对方公钥：有了它同一台就不用再输配对码；`forgetKey`（对方重装过）就扔掉重来
        val key = if (forgetKey) null else lanKeys.get(addr)
        val s = RemoteSession(
            this, code = "", resume = null, viewOnly = viewOnly, hostKey = key, pairing = pairing,
            lanAddr = addr, lanName = name, lanPeerId = peerId,
        )
        _session.value = s
        s.start()
        return s
    }

    fun endSession(s: RemoteSession? = _session.value) {
        s?.close()
        if (s != null && _session.value === s) _session.value = null
    }

    /** 忘掉配对过的控制端：在共享就交给 Rust（它改完发回来再保存），没在共享就直接改保存的 */
    fun forgetPaired() {
        if (!HostService.forgetPaired()) pairing.forget()
    }

    /** 只忘掉这一台配对过的控制端，别的还能免码连 */
    fun forgetPairedKey(key: String) {
        if (!HostService.forgetPairedKey(key)) pairing.forgetOne(key)
    }

    /** 改设置。服务器、证书指纹、本机名称变了要重新连接（清掉第一次连接时记下的指纹也算） */
    fun updateSettings(f: (Settings) -> Settings) {
        val old = settings.value
        settings.update(f)
        val now = settings.value
        // 自适应分辨率的开关变了：马上告诉对方（见 Settings.adaptiveRes）
        if (old.adaptiveRes != now.adaptiveRes) _session.value?.pushAdaptive()
        // HiDPI 开关变了：按新开关重报一次尺寸，对方的补屏跟着重建（见 Settings.hidpi）
        if (old.hidpi != now.hidpi) _session.value?.hidpiChanged()
        val trustReset = old.trustedFp.isNotEmpty() && now.trustedFp.isEmpty()
        if (old.server != now.server || old.fingerprint != now.fingerprint || old.deviceName != now.deviceName || trustReset) {
            endSession()
            controller.restart()
            HostService.restartIfRunning(this)
        }
    }

    companion object {
        lateinit var instance: QhandApp
            private set

        /** 是不是电视（Android TV / Google TV / 电视盒子） */
        fun isTv(context: Context): Boolean {
            val ui = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
            if (ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) return true
            return context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        }
    }
}

/** 本机剪贴板（Android 10 起只有在前台时才读得到） */
class Clipboard(context: Context) {
    private val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    fun read(): String? = runCatching {
        cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
    }.getOrNull()

    fun write(text: String, label: String = "Qhand") {
        runCatching { cm.setPrimaryClip(ClipData.newPlainText(label, text)) }
    }
}
