import Foundation
import Observation
import UIKit

/// 整个应用的状态：设置、我的设备、与服务器的连接、当前的远程会话、本机的共享状态
@Observable
final class AppModel {
    static let shared = AppModel()

    var settings: AppSettings {
        didSet { if settings != oldValue { settings.save() } }
    }

    let devices = DeviceStore()
    /// 局域网直连按地址记下的对方公钥：下次点“附近”里同一台就不用再输配对码
    let lanKeys = LanKeyStore()
    /// 「附近」里连接成功过的设备：发现层过期后卡片也不消失，改成标"不在线"（口径：只收连成功过的）
    let lanSeen = LanSeenStore()
    let games = GameStore()
    @ObservationIgnored private(set) var controller: ControllerClient!

    /// 当前的远程会话（同一时间一个，和 Android 一样）
    var session: RemoteSession? {
        didSet {
            guard session !== oldValue else { return }
            // 换了会话（重连成功、旧会话已结束换新的）也要同步一次画面：
            // 只靠 `showingSession` 的 didSet 会漏掉「true → true」这种值没变的情形，
            // 那时新会话的画面永远推不出来 —— 表现就是「设备在首页、点了不进控制页」
            DispatchQueue.main.async { [self] in SessionPresenter.sync(self) }
        }
    }
    /// 远程画面全屏显示着
    var showingSession = false {
        didSet {
            session?.setHidden(!showingSession)
            // 在这里推出 / 收回远程画面，不能靠 SwiftUI 的 onChange：远程画面是 .fullScreen 弹出的，
            // 下面的 SwiftUI 视图被移出窗口、不再更新，回到首页和断开时 onChange 不会触发。
            // 放到下一轮：session 和 showingSession 都改完了再同步
            DispatchQueue.main.async { [self] in SessionPresenter.sync(self) }
        }
    }
    /// 首页正在连接的控制码（按钮上转圈），以及连接失败的原因
    var connectingCode: String?
    /// 正在连的局域网设备（首页“附近”里的 `LanDevice.addr`）：没有控制码，连接中的那行靠它认自己
    var connectingLan: String?
    var connectError: String?
    /// 对方要求配对码：弹出对话框
    var pairingFor: PairingRequest?
    /// 广播扩展的实时状态
    var hostLive: HostLive?
    var toast: Toast?
    /// 首页右上角齿轮打开的设置页
    var showSettings = false
    /// 会话里的「游戏按键」页（开关 / 布局 / 编辑）要在远程画面上弹，设置页自己弹不出来，
    /// 所以由会话注册、设置页调用。没有会话时是 nil（设置页那一行就不显示）
    @ObservationIgnored var openGameKeys: (() -> Void)?

    struct PairingRequest: Identifiable {
        var code: String
        /// 局域网直连来的请求没有控制码，答案得凭地址交回同一条路（见 `PairingSheet.submit`）
        var lanAddr: String? = nil
        var lanName: String = ""
        var problem: Problem
        var id: String { (lanAddr ?? code) + problem.kind }
    }

    /// 纯提示（不用点）：需要人点一下的一律走 `Prompt` / 系统 `.alert`
    struct Toast: Equatable, Identifiable {
        var text: String
        var id = UUID()
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    /// 需要人点一下才往下走的提示（超时重试、撤销删除、保存文件）。
    /// 以前这类提示复用底部自绘的提示条 + 一颗「操作」按钮，现在交给系统 `.alert`：
    /// alert 只做「说一句 + 一个动作」，正好是这几个场景，按钮层级和语法由系统负责
    struct Prompt: Identifiable {
        var title: String
        var message: String? = nil
        var primary: String
        var secondary: String? = nil
        var id = UUID()
        var run: () -> Void
    }

    var prompt: Prompt?

    /// 弹一个系统 alert；主按钮（`primary`）执行 `action`，另一个按钮是取消
    func ask(_ title: String, message: String? = nil, primary: String,
             secondary: String? = L.t("cancel"), _ action: @escaping () -> Void) {
        prompt = Prompt(title: title, message: message, primary: primary, secondary: secondary, run: action)
    }

