import Foundation
import Observation
import UIKit

/// 控制端与中转服务器的连接（Rust 的 `ControllerService`）：应用在前台、或者有会话时保持连接，
/// 掉线后 Rust 那边自动重连。应用退到后台、也没有会话一段时间后断开，省电。
@Observable
final class ControllerClient {
    private(set) var server: ServerState = .connecting
    /// 设置不完整（没有服务器地址）等启动失败的原因
    private(set) var startError: String?
    /// 局域网里看得见谁（首页“附近”）：发现层一有变化就推过来，见 Rust 的 `lanPeers` 事件。
    /// 和服务器连接无关——没有服务器地址、连不上服务器时它也照常工作
    private(set) var peers: [LanDevice] = []

    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var _handle: Int64 = 0
    @ObservationIgnored private var foreground = false
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var stopWork: DispatchWorkItem?
    @ObservationIgnored private let settings: () -> AppSettings
    @ObservationIgnored private let learnTrust: (String, String) -> Void
    @ObservationIgnored private var hostOnlineHandlers: [UUID: (String) -> Void] = [:]
    @ObservationIgnored private var serverHandlers: [UUID: (ServerState) -> Void] = [:]

    /// 「连接中」的兜底时限：进这一态后最多挂这么久，到点还没落定就按离线显示。
    /// 和 `AppModel.connectTimeout` 那个 20 秒不是一回事（那是远程会话连第一帧的看门狗），
    /// 只是数值取齐，让用户看到的「等 20 秒」是一套耐心
    private static let connectingTimeout: TimeInterval = 20
    /// 兜底计时（`nil` = 没在计时）
    @ObservationIgnored private var connectingDeadline: DispatchWorkItem?

    /// 界面是不是正停在「附近」：只有这时才让发现层去收广播（见 `setLanWatching`）。
    /// 记下来是因为 ctl 会被停掉重建（回前台、会话收尾），`start` 之后要按这个愿望补发一次
    @ObservationIgnored private var lanWatching = false
    /// 局域网这几件事（开关档位、催一次、取列表）排在同一条串行队列上：
    /// 切到「附近」时要先开发现层再取列表，顺序错了先取回来是空表
    @ObservationIgnored private let lanQueue = DispatchQueue(label: "qhand.lan", qos: .utility)
    /// 「在不在线」这条命令单独一条串行队列：它会一直等到服务器回答（最长 5 秒），
    /// 挤在 `lanQueue` 上会把「附近」的列表读取拖慢
    @ObservationIgnored private let lookQueue = DispatchQueue(label: "qhand.look", qos: .utility)

    init(settings: @escaping () -> AppSettings, learnTrust: @escaping (String, String) -> Void) {
        self.settings = settings
        self.learnTrust = learnTrust
    }

    /// 当前的句柄，没有连接（例如设置不对）时为 0
    var handle: Int64 { lock.lock(); defer { lock.unlock() }; return _handle }

    /// 当前的服务器状态（任意线程）
    @ObservationIgnored private var _state: ServerState = .connecting
    var state: ServerState { lock.lock(); defer { lock.unlock() }; return _state }

    func onHostOnline(_ f: @escaping (String) -> Void) -> UUID {
        let id = UUID()
        lock.lock(); hostOnlineHandlers[id] = f; lock.unlock()
        return id
    }

    func onServer(_ f: @escaping (ServerState) -> Void) -> UUID {
        let id = UUID()
        lock.lock(); serverHandlers[id] = f; lock.unlock()
        return id
    }

    func removeHandler(_ id: UUID) {
        lock.lock(); hostOnlineHandlers[id] = nil; serverHandlers[id] = nil; lock.unlock()
    }

    /// 问服务器这几台在不在线（见 Rust 的 `look`）：不发起会话、不唤醒被控端。
    /// 回主线程给在线的那几个控制码；`nil` = 这一轮问不到（没连上服务器 / 超时），界面据此留白。
    ///
    /// 会阻塞等在 Rust 那边（最长 5 秒，见 `ControllerService::look`），所以排在自己的串行队列上：
    /// 既不占主线程，也不挡发现层那条 `lanQueue`
    func look(_ items: [(code: String, resume: String)], done: @escaping (Set<String>?) -> Void) {
        guard !items.isEmpty else { return done(nil) }
        lookQueue.async {
            let h = self.handle
            guard h != 0 else { return DispatchQueue.main.async { done(nil) } }
            // 回的是在线的那几个控制码（数字，和 `Code.format` 一样没有前导零）
            let ok = Json.parse(Native.ctlCall(h, Json.string(Commands.look(items))))?.arr("ok")
            let got: Set<String>? = ok.map { rows in
                Set(rows.compactMap { ($0 as? NSNumber).map { String($0.intValue) } })
            }
            DispatchQueue.main.async { done(got) }
        }
    }