    /// 兜底轮询 `hostLive` 的那颗一次性 Timer（见 `scheduleLiveWatch`）
    @ObservationIgnored private var liveWatch: Timer?

    /// 连接看门狗：从开始连，到第一帧画面真正上屏，最多等这么久（秒）。
    /// 三端同一口径（Android 见 `SessionActivity` 的 `SESSION_TIMEOUT_MS`，桌面端见 `session.ts` 的
    /// `CONNECT_TIMEOUT_MS`）。原来这段时间是「等 12 秒就把一堆可能的原因贴到转圈上」、
    /// 「过场自己 8 秒撤掉」—— 人还没放弃，界面先宣判失败。现在一律不提前说话，到点才收手：
    /// 20 秒留出弱网握手 + 被控端唤醒 + 首帧编码的余量，超过它就不是"慢"，是"没了"
    static let connectTimeout: TimeInterval = 20
    @ObservationIgnored private var connectWatchdog: Timer?
    @ObservationIgnored private var connectStartedAt: Date?
    /// 超时之后点「重试」要用同一组参数再连一次
    @ObservationIgnored private var connectArgs: (code: String, pairing: String?, forgetKey: Bool, unlock: String?, lan: LanDevice?)?

    private init() {
        settings = AppSettings.load()
        controller = ControllerClient(settings: { AppModel.shared.settings }, learnTrust: { server, fp in
            AppModel.shared.settings.trustServer = server
            AppModel.shared.settings.trustFp = fp
        })
        hostLive = HostLive.load()
        IPC.observe(IPC.hostLive) { [weak self] in self?.hostLive = HostLive.load() }
        // 扩展被系统停掉时来不及说：隔一会儿看一下状态是不是太旧了
        scheduleLiveWatch()
    }

    /// 排下一次兜底轮询。
    ///
    /// 主刷新路径是上面那条 Darwin 通知，这里只补"扩展被系统停了、来不及说"的情况。
    /// 间隔跟着状态走：`isLive` 的判据本身就是 `updated` 在 6 秒内（见 `HostLive`），
    /// 所以活着的时候用 2 秒（刚被停掉要尽快反映到界面），其余 6 秒——
    /// 静止时没必要每 2 秒唤醒一次主线程去读一个不会变的值。
    ///
    /// 用一次性 `Timer` 在自己回调里重排，是因为 `repeats: true` 的间隔定死，改不了。
    private func scheduleLiveWatch() {
        let interval: TimeInterval = (hostLive?.isLive == true) ? 2 : 6
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            let live = HostLive.load()
            if live != self.hostLive { self.hostLive = live }
            self.scheduleLiveWatch()
        }
        // 允许系统把它往后挪一点，好和别的唤醒合并
        timer.tolerance = interval / 4
        // `.common`：拖表、滚列表时照常到点
        RunLoop.main.add(timer, forMode: .common)
        liveWatch = timer
    }

    static func deviceName(_ s: AppSettings) -> String {
        let n = s.deviceName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? UIDevice.current.name : n
    }

    static var osName: String {
        let d = UIDevice.current
        let name = d.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        return "\(name) \(d.systemVersion)"
    }