    /// 量一次到中转服务器的往返（毫秒）：借一台有重连凭证的设备去问 `look`，把这一问一答的耗时当成 RTT。
    /// 服务器没答（没连上 / 超时 / 没有可问的设备）就回 nil——宁可不显示，也不编一个数字出来
    func measureLatency(_ items: [(code: String, resume: String)], done: @escaping (Double?) -> Void) {
        guard !items.isEmpty else { return DispatchQueue.main.async { done(nil) } }
        lookQueue.async {
            let h = self.handle
            guard h != 0 else { return DispatchQueue.main.async { done(nil) } }
            let t0 = DispatchTime.now().uptimeNanoseconds
            let ok = Json.parse(Native.ctlCall(h, Json.string(Commands.look(items))))?.arr("ok")
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
            DispatchQueue.main.async { done(ok == nil ? nil : ms) }
        }
    }

    /// 让局域网里的人马上报一次，并把现在看得见的拿回来（打开首页“附近”时调一次）。
    /// 没在跟服务器打交道时也照常工作，发现层是独立的
    func refreshPeers() {
        let h = handle
        guard h != 0 else { return }
        lanQueue.async {
            _ = Native.ctlCall(h, Json.string(Commands.lanRefresh()))
            let r = Json.parse(Native.ctlCall(h, Json.string(Commands.lanPeers())))
            guard let ok = r?.arr("ok") else { return }
            let list = LanDevice.list(ok)
            DispatchQueue.main.async {
                if self.peers != list { self.peers = list }
            }
        }
    }

    /// 界面是不是正停在「附近」：只有这时才让 Rust 的发现层去收广播，离开就关掉。
    ///
    /// 手机上发现层默认「只看不发」（`LanDiscovery::ReceiveOnly`），但一直收广播也是常驻的
    /// mDNS 浏览 + UDP 广播 socket：停在远程页、设置页的时候完全用不上。关掉之后
    /// 发现层会把 socket 和周期性广播都停掉（见 `qhand_link::discover` 的 `run`）。
    ///
    /// 只改 iOS：Rust 侧 `lanWatch` 是新增命令，Android 不发它，行为照旧
    func setLanWatching(_ on: Bool) {
        lock.lock()
        let changed = lanWatching != on
        lanWatching = on
        let h = _handle
        lock.unlock()
        // 没在跑（后台待着、设置没填）：只记下愿望，`start` 起完会补发一次
        guard changed, h != 0 else { return }
        lanQueue.async {
            _ = Native.ctlCall(h, Json.string(Commands.lanWatch(on)))
        }
    }

    func setForeground(_ fg: Bool) {
        lock.lock()
        foreground = fg
        lock.unlock()
        if fg {
            stopWork?.cancel()
            start()
        } else {
            scheduleStop()
        }
    }

    /// 会话开始用这条连接（会话结束时 release）
    func acquire() {
        lock.lock(); users += 1; lock.unlock()
        DispatchQueue.main.async { self.stopWork?.cancel() }
        start()
    }

    func release() {
        lock.lock(); users = max(0, users - 1); lock.unlock()
        DispatchQueue.main.async { self.scheduleStop() }
    }

    /// 服务器设置变了：用新设置重新连接（正在进行的会话会断开）
    func restart() {
        stop()
        lock.lock(); let need = foreground || users > 0; lock.unlock()
        if need { start() }
    }

    private func scheduleStop() {
        lock.lock(); let idle = !foreground && users == 0; lock.unlock()
        guard idle else { return }
        stopWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock(); let idle = !self.foreground && self.users == 0; self.lock.unlock()
            if idle { self.stop() }
        }
        stopWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: w)
    }

    private func start() {
        lock.lock()
        if _handle != 0 { lock.unlock(); return }
        let s = settings()
        guard !s.server.trimmingCharacters(in: .whitespaces).isEmpty else {
            lock.unlock()
            setState(.disconnected(Problem(kind: "failed", detail: L.t("server_not_set"))), error: L.t("server_not_set"))
            return
        }
        let cfg: JSON = [
            "server": s.server, "fingerprint": s.fingerprint, "trust": s.trustJson,
            "name": AppModel.deviceName(s), "os": AppModel.osName, "identity": IdentityStore.load() ?? NSNull(),
        ]
        do {
            let h = try Native.ctlStart(Json.string(cfg))
            _handle = h
            _state = .connecting
            let watching = lanWatching
            lock.unlock()
            setState(.connecting, error: nil)
            // 新起的这个 ctl 里发现层是按配置档位建的（手机上默认只看不发）：界面此刻没停在
            // 「附近」的话，让它马上关掉——App 一启动就常驻收广播是白白耗电
            lanQueue.async {
                _ = Native.ctlCall(h, Json.string(Commands.lanWatch(watching)))
            }
            let t = Thread { [weak self] in self?.pump(h) }
            t.name = "qhand-ctl-events"
            t.start()
        } catch {
            lock.unlock()
            Log.warn("can't start the controller: \(error)")
            setState(.disconnected(Problem(kind: "failed", detail: "\(error)")), error: "\(error)")
        }
    }

    private func stop() {
        lock.lock()
        let h = _handle
        _handle = 0
        _state = .disconnected(Problem(kind: "stopped", detail: nil))
        lock.unlock()
        if h != 0 {
            DispatchQueue.global().async { Native.ctlStop(h) }
        }
        // 主动停掉就是「没有正在进行的连接」，原来这里置 `connecting`：
        // 于是回前台 / 会话收尾停一次，胶囊就挂上「连接中」的转圈，一直转到下次 start 报状态才停。
        // 这正是首页静止时那颗转圈常驻的来源之一，改成如实报离线
        DispatchQueue.main.async {
            self.server = .disconnected(Problem(kind: "stopped", detail: nil))
            self.cancelConnectingWindow()
        }
    }

    private func setState(_ s: ServerState, error: String?) {
        lock.lock()
        _state = s
        let handlers = Array(serverHandlers.values)
        lock.unlock()
        handlers.forEach { $0(s) }
        DispatchQueue.main.async {
            self.server = s
            self.startError = error
            // 真进了 `connecting` 才起兜底，出了这一态立刻撤掉：
            // 不然一个残留的计时器会在连上之后把胶囊改成「离线」
            if case .connecting = s {
                self.beginConnectingWindow()
            } else {
                self.cancelConnectingWindow()
            }
        }
    }

    /// 给「连接中」挂上 20 秒兜底。**已经在计时就不重置**——Rust 那边掉线后会自动重连，
    /// `connecting` 会反复上报，每报一次就顺延的话这个 20 秒永远到不了点
    private func beginConnectingWindow() {
        guard connectingDeadline == nil else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.connectingDeadline = nil
            guard case .connecting = self.server else { return }
            // 不往 `startError` 里塞：这不是「设置不全」那种要跳设置页的错误，
            // 只是这次没连上，胶囊显示离线就够
            self.server = .disconnected(Problem(kind: "timeout", detail: nil))
        }
        connectingDeadline = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectingTimeout, execute: w)
    }

    private func cancelConnectingWindow() {
        connectingDeadline?.cancel()
        connectingDeadline = nil
    }

    private func pump(_ h: Int64) {
        while handle == h {
            guard let text = Native.ctlPollEvent(h, 500), let e = Json.parse(text) else { continue }
            switch e.str("type") {
            case "server":
                if handle == h { setState(ServerState.parse(e.obj("state")), error: nil) }
            case "lanPeers":
                let list = LanDevice.list(e.arr("peers"))
                DispatchQueue.main.async {
                    if self.peers != list { self.peers = list }
                }
            case "hostOnline":
                let code = String(e.int("code") ?? 0)
                lock.lock(); let handlers = Array(hostOnlineHandlers.values); lock.unlock()
                handlers.forEach { $0(code) }
            case "serverTrust":
                if let server = e.str("server"), let fp = e.str("fp") {
                    DispatchQueue.main.async { self.learnTrust(server, fp) }
                }
            case "identity":
                if let k = e.str("key") { IdentityStore.save(k) }
            default: break
            }
        }
    }
}