    static var version: String { (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0" }

    func show(_ text: String) {
        toast = Toast(text: text)
    }

    // ───────────────────────────── 远程会话 ─────────────────────────────

    /// 连接一台设备（首页输入的控制码、我的设备、配对码对话框）。连接过程留在首页，连上了才进入远程画面
    func connect(code: String, pairing: String? = nil, forgetKey: Bool = false, unlock: String? = nil) {
        if let s = session {
            if s.code == code, pairing == nil, s.phase.isActive {
                if s.phase == .live { showCurrentSession() }
                return
            }
            s.close()
            session = nil
        }
        let saved = devices.get(code)
        let s = RemoteSession(app: self, code: code, resume: saved?.resume.isEmpty == false ? saved?.resume : nil,
                              hostKey: forgetKey ? nil : saved?.hostKey, pairing: pairing, unlock: unlock)
        session = s
        connectingCode = code
        connectingLan = nil
        connectError = nil
        s.onPhase = { [weak self, weak s] phase in
            guard let self, let s, self.session === s else { return }
            self.onPhase(s, phase)
        }
        s.start()
        armConnectWatchdog((code, pairing, forgetKey, unlock, nil))
    }

    /// 连局域网里的一台（首页“附近”）：没有控制码、也没有服务器那一步，直接连它的地址。
    /// 连上之后和别的会话一样进入远程画面；它不写进“我的设备”（下次还在“附近”里点）。
    /// `pairing`：对方要配对或认不出我们时，把配对码带给被控端；`forgetKey`：对方公钥换了（重装过），扔掉记下的再连
    func connectLan(_ d: LanDevice, pairing: String? = nil, forgetKey: Bool = false, unlock: String? = nil) {
        session?.close()
        session = nil
        showingSession = false
        stopConnectWatchdog()
        let key = forgetKey ? nil : lanKeys.get(d.addr)
        let s = RemoteSession(app: self, code: "", resume: nil, hostKey: key, pairing: pairing,
                              lanAddr: d.addr, lanName: d.title, lanPeerId: d.id, unlock: unlock)
        session = s
        connectingCode = nil
        connectingLan = d.addr
        connectError = nil
        s.onPhase = { [weak self, weak s] phase in
            guard let self, let s, self.session === s else { return }
            self.onPhase(s, phase)
        }
        s.start()
        armConnectWatchdog(("", pairing, forgetKey, unlock, d))
    }

    /// 开始数秒：连上、看到第一帧、或者进入明确的失败 / 离线等待，都会把它撤掉
    private func armConnectWatchdog(_ args: (code: String, pairing: String?, forgetKey: Bool, unlock: String?, lan: LanDevice?)) {
        connectWatchdog?.invalidate()
        connectArgs = args
        connectStartedAt = Date()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.connectWatchdogTick() }
        RunLoop.main.add(t, forMode: .common)
        connectWatchdog = t
    }

    private func stopConnectWatchdog() {
        connectWatchdog?.invalidate()
        connectWatchdog = nil
        connectStartedAt = nil
    }

    private func connectWatchdogTick() {
        guard let s = session, let started = connectStartedAt else { stopConnectWatchdog(); return }
        // 第一帧上屏就算连上了：后面掉线归重连那套逻辑管，不再算"连接超时"。
        // decoder 要等握手成功才建（`RemoteSession.decoder` 是隐式解包），连接阶段得先判空
        if let d = s.decoder, d.framesShown > 0 { stopConnectWatchdog(); return }
        switch s.phase {
        case .waitingHost, .failed, .ended, .closed:
            // 对方离线有它自己那层提示和「重试」，失败 / 结束也已经说清楚了：都不再叠加超时
            stopConnectWatchdog()
            return
        default:
            break
        }
        guard Date().timeIntervalSince(started) >= Self.connectTimeout else { return }
        connectTimedOut(s)
    }

    /// 到点还是一次画面都没等到：停下动画、断开连接，给一次提示 + 重试入口。
    /// 这是整条连接流程里唯一会主动放弃的地方 —— 前面不再有任何"提前宣判"
    private func connectTimedOut(_ s: RemoteSession) {
        stopConnectWatchdog()
        guard session === s else { return }
        let args = connectArgs
        s.close()
        session = nil
        showingSession = false
        connectingCode = nil
        connectingLan = nil
        connectError = nil
        ask(L.t("connect_timeout"), primary: L.t("retry")) { [weak self] in
            guard let self, let a = args else { return }
            if let d = a.lan { self.connectLan(d, pairing: a.pairing, forgetKey: a.forgetKey, unlock: a.unlock) } else { self.connect(code: a.code, pairing: a.pairing, forgetKey: a.forgetKey, unlock: a.unlock) }
        }
    }

    private func onPhase(_ s: RemoteSession, _ phase: RemoteSession.Phase) {
        switch phase {
        case .live:
            connectingCode = nil
            connectingLan = nil
            showingSession = true
        case .waitingHost:
            // 我的设备里的设备不在线：等它上线（卡片上显示“对方不在线 · 上线后自动连接”）
            connectingCode = nil
            connectingLan = nil
        case .failed(let p):
            connectingCode = nil
            connectingLan = nil
            session = nil
            showingSession = false
            if p.needsPairing {
                pairingFor = PairingRequest(code: s.code, lanAddr: s.lanAddr, lanName: s.lanName, problem: p)
            } else {
                connectError = Messages.problem(p)
            }
        case .ended(let p):
            if !showingSession {
                session = nil
                connectError = Messages.problem(p)
            }
        case .closed:
            if session === s { session = nil }
            connectingCode = nil
            connectingLan = nil
        default: break
        }
    }

    /// 把当前会话的画面推到屏幕上（点首页设备卡走这里）。
    ///
    /// 不能直接写 `showingSession = true`：它本来就是 true 时赋值不触发 `didSet`，
    /// 而画面完全可能不在屏上（典型：会话页被一张正在关闭的 sheet 顺手收走了，
    /// 或者上一次 `sync` 恰好撞上窗口不可用），那时点设备卡就成了「点了没反应」。
    /// 这里强制再同步一次，`SessionPresenter.sync` 自己幂等，重复调用无副作用
    func showCurrentSession() {
        showingSession = true
        session?.setHidden(false)
        DispatchQueue.main.async { [self] in SessionPresenter.sync(self) }
    }

    /// 关掉当前会话（断开、取消等待）
    func closeSession() {
        session?.close()
        session = nil
        showingSession = false
        connectingCode = nil
        connectingLan = nil
    }

    #if DEBUG
    /// 开发用：不连接也把会话页摆出来（`-QhandDockPreview 1`），用来截图核对 Dock 摆在哪
    ///
    /// 没有画面（phase 还是 idle），但 Dock、过场、安全区、画面让位都是真的那一套布局，
    /// 量 Dock 与首页标签栏对不对得齐就靠它 —— 不用真连一台被控端，也就不会去搬谁的窗口
    func previewSessionForLayout() {
        let s = RemoteSession(app: self, code: "000000", resume: nil, hostKey: nil, pairing: nil)
        session = s
        showingSession = true
        DispatchQueue.main.async { [self] in SessionPresenter.sync(self) }
    }
    #endif

    /// 链接：`qhand://connect/123456?pairing=654321`（分享控制码时可以发这样的链接，点一下就连）
    func open(_ url: URL) {
        guard url.scheme == "qhand", url.host == "connect" || url.host == "c" else { return }
        let code = Code.parse(url.lastPathComponent) ?? Code.find(url.absoluteString)
        guard let code else { return }
        let pairing = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "pairing" }?.value
            .flatMap { $0.count == 6 && $0.allSatisfy(\.isNumber) ? $0 : nil }
        connect(code: code, pairing: pairing)
    }

    // ───────────────────────────── 共享本机 ─────────────────────────────

    var sharing: Bool { hostLive?.isLive == true }

    /// 更换控制码（没在共享时：下次共享时分配新的；配对码也换一个、配对过的全部忘掉）
    func newHostCode() {
        if sharing {
            HostCommand.send("newCode")
        } else {
            SavedHostCode.clear()
            PairingFile.reset()
            show(L.t("settings_code_reset"))
        }
    }

    func forgetPaired() {
        if sharing { HostCommand.send("forgetPaired") } else { PairingFile.forgetPaired() }
    }

    /// 只忘掉这一台配对过的控制端（`key` 是公钥的十六进制），别的还能免码连
    func forgetPairedKey(_ key: String) {
        if sharing { HostCommand.send("forgetPairedKey", arg: key) } else { PairingFile.forgetOne(key) }
    }
}
