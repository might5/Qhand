import AVFoundation
import GameController
import Observation
import SwiftUI
import UIKit

/// 画面：AVSampleBufferDisplayLayer，大小就是画面显示的区域（放大、移动时改它的 frame）
final class VideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        displayLayer.videoGravity = .resize
        isUserInteractionEnabled = false
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// 接收触摸的画布：把手指交给控制器
final class SessionCanvas: UIView {
    weak var controller: SessionController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { controller?.touches(t, e, .began) }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { controller?.touches(t, e, .moved) }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { controller?.touches(t, e, .ended) }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { controller?.touches(t, e, .cancelled) }
}

/// 软键盘的输入框（看不见）：输入法组字时等它组完再发；删除键在框是空的时候也收得到
final class KeyField: UITextField, UITextFieldDelegate {
    var onText: (String) -> Void = { _ in }
    var onBackspace: () -> Void = {}
    var onEnter: () -> Void = {}
    var onComposing: (String) -> Void = { _ in }
    var onPresses: (Set<UIPress>, Bool) -> Bool = { _, _ in false }

    override init(frame: CGRect) {
        super.init(frame: frame)
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        keyboardType = .default
        returnKeyType = .default
        keyboardAppearance = .dark
        textColor = .clear
        tintColor = .clear
        delegate = self
        addTarget(self, action: #selector(changed), for: .editingChanged)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        if markedTextRange != nil {
            onComposing(text ?? "")
            return
        }
        onComposing("")
        if let t = text, !t.isEmpty {
            onText(t)
            text = ""
        }
    }

    override func deleteBackward() {
        if (text ?? "").isEmpty { onBackspace() } else { super.deleteBackward() }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if markedTextRange == nil { onEnter() }
        return false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !onPresses(presses, true) { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !onPresses(presses, false) { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !onPresses(presses, false) { super.pressesCancelled(presses, with: event) }
    }
}

/// 软键盘上面那一排特殊键的状态：修饰键是“粘滞”的——点一下只对下一个键有效，再点一下锁定，再点取消
@Observable
final class KeyboardState {
    enum Sticky { case off, once, locked }
    static let mods = ["ControlLeft", "AltLeft", "ShiftLeft", "MetaLeft"]
    var mods: [String: Sticky] = [:]
    var composing = ""
    @ObservationIgnored var send: ([JSON]) -> Void = { _ in }

    func state(_ m: String) -> Sticky { mods[m] ?? .off }

    func toggle(_ m: String) {
        switch state(m) {
        case .off: mods[m] = .once
        case .once: mods[m] = .locked
        case .locked: mods[m] = .off
        }
    }

    private var active: [String] { Self.mods.filter { state($0) != .off } }

    private func consumeOnce() {
        for m in Self.mods where state(m) == .once { mods[m] = .off }
    }

    /// 按一个键（带上按着的修饰键）
    func press(_ code: String, shift: Bool = false) {
        var chord = active
        if shift && !chord.contains("ShiftLeft") { chord.append("ShiftLeft") }
        send(Input.chord(chord + [code]))
        consumeOnce()
    }

    func chord(_ codes: [String]) { send(Input.chord(codes)) }

    /// 软键盘打的字：没有修饰键时按文字发（输入法打的中文也行），有修饰键时按键发（Ctrl + C 这样的）
    func text(_ s: String) {
        let mods = active
        if mods.isEmpty || mods == ["ShiftLeft"] && s.count > 1 {
            send([Input.text(s)])
            consumeOnce()
            return
        }
        for ch in s {
            if let (code, shift) = KeyMap.forChar(ch) { press(code, shift: shift) } else { send([Input.text(String(ch))]) }
        }
    }
}

/// 远程画面：画面、手势、键盘、鼠标、游戏按键，菜单和提示叠在上面
final class SessionController: UIViewController, Gestures.Out, UIPointerInteractionDelegate, UIGestureRecognizerDelegate,
    UIAdaptivePresentationControllerDelegate {
    let app: AppModel
    let session: RemoteSession
    private let canvas = SessionCanvas()
    private let video = VideoView()
    /// 画面窗口：一块**看不见的矩形**，画面永远铺满它
    ///
    /// 以前画面直接摆在根视图上、尺寸全靠「按视频比例放进可用区」算：被控端分辨率一动、
    /// 安全区一晚到、Dock 一显隐，那块矩形就跟着抖，画面上看到的就是「突然缩一圈 / 位置乱跳」。
    /// 现在尺寸只由窗口决定（见 `windowRect()`），画面在里面等比铺满、多出来的裁在窗口外，
    /// 于是无论内部怎么算，视觉上画面永远是同一块、同尺寸、没有黑边。
    /// 四角给一点圆角（轻微，不抢画面内容），顺便把裁切边收拾干净
    private let videoWindow = UIView()
    /// 窗口圆角：轻微一档，看着像屏幕本身有 R 角，而不是被切了一刀
    private static let windowRadius: CGFloat = 12
    /// 画面外面那一圈玻璃边（形状同 Dock 胶囊的边）
    ///
    /// 窗口本身只负责裁画面、不画东西，所以这圈边单独一层贴在上面、跟着 `videoWindow.frame` 走：
    /// 「上亮下暗」的一条 1pt 渐变描边是液态玻璃边缘把光顶起来的样子，
    /// 外面再压一条 3pt、极淡的同形状描边当前晕，画面就有一圈玻璃边而不是被硬切一刀
    /// 是否把每次布局的口径写进 `qh_layout.txt`（`-QhandLayoutDump 1` 才开）
    private let layoutDump = UserDefaults.standard.bool(forKey: "QhandLayoutDump")
    private let videoRim = UIView()
    private let rimStroke = CAShapeLayer()
    private let rimGlow = CAShapeLayer()
    private let rimGradient = CAGradientLayer()

    /// 环境底色：画面周围那几块留白（状态栏那一条、Dock 背后、竖屏看横屏桌面时上下的黑边）
    /// 以前是画布的黑底，一眼全黑。现在取画面自己的平均色，压暗一点铺成上下渐变 ——
    /// 状态栏、Dock 玻璃背后就是它，玻璃自然就「取到画面的颜色」了
    private let ambientLayer = CAGradientLayer()
    private let cursorLayer = CALayer()
    private let gestures = Gestures(slop: 8)
    private let keyField = KeyField()
    private let keyboard = KeyboardState()
    private let game = GameLayerView()
    /// 悬浮球的位置与半径（浮层贴着 Dock 右端那颗合并按钮展开）
    private let orbAnchor = OrbAnchor()
    /// 功能面板浮层（原来点悬浮球才开的那张卡片）。**进会话就建好、一直活着**：关着时透明，
    /// 打开只是把它亮出来 —— 现建 SwiftUI 树 + 液态玻璃首帧渲染那一下就是「菜单出来要等一下」的来源。
    /// 现在的入口是 Dock 右端那颗合并按钮（Mac 长按 / 其它设备短按）
    private var orbHost: QhandHostingController<OrbToolbar>?
    /// 浮层现在是不是开着：`orbHost` 常驻之后，开没开不能再拿它判断
    private var orbOpen = false
    private var overlayHost: QhandHostingController<SessionOverlay>!
    /// 底部 Dock（快捷键 + 应用资源库）。**占着画面下方一条**，不是浮在上面的悬浮层：
    /// 它占掉的高度在 `availableRect()` 里从画面可用区扣掉，被控端那块屏按新比例走
    private var dockHost: QhandHostingController<SessionDock>!
    /// 点完 Dock 上一颗之后的提示气泡：Dock 的宿主只有 Dock 那么大，画在它里面会被裁掉，
    /// 所以在画面这一层单独挂一个小宿主，两秒后自己淡掉
    private var dockTipHost: QhandHostingController<DockTipBubble>?
    /// 气泡现在跟着的那颗按钮：`(文案, 按钮在 Dock 里的位置)`。转屏、Dock 换位之后按它重新摆
    private var dockTipState: (text: String, rect: CGRect)?
    /// Dock 那块的位置容器：`UIHostingController` 的根视图背景默认不透明、还会自己吃手势，
    /// 套一层透明的壳，只把 Dock 自己的范围交给它
    private let dockContainer = DockPassView()
    /// 横屏左侧那条「只报数」的玻璃条（时间 / 电量 / 帧率 / 延时）：位置、厚度、长度全跟右侧 Dock
    /// 对称。竖屏不显示 —— 竖屏有系统状态栏，不用自己画
    private var statusRailHost: QhandHostingController<SessionStatusRail>!
    private let statusRailContainer = DockPassView()
    /// 帧率 / 延时胶囊：画面上自己一层（能拖、能钉在状态栏那一行）
    /// 当前 Dock 总厚度（竖屏是高度、横屏是宽度），`0` 表示 Dock 关着
    private var dockHeight: CGFloat = 0
    /// Dock 与屏幕边缘、Dock 与画面之间那条缝，横竖屏共用同一个值 —— 位置规则统一
    private let dockEdge: CGFloat = 12
    /// Dock 距屏幕边缘时**至少**要让出的系统手势区（竖屏是 Home 指示条，横屏是右侧手势区）。
    /// 系统报的 `insets` 在真机上偶尔为 0（早期布局、分屏），兜一个标准值，保证小白条位置永远留着
    private let homeBarFallback: CGFloat = 34
    /// 让开系统条（状态栏 / Home 指示条）之后再多留的一点呼吸位，横竖屏一致
    private let systemGap: CGFloat = 8
    /// Dock / 画面距屏幕边缘的让位：系统安全区 + 一点呼吸位，绝不低于 `dockEdge`
    private func edgeInset(_ inset: CGFloat) -> CGFloat {
        max(inset, dockEdge) + systemGap
    }
    /// Dock 的朝向状态（横屏 true）：交给 SwiftUI 那层决定竖排还是横排
    private let dockState = DockHostState()
    /// 现在是横屏吗：Dock 的贴边方向、画面的扣减方向都按这一位走
    private var landscape: Bool {
        if let v = ProcessInfo.processInfo.environment["QHAND_FORCE_LANDSCAPE"] { return v == "1" }
        return view.bounds.width >= view.bounds.height
    }
    /// Dock 上的面板（应用资源库 / 自定义快捷键）开没开：开着要多让一块高度给画面
    /// 提示条外壳：`SessionBanner` 还挂着 `.prompts(_:)` 修饰器，返回的是擦除后的视图，
    /// 所以类型定成 `AnyView`，不能再写死成 `QhandHostingController<SessionBanner>`
    private var bannerHost: QhandHostingController<AnyView>!
    /// 提示条内容真正占的高度，以及量出这个高度时的宽度（SessionBanner 报上来的，见 `bannerHeightChanged`）
    private var bannerContentHeight: CGFloat = 0
    private var bannerContentWidth: CGFloat = 0
    /// 转屏过场（见 `playTurn`）：盖在画面上的那颗轨道球，方向翻了才露出来
    private var turnHost: QhandHostingController<TurnOverlay>!
    private let turnUI = TurnState()
    private var turnWork: DispatchWorkItem?
    /// 转屏过场的计时器：0.12 秒一探「新尺寸的画面来了没有」（见 `turnTick`）
    private var turnTicker: Timer?
    private var turnStartedAt: CFTimeInterval = 0
    /// 过场开始那一刻的画面尺寸：被控端报来新尺寸之前，一律不算「切换成功」
    private var turnStartSize: CGSize?
    /// 过场开始时已经显示过多少帧：之后帧数涨了才说明「新画面来了」，不是拿旧画面凑数
    private var turnFramesAtSize = 0
    /// 上一次 tick 时的帧数 / 最近一次帧数增长的时刻：用来判断「画面还在不在动」，
    /// 只按帧数比大小不够——尺寸刚换的那一帧可能还是旧画面，要求它之后还持续有新帧上屏
    /// 画面尺寸最后一次变动的时刻（被控端按新方向重建那块屏的时刻），以及上次看到的尺寸
    private var videoSizeChangedAt: CFTimeInterval = 0
    private var lastSeenVideoSize: CGSize?
    /// 真正解出来、已经在屏上的那一帧有多大（像素，见 `VideoDecoder.onFrameSize`）。
    /// 画面按它摆比例，不按被控端上报的 `videoSize` —— 被控端换方向时会先报新尺寸、
    /// 还接着推旧尺寸的帧，按上报值摆就是把旧帧拉成新比例，屏上看着就是「撕裂」
    private var renderedVideoSize: CGSize?
    private var turnBaseVideoAlpha: CGFloat = 1
    private var turnBaseGameAlpha: CGFloat = 1
    /// 这一次连接里「首次连接」的过场是不是已经盖过了（见 `trackConnectTurn`）。
    /// 会话在进入这个页面前就连上了的时候没有 connecting 那一帧，得在 live 分支补一次；
    /// 补过就不再补，免得兜底收场之后又盖起来
    private var connectTurnCovered = false
    /// 过场那层玻璃：盖在远端画面上的一块高斯模糊 + 深色着色。
    /// 切换一开始就淡进来（画面被彻底模糊掉，旧画面不会被当成新画面看），新画面第一帧到了才淡出去（由模糊转清晰）。
    /// 见 `playTurn` / `finishTurn`
    private let turnVeil = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    /// 过场那两段动画（玻璃淡入 / 淡出）：又来一次转屏时先停掉旧的，免得两段alpha互相打架
    private var turnAnimator: UIViewPropertyAnimator?
    /// 过场曲线的统一参数（Android、桌面端用同一组数值，见 `PhoneSession.kt` 的 turnVeil 与 `styles.css` 的 `.turn-veil`）
    private enum TurnMotion {
        /// 进：模糊淡入。稍短一点，切换一开始画面就已经糊掉了
        static let inDuration: TimeInterval = 0.26
        /// 新画面尺寸稳住多久才算「切换完成」：被控端报首帧和显示链路真的把它合成上屏之间有一小截，
        /// 太短会让过场在旧画面上散开。原来是 0.5 秒，且还要求「这 0.5 秒里没有新帧」——
        /// 对方桌面有动效 / 在放视频时永远等不到「没有新帧」，只能吃 8 秒兜底。
        /// 现在只看「尺寸不再变」0.2 秒：新尺寸下的首帧已经由 `frames` 那一条保证过了
        static let settle: TimeInterval = 0.2
        /// 出：模糊淡出。0.52 秒的尾巴在真机上显得「人都看清了还在糊」，压到 0.3，
        /// 曲线仍是 easeOutQuint，看着还是「渐渐」变清楚
        static let outDuration: TimeInterval = 0.3
        /// 进出的曲线：进用 easeOutCubic，出用 easeOutQuint（尾巴更长、观感更贵）
        static let inCurve = (CGPoint(x: 0.22, y: 0.61), CGPoint(x: 0.36, y: 1))
        static let outCurve = (CGPoint(x: 0.16, y: 1), CGPoint(x: 0.30, y: 1))
        /// 画面在过场里缩这么一点：模糊 + 微缩，比单纯压暗高级
        static let scale: CGFloat = 0.988
        /// 连接场景的兜底：那时候底下没画面，等对方建屏是应该的
        static let giveUpAfter: TimeInterval = 8
        /// 转屏 / 重建画面的兜底：本机已经把画面按新方向摆好了，被控端那边一直不动
        /// （自适应分辨率关着、老被控端不认 viewport、对方卡住）时，不该让用户对着模糊干等。
        ///
        /// 以前这里是 0.9 秒，而且**不看条件**到点就散：Mac 做被控端时要换那块屏的分辨率
        /// （display mode 切换 + 编码器重建），经常一秒多才好，0.9 秒散开时画面上还是旧尺寸的帧 ——
        /// 用户看到的就是「过场没了、画面还没适配好、还撕裂」。现在只拿它当**上限**：
        /// 有进展（尺寸变了 / 新帧在来）就继续等到真的换好，一点动静都没有才早退（见 `turnIdleGiveUp`）
        static let turnGiveUp: TimeInterval = 4
        /// 对方完全没动静时的早退：尺寸没换、帧数也没涨，说明它根本不会重建这块屏，
        /// 再糊下去只是让用户干等（自适应分辨率关着、老被控端不认 viewport 就是这种）
        static let turnIdleGiveUp: TimeInterval = 0.9
    }
    /// 上一次布局时的方向（宽 > 高 即横屏）：真翻过来才播过场，键盘收起 / 弹出这种只改尺寸的不算
    private var lastLandscape: Bool?
    private var accessory: QhandHostingController<KeyBar>!
    /// 等画面看门狗：连上了却一直没帧时主动要关键帧
    private var waitTimer: Timer?
    private var waitTicks = 0

    private var zoom: CGFloat = 1
    private var offset: CGPoint = .zero
    private var keyboardHeight: CGFloat = 0
    /// 键盘弹起后画面整体上移的量（只改显示位置，不改画面尺寸、不改被控端分辨率）
    ///
    /// 以前是「画面底边被键盘压住多少就推多少、最多推到状态栏下」—— 画面比键盘上方的空间高时
    /// 推到顶就停住，正在输入的框还在键盘底下。现在按「输入焦点」定位（见 `computeKeyboardShift`），
    /// 该往上让多少就让多少，必要时画面顶部可以移出屏幕。
    private var keyboardShift: CGFloat = 0
    private var touchIds: [ObjectIdentifier: Int] = [:]
    private var nextTouchId = 0
    private var activeTouches: [ObjectIdentifier: UITouch] = [:]
    private var deltaRemainder = CGPoint.zero
    private var pressed: Set<String> = []
    private var escDownAt: Double?
    private var hoverPoint: CGPoint?
    private var lockSuspended = false
    private var mice: [GCMouse] = []
    private var mouseButtonDown: String?
    /// 上次 layout 时的画面尺寸：方向变了 / 键盘收起时用它判断要不要重报分辨率
    private var lastLayoutSize: CGSize = .zero
    /// 重报分辨率的延时任务：转屏动画期间会连着来好几次 layout，收成一次
    private var viewportWork: DispatchWorkItem?
    private var shownFrames = false
    let ui = SessionUIState()

    init(app: AppModel, session: RemoteSession) {
        self.app = app
        self.session = session
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        // 会话页是全屏呈现的，模态呈现时默认沿用「是谁呈现的」那套外观 —— 关掉它，
        // 上面的 `preferredStatusBarStyle` 才会由本控制器说了算
        // （这个属性是可读写的，只能赋值，不能像它一样 override）
        modalPresentationCapturesStatusBarAppearance = true
        // 报给被控端的分辨率，取这界面里画面真正摆着的那块（见 `availableRect()`）
        session.viewportSource = { [weak self] in
            guard let self, self.view.bounds.width > 1, self.view.bounds.height > 1 else { return nil }
            let scale = self.view.window?.screen.scale ?? UIScreen.main.scale
            return (self.availableRect().size, scale)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    /// 底部小白条**必须留着显示**
    ///
    /// 苹果的标准做法只有两条路，只能选一条：
    /// - 想「第一次上滑不生效、连滑两次才回桌面」→ 必须让小白条显示，并把
    ///   `preferredScreenEdgesDeferringSystemGestures` 声明为 `.bottom`；
    /// - 想让小白条自动隐藏 → 系统就不再提供任何延迟，滑一下直接回桌面。
    ///
    /// 两件同时设时隐藏优先、延迟失效（Apple 框架工程师在开发者论坛的原话：iPhone X 之后
    /// home 手势无法被 `preferredScreenEdgesDeferringSystemGestures` 拦下，真要「滑两次」
    /// 只能靠小白条本身）。这里选前者：宁可多一条小白条，也不让人滑 Dock 时被弹出去
    override var prefersHomeIndicatorAutoHidden: Bool { false }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }
    override var canBecomeFirstResponder: Bool { true }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        // 横竖屏完全交给系统：控制中心里锁定竖屏就锁着，关掉就跟手机怎么拿转过来。
        // 以前这里自己再压一个方向（「自动旋转」开关 + 跟着对方画面宽高转），和系统那把锁是两套
        // 互相打架的判断，同一个姿势两边给出不同结论 —— 所以那个开关删掉了，只认系统的锁。
        return .all
    }

    /// 被控端的光标隐藏了（游戏里转视角）或者锁定了鼠标：发相对移动
    private var relative: Bool {
        guard !session.os.isPhone else { return false }
        if session.mouseLock { return true }
        return !session.cursor.visible && !session.cursor.inFrame && !lockSuspended
    }

    override var prefersPointerLocked: Bool { relative && !mice.isEmpty }

    // ───────────────────────────── 视图 ─────────────────────────────

    override func loadView() {
        canvas.controller = self
        view = canvas
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // 环境底色垫在最底下：画面、Dock、状态栏都在它上面，玻璃才有东西可取色
        ambientLayer.locations = [0, 0.5, 1]
        ambientLayer.startPoint = CGPoint(x: 0.5, y: 0)
        ambientLayer.endPoint = CGPoint(x: 0.5, y: 1)
        ambientLayer.colors = [UIColor(white: 0.06, alpha: 1).cgColor,
                               UIColor(white: 0.03, alpha: 1).cgColor,
                               UIColor(white: 0.06, alpha: 1).cgColor]
        view.layer.insertSublayer(ambientLayer, at: 0)
        // 窗口自己不画任何东西（透明、不吃手势），只负责「框住画面 + 裁掉溢出 + 给圆角」
        videoWindow.backgroundColor = .clear
        videoWindow.isUserInteractionEnabled = false
        videoWindow.clipsToBounds = true
        videoWindow.layer.cornerRadius = Self.windowRadius
        videoWindow.layer.cornerCurve = .continuous
        videoWindow.addSubview(video)
        view.addSubview(videoWindow)

        // 玻璃边：不吃手势、不挡画面中间，只画最外面那一圈
        videoRim.backgroundColor = .clear
        videoRim.isUserInteractionEnabled = false
        rimStroke.fillColor = UIColor.clear.cgColor
        rimStroke.strokeColor = UIColor.white.cgColor
        rimStroke.lineWidth = 1
        rimGradient.startPoint = CGPoint(x: 0.5, y: 0)
        rimGradient.endPoint = CGPoint(x: 0.5, y: 1)
        rimGradient.locations = [0, 0.42, 1]
        rimGradient.colors = [UIColor(white: 1, alpha: 0.42).cgColor,
                              UIColor(white: 1, alpha: 0.15).cgColor,
                              UIColor(white: 1, alpha: 0.06).cgColor]
        rimGradient.mask = rimStroke
        rimGlow.fillColor = UIColor.clear.cgColor
        rimGlow.strokeColor = UIColor(white: 1, alpha: 0.10).cgColor
        rimGlow.lineWidth = 3
        videoRim.layer.addSublayer(rimGlow)
        videoRim.layer.addSublayer(rimGradient)
        view.addSubview(videoRim)
        // 光标画在窗口里面：跟着画面一起被裁、被圆角收拾，画面裁切之后不会有指针飘在窗口外
        cursorLayer.zPosition = 10
        cursorLayer.isHidden = true
        cursorLayer.magnificationFilter = .nearest
        videoWindow.layer.addSublayer(cursorLayer)

        // 过场那层玻璃摆在画面正上方、游戏按键和 UI 的下面：只糊远端画面，不糊按键也不糊菜单
        turnVeil.isUserInteractionEnabled = false
        turnVeil.alpha = 0
        // 不在过场时彻底藏掉这块全屏模糊：UIVisualEffectView 就算 alpha 是 0 也还挂在视图树上，
        // 长会话里一直跟着合成（白白吃 GPU，机器会热）。只在过场那几百毫秒里露出来
        turnVeil.isHidden = true
        // 一层克制的深色：material 本身已经压暗，这点再加一点"玻璃后面是黑的"的重量
        turnVeil.contentView.backgroundColor = UIColor(white: 0.02, alpha: 0.45)
        view.addSubview(turnVeil)

        // 设置页的「按键布局」要的是一个「请在远程画面上弹游戏按键页」的入口：会话一建好就挂上，
        // 不等打开过悬浮球菜单（否则第一次没点过菜单时设置页那一行点了没反应）
        app.openGameKeys = { [weak self] in self?.orbThen { self?.openGame() } }

        game.os = session.os
        game.output.send = { [weak self] e in self?.session.input(e) }
        game.output.look = { [weak self] dx, dy in self?.look(dx, dy) }
        view.addSubview(game)

        keyField.frame = CGRect(x: -100, y: -100, width: 10, height: 10)
        keyboard.send = { [weak self] e in self?.session.input(e) }
        keyField.onText = { [weak self] t in self?.keyboard.text(t) }
        keyField.onBackspace = { [weak self] in self?.keyboard.press("Backspace") }
        keyField.onEnter = { [weak self] in self?.keyboard.press("Enter") }
        keyField.onComposing = { [weak self] s in self?.keyboard.composing = s }
        keyField.onPresses = { [weak self] p, down in self?.hardwareKeys(p, down) ?? false }
        accessory = QhandHostingController(rootView: KeyBar(state: keyboard, os: session.os, hide: { [weak self] in self?.setKeyboard(false) }))
        accessory.view.backgroundColor = .clear
        accessory.sizingOptions = [.intrinsicContentSize]
        accessory.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 54)
        accessory.view.autoresizingMask = [.flexibleWidth]
        keyField.inputAccessoryView = accessory.view
        view.addSubview(keyField)

        // 功能面板现在就建好（透明）：打开时不用再等 SwiftUI 建树和玻璃首帧
        installOrb()

        // 会话里需要人点一下的提示（例如对方发来文件、点「保存到文件」）用系统 `.alert`：
        // 会话界面是 UIKit 推出来的一屏，挂在首页那次 `.prompts` 上弹不出来，所以在这一屏自己挂一份
        bannerHost = QhandHostingController(rootView: AnyView(SessionBanner(session: session, app: app, onHeight: { [weak self] h in
            self?.bannerHeightChanged(h)
        }).prompts(app)))
        bannerHost.view.backgroundColor = .clear
        // 尺寸完全由下面 layoutSubviews 里算：不再让 hosting 报 intrinsicContentSize 来插一手
        bannerHost.sizingOptions = []
        // 兜底硬保护：万一某条提示的内容还是比框宽，宁可裁掉也不许画出屏幕
        bannerHost.view.clipsToBounds = true
        // 提示条自己就是「安全区里的一块」：不再让 SwiftUI 在里面再垫一层安全区，
        // 否则那层 inset 会把内容顶下来、压出 frame 之外（点不到就是这个原因之一）
        bannerHost.safeAreaRegions = []
        addChild(bannerHost)
        view.addSubview(bannerHost.view)
        bannerHost.didMove(toParent: self)

        overlayHost = QhandHostingController(rootView: SessionOverlay(session: session, close: { [weak self] in self?.disconnect(confirm: false) }))
        overlayHost.view.backgroundColor = .clear
        addChild(overlayHost)
        view.addSubview(overlayHost.view)
        overlayHost.didMove(toParent: self)

        // Dock 在画面之上、提示条与菜单之下（手指先到 Dock，不穿到远程画面；菜单展开时照样能点到菜单）
        dockContainer.backgroundColor = .clear
        dockContainer.isHidden = !DockStore.shown
        view.addSubview(dockContainer)
        // Dock 永远横排贴底：横屏也只转按钮方向，位置不动
        dockState.vertical = false
        dockHost = QhandHostingController(rootView: SessionDock(
            app: app,
            session: session,
            actions: DockActions(
                keyboard: { [weak self] in self?.setKeyboard(true) },
                fit: { [weak self] in self?.fitScreen() },
                // 「窗口满屏」：和 ⌘⇧F、设置页那个开关同一条路（写回连接默认 + 立刻告诉对方）
                fill: { [weak self] in self?.toggleFillWindows() },
                // 旋转是 iPhone 专有动作（iPad 跟随系统横竖屏），拿不到就传 nil，Dock 自己去灰
                rotate: UIDevice.current.userInterfaceIdiom == .phone ? { [weak self] in self?.rotate() } : nil,
                files: { [weak self] in self?.pickFiles() },
                rebuild: { [weak self] in self?.rebuildCapture() },
                minimize: { [weak self] in self?.app.showingSession = false },
                nextDisplay: { [weak self] in self?.cycleDisplay() },
                // 功能面板（原来点悬浮球开的那张卡片）：由 Dock 右端那颗合并按钮开合
                feature: { [weak self] open in
                    guard let self else { return }
                    if open { self.openOrb() } else { self.closeOrb() }
                },
                // Dock 上的「＋」/长按不动：打开功能面板、直接落在快捷键页
                dockKeys: { [weak self] in
                    guard let self else { return }
                    self.orbAnchor.pendingPage = .dockKeys
                    self.closeOrb()
                    self.openOrb()
                }
            ),
            host: dockState
        ))
        dockHost.view.backgroundColor = .clear
        // Dock 跟功能面板一样按暗色渲染：系统 List / 导航栏在浅色下会给键位面板铺一层不透明白卡，
        // 把玻璃和画面全挡住。Dock 条自己的颜色全是显式给的，换暗色不影响外观
        dockHost.overrideUserInterfaceStyle = .dark
        dockHost.safeAreaRegions = []
        // 容器规范：先 addChild，再把 view 挂进去，最后 didMove
        addChild(dockHost)
        dockContainer.addSubview(dockHost.view)
        dockHost.didMove(toParent: self)
        // 快捷键点完之后那条提示：Dock 报上来「说了什么 + 哪颗格子」，这里换算成屏幕位置弹在按钮旁边
        dockState.onTip = { [weak self] text, rect in self?.showDockTip(text, at: rect) }

        // 横屏左侧那条只报数的玻璃条：跟 Dock 一样套一层透明壳（玻璃之外的空白放给画面）
        statusRailContainer.backgroundColor = .clear
        statusRailContainer.isHidden = true
        view.addSubview(statusRailContainer)
        statusRailHost = QhandHostingController(rootView: SessionStatusRail(session: session, host: dockState))
        statusRailHost.view.backgroundColor = .clear
        statusRailHost.safeAreaRegions = []
        addChild(statusRailHost)
        statusRailContainer.addSubview(statusRailHost.view)
        statusRailHost.didMove(toParent: self)

        // 连接中的「取消连接」：还没连上（phase != .live）时 `disconnect` 不弹确认框，直接收掉这次连接
        turnHost = QhandHostingController(rootView: TurnOverlay(state: turnUI,
                                                                 onCancel: { [weak self] in self?.disconnect(confirm: false) }))
        turnHost.view.backgroundColor = .clear
        turnHost.view.isUserInteractionEnabled = false
        addChild(turnHost)
        view.addSubview(turnHost.view)
        turnHost.didMove(toParent: self)

        gestures.out = self
        session.decoder.onFirstFrame = { [weak self] in DispatchQueue.main.async { self?.ui.hasVideo = true; self?.updateOverlay() } }
        // 上屏那一帧的真实尺寸变了（转屏、被控端重建、换显示器）：这一笔比上报的 `videoSize` 可信，
        // 画面比例按它摆，旧尺寸的帧就不会被拉成新比例（见 `renderedVideoSize`）
        session.decoder.onFrameSize = { [weak self] size in
            guard let self, self.renderedVideoSize != size else { return }
            self.renderedVideoSize = size
            // 画面真的换尺寸了：把「尺寸刚变」的时刻也推一下，过场据此重新等它稳住
            self.videoSizeChangedAt = CACurrentMediaTime()
            self.view.setNeedsLayout()
        }
        // 画面平均色（解码器每半秒最多给一次）：拿来铺状态栏、Dock 背后的环境底色
        session.decoder.onAmbient = { [weak self] r, g, b in self?.updateAmbient(r, g, b) }
        // 连上了却一帧都不来（被控端换了显示器、刚被唤醒、关键帧丢在半路）时，光等没用：
        // 每 4 秒主动要一次关键帧，等画面超时也能自己救回来
        waitTimer?.invalidate()
        waitTicks = 0
        // 每 2 秒看一眼，live 却一帧都没有就主动要关键帧。前面每 4 秒要一次；一分钟还没画面说明对面
        // 根本发不出来（显示器离线 / 编码器起不来），这时改成 20 秒一次 —— 不能一直 4 秒一醒，
        // 屏幕上什么都没有还整晚反复唤醒，机器会一直温着（发热）
        waitTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.session.phase == .live, !self.ui.hasVideo else { return }
            self.waitTicks += 1
            let due = self.waitTicks <= 30 ? self.waitTicks % 2 == 0 : self.waitTicks % 10 == 0
            guard due else { return }
            Log.warn("session: live 但 \(self.waitTicks * 2)s 没有画面，主动要关键帧")
            self.session.decoder.requestKey()
        }
        // 复用仍在连接的会话（回设备列表 → 再进同一台设备）时，解码器早就在出帧了：
        // 直接按「已经有过画面」起步，别等一次永远不来的首帧回调，否则会一直卡在「正在等待画面…」
        ui.hasVideo = session.phase == .live && session.decoder.framesShown > 0
        session.onCursor = { [weak self] c in self?.cursorChanged(c) }
        // 对方的屏幕锁着、本机又没记着密码：连上就弹一次要密码（和 Android 一致）。
        // 用户自己点「解锁屏幕」也走这里，那时带上上次失败的原因
        session.onUnlockAsk = { [weak self] reason in self?.presentUnlock(reason) }

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hover(_:)))
        view.addGestureRecognizer(hover)
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scroll(_:)))
        scroll.allowedScrollTypesMask = .all
        scroll.allowedTouchTypes = []
        scroll.cancelsTouchesInView = false
        scroll.delegate = self
        view.addGestureRecognizer(scroll)
        // 底部边缘再挂一支**什么都不做**的边缘手势
        //
        // 它只做一件事：把「从底部往上滑」这条边缘手势从系统手里先接过来。
        // 布局一点不动的前提下，能拦住「滑 Dock 时顺手退了桌面」的就只有这一层 ——
        // `preferredScreenEdgesDeferringSystemGestures` 声明了只代表「想优先」，
        // 真到竞技场里还得 App 自己也在这条边缘上盯着一支手势，系统才肯把第一次让出来。
        // `cancelsTouchesInView = false`：接走的是边缘手势，Dock 的横滑、点击照常收到
        let homeEdge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(homeEdgeHeld(_:)))
        homeEdge.edges = .bottom
        homeEdge.cancelsTouchesInView = false
        homeEdge.delegate = self
        view.addGestureRecognizer(homeEdge)
        view.addInteraction(UIPointerInteraction(delegate: self))

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardFrame(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardFrame(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mouseConnected(_:)), name: .GCMouseDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mouseDisconnected(_:)), name: .GCMouseDidDisconnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resignActive), name: UIApplication.willResignActiveNotification, object: nil)
        GCMouse.mice().forEach(setupMouse)

        // 横屏两个方向互翻（挖孔从左换到右）时窗口尺寸不变、安全区左右又对称（68 / 68），
        // UIKit 不会再走一遍 layout —— Dock 就留在原来那一侧，正好压在挖孔上。
        // 这里跟一手设备方向：一变就再要一次布局，Dock / 状态条按新的挖孔侧归位。
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(self, selector: #selector(deviceTurned), name: UIDevice.orientationDidChangeNotification, object: nil)

        observe { [weak self] in self?.sessionChanged() }
        observe { [weak self] in self?.gameChanged() }
        // 设置改了（操作方式、本机光标…）：当前这次连线立刻按新的来
        observe { [weak self] in self?.settingsChanged() }
        cursorChanged(session.cursor)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        session.decoder.setLayer(video.displayLayer)
        becomeFirstResponder()
        // 底层子控制器都挂上之后再问一次：边缘手势归谁，UIKit 是按「最上层子控制器」算的，
        // 早于 addChild 调用的话，它拿到的还是挂载前的答案
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "QhandNoTips") { app.settings.tipsShown = true }
        if UserDefaults.standard.bool(forKey: "QhandSelfTest") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.selfTest() } }
        if UserDefaults.standard.bool(forKey: "QhandOpenMenu") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.openOrb() } }
        // 开发用：-QhandDockTipTest 1 连接稳定之后让 Dock 自己报一条气泡（自动化点不到 Dock 上的按钮）
        if UserDefaults.standard.bool(forKey: "QhandDockTipTest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.dockState.demoTip = true }
        }
        // 开发用：-QhandDockTipStep 3 只报第 3 条（按固定时刻截图核对某一条的文案 / 位置）
        if let raw = UserDefaults.standard.string(forKey: "QhandDockTipStep"), let step = Int(raw) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.dockState.demoStep = step }
        }
        // 开发用：-QhandTurnTest 1 连接稳定之后自动按一次「旋转画面」，用来量过场各段的时长
        // （自动化里点不到 Dock 那颗旋转键，走的就是用户点它的同一条 rotate()）
        if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.rotate() }
        }
        // 开发用：-QhandRotate landscapeLeft/landscapeRight/portrait 直接把界面摆到指定方向
        // （DeviceHub 的旋转菜单在自动化里有时不生效，靠这条摆到要验证的方向）
        if let o = UserDefaults.standard.string(forKey: "QhandRotate") {
            let mask: UIInterfaceOrientationMask = o == "landscapeLeft" ? .landscapeLeft
                : o == "landscapeRight" ? .landscapeRight
                : o == "portrait" ? .portrait : .landscape
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                AppDelegate.orientationLock = mask
                self.setNeedsUpdateOfSupportedInterfaceOrientations()
                self.view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
                DispatchQueue.main.async {
                    AppDelegate.orientationLock = .all
                    self.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
                Log.info("debug rotate -> \(o)")
            }
        }
        if UserDefaults.standard.bool(forKey: "QhandGame") { app.games.setEnabled(session.code, true) }
        if UserDefaults.standard.bool(forKey: "QhandKeyboard") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.setKeyboard(true) } }
        if UserDefaults.standard.bool(forKey: "QhandEditGame") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if let l = self.app.games.active(self.session.code) { self.editGame(l) } }
        }
        #endif
        if !app.settings.tipsShown {
            app.settings.tipsShown = true
            showTips()
        }
    }

    #if DEBUG
    /// 开发用（-QhandSelfTest 1）：模拟一串手势、键盘，看被控端收到的输入对不对
    private func selfTest() {
        let c = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        var t = CACurrentMediaTime() * 1000
        func p(_ id: Int, _ x: CGFloat, _ y: CGFloat) -> Gestures.P { Gestures.P(id: id, x: x, y: y) }
        Log.info("selftest: slide")
        gestures.down(p(1, c.x, c.y), t)
        for i in 1...10 { t += 16; gestures.move([p(1, c.x + CGFloat(i) * 12, c.y + CGFloat(i) * 4)], t) }
        t += 16; gestures.up(p(1, c.x + 120, c.y + 40), t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            Log.info("selftest: tap")
            var t = CACurrentMediaTime() * 1000
            self.gestures.down(p(2, c.x, c.y), t)
            t += 80; self.gestures.up(p(2, c.x, c.y), t)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            Log.info("selftest: two-finger scroll")
            var t = CACurrentMediaTime() * 1000
            self.gestures.down(p(3, c.x - 40, c.y), t)
            t += 10; self.gestures.pointerDown(p(4, c.x + 40, c.y), [p(3, c.x - 40, c.y), p(4, c.x + 40, c.y)], t)
            for i in 1...8 { t += 16; self.gestures.move([p(3, c.x - 40, c.y + CGFloat(i) * 10), p(4, c.x + 40, c.y + CGFloat(i) * 10)], t) }
            t += 16; self.gestures.pointerUp(p(4, c.x + 40, c.y + 80), remaining: 1, t)
            t += 16; self.gestures.up(p(3, c.x - 40, c.y + 80), t)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            Log.info("selftest: keyboard")
            self.keyboard.text("hello 你好")
            self.keyboard.toggle("ControlLeft")
            self.keyboard.text("c")
            self.keyboard.press("Enter")
        }
    }
    #endif

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        game.releaseAll()
        releaseKeys()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        waitTimer?.invalidate()
        waitTimer = nil
        viewportWork?.cancel()
        viewportWork = nil
        // 过场没走完就离开会话：计时器和兜底一起撤掉，别让已经不在屏上的视图还去改画面
        turnWork?.cancel()
        turnWork = nil
        turnTicker?.invalidate()
        turnTicker = nil
        turnAnimator?.stopAnimation(true)
        turnAnimator = nil
        // 视图都走了还留着一块全屏模糊在树上，就是纯耗电（见 turnVeil 初始化）
        turnVeil.isHidden = true
        session.decoder.setLayer(nil)
    }

    /// 观察 RemoteSession / AppModel 的变化（UIKit 里用 Observation）
    private func observe(_ apply: @escaping () -> Void) {
        withObservationTracking(apply) { [weak self] in
            DispatchQueue.main.async { if self != nil { self?.observe(apply) } }
        }
    }

    /// 提示条的条数变了（多一条 / 少一条）：内容高度报上来了，重新摆一次 hosting view。
    /// 以前只在 viewDidLayoutSubviews 里按 sizeThatFits 量高度，而条数变化本身不会触发一次布局，
    /// 所以「解锁失败 + 剪贴板来了」这种两条一起出现时，后来的那条落在 frame 外面被裁掉
    private func bannerHeightChanged(_ h: CGFloat) {
        // frame 还没摆过（宽度是 0）时量出来的高度是「每字一行」的假值，不认
        let w = bannerHost.view.frame.width
        guard w > 1, h > 0 else { return }
        guard abs(h - bannerContentHeight) > 0.5 || abs(w - bannerContentWidth) > 0.5 else { return }
        bannerContentHeight = h
        bannerContentWidth = w
        view.setNeedsLayout()
    }

    /// 界面这一会儿是横是竖：连接刚开始时 `view.bounds` 还是零，退回去看屏幕
    private var viewIsLandscape: Bool {
        let b = view.bounds
        if b.width > 1, b.height > 1 { return b.width > b.height }
        if let s = view.window?.windowScene?.screen.bounds, s.width > 1, s.height > 1 { return s.width > s.height }
        return false
    }

    private func sessionChanged() {
        _ = session.phase
        _ = session.videoSize
        // 被控端换方向 / 换分辨率时，视频尺寸会跳一下：记下这一刻。
        // 转屏过场靠它判断「新的画面尺寸到了没有、稳住了没有」（见 `turnTick`）
        if session.videoSize != lastSeenVideoSize {
            lastSeenVideoSize = session.videoSize
            videoSizeChangedAt = CACurrentMediaTime()
            if turnUI.visible {
                // 过场中间数字直接改：800 x 1542 → 1108 x 600，看得见它在换
                turnUI.size = session.videoSize
                turnFramesAtSize = session.decoder.framesShown
            }
        }
        _ = session.mouseLock
        _ = session.hello
        updateMode()
        updateOverlay()
        trackConnectTurn()
        view.setNeedsLayout()
        if session.phase != .live {
            game.releaseAll()
            releaseKeys()
        }
    }

    /// 首次连接（断线重连也一样）从头就把过场盖上：连接中那块转圈的界面不再是"什么都没有"，
    /// 而是糊掉的画面 + 一颗球，一直转到被控端第一帧画上屏（见 `turnTick`）。
    /// 连不上（失败 / 结束 / 断开）时立刻撤：失败原因和重试按钮不能被过场盖着。
    private func trackConnectTurn() {
        switch session.phase {
        case .connecting, .reconnecting:
            connectTurnCovered = false
            guard !turnUI.visible else { return }
            beginTransition(landscape: viewIsLandscape, size: nil, rebuild: false)
            turnUI.connecting = true
            turnFramesAtSize = 0
            // 首次连接没有"等太久就放弃"这一说：连不上会走失败态，那时才撤（上面的 case）
            turnWork?.cancel()
            turnWork = nil
        case .live:
            // 进这个页面之前会话就连上了（回设备列表再进来、直连很快）：没有 connecting 那一帧，
            // 这里补着盖一次，同样是糊掉的画面 + 一颗球，一直转到第一帧画上屏 —— 别退化成干转圈
            // "正在等待画面…"（桌面端的 turning、Android 的 turnVeil 都是这个行为）
            if !ui.hasVideo, !turnUI.visible, !connectTurnCovered {
                connectTurnCovered = true
                beginTransition(landscape: viewIsLandscape, size: nil, rebuild: false)
                turnUI.connecting = true
                turnFramesAtSize = 0
                return
            }
            if !ui.hasVideo, turnUI.connecting { connectTurnCovered = true }
            // 连上了却一直不出帧（对方显示器离线、编码器起不来）时，这里不再自己到点把过场撤掉：
            // 撤掉之后底下只剩一块黑屏，谁也说不清是"还在连"还是"早就不行了"。
            // 现在一律转到真有第一帧，或者由连接看门狗（`AppModel.connectTimeout`）判定超时、
            // 断开并给一次提示 —— 中间不往球上抛任何失败结论
        case .failed, .ended, .closed:
            if turnUI.connecting, turnUI.visible { finishTurn() }
        default:
            break
        }
    }

    private func gameChanged() {
        let l = session.os.isPhone ? nil : app.games.active(session.code)
        game.apply(l)
        gestures.lookGain = l.map { CGFloat($0.lookSpeed) }
    }

    private func updateOverlay() {
        let live = session.phase == .live
        // 连接中 / 连上了但还没有第一帧：这段时间屏幕上只留过场那一颗球和它下面那一句状态，
        // 叠加层（转圈 + 「正在等待画面…」+ 长文案）和提示条（被控端问题、解锁失败、没显示器）
        // 一律不露面 —— 否则就是同一件事被说三遍，还让人以为连接已经失败。
        // 这些提示条本身是持久的，等画面真的上屏之后照旧一条不少地显示
        let waitingPicture: Bool
        switch session.phase {
        case .connecting, .reconnecting: waitingPicture = true
        case .live: waitingPicture = !ui.hasVideo
        default: waitingPicture = false
        }
        // 首次连接的过场盖着的时候，底下那个转圈没有意义（过场里自己会说话），一起藏掉
        let turning = turnUI.visible && turnUI.connecting
        let hide = (live && ui.hasVideo) || waitingPicture || turning
        overlayHost.view.isHidden = hide
        // 提示条同理：还没画面时它只会压在球上抢话
        bannerHost.view.isHidden = waitingPicture || turning
        // 等画面时（live 但一帧都没来）这层只剩一个转圈，却在球的上面，会把悬浮球整块吃掉：
        // 表现为点球没反应、也开不出菜单取消连接。这层没有可点的东西，直接让触摸穿透。
        overlayHost.view.isUserInteractionEnabled = !live
        if !live {
            closeOrb()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        // 可用画面尺寸变了（横竖屏切换、键盘收起 / 弹出）：按新尺寸重报一次分辨率，
        // 自适应分辨率开着时被控端那块补屏就跟着换宽高比
        if b.size != lastLayoutSize {
            let first = lastLayoutSize == .zero
            lastLayoutSize = b.size
            if !first { viewportChanged() }
        }
        overlayHost.view.frame = b
        turnHost.view.frame = b
        // 环境底色铺满整屏（画面只在中间那一块，四周留白全靠它）
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ambientLayer.frame = b
        // 渐变方向跟着屏幕转：竖屏是上→下（两端亮、中间最暗），底部那截最亮，Dock 玻璃压在上面就是亮的；
        // 横屏整块屏转了 90°，同一条渐变要跟着躺倒成左→右，右边（Dock 贴的那侧）才和竖屏底部一样亮。
        // 以前不转，横屏 Dock 底下取到的是渐变中段最暗那一档，玻璃看着就比竖屏暗一截
        ambientLayer.startPoint = b.width > b.height ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0)
        ambientLayer.endPoint = b.width > b.height ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
        CATransaction.commit()
        // 过场那层玻璃永远铺满：转屏过程中它自己跟着 frame 走，转完还是糊的
        turnVeil.frame = b
        game.frame = availableRect()
        game.setNeedsLayout()
        if let orb = orbHost { orb.view.frame = b }
        // 提示条：位置跟着安全区，尺寸按「限宽之后」量。
        // 以前高度取 intrinsicContentSize —— 那是内容**不限宽**时的高度。被手机宽度压窄之后文本要换行、
        // 行数变多、真实高度比它高，下面那截落在 hosting view 的 frame 外面，UIKit 不往 frame 外传触摸：
        // 竖屏解锁提示条上的「解锁」按钮和关闭叉就这么点不动了（横屏更宽、不用换行，所以只有竖屏犯）。
        // 宽度按屏幕宽扣掉左右安全区算，再长也出不了屏幕。
        let insets = view.safeAreaInsets
        let side = max(16, max(insets.left, insets.right) + 8)
        let maxW = max(min(b.width - side * 2, 560), 10)
        let bannerFit = bannerHost.sizeThatFits(in: CGSize(width: maxW, height: .greatestFiniteMagnitude))
        let w = min(maxW, max(bannerFit.width, 10))
        // 高度优先用提示条自己量出来的那份（见 bannerHeightChanged）：
        // sizeThatFits 是「按当前 content 量」的，条数刚变的那一轮它量到的还是旧的，
        // 两条提示同时挂在屏幕上时高度只够一条，下面那条就被 clipsToBounds 裁掉半截。
        // 只有在同一个宽度下量出来的高度才作数：转屏换了宽度，旧的那份是另一个换行结果
        let measured = abs(bannerContentWidth - w) <= 0.5 ? bannerContentHeight : 0
        let h = max(measured > 0 ? measured : bannerFit.height, 1)
        // 位置以「画面窗口」（那块圆角虚拟屏，见 `windowRect()`）为基准：窗口顶边就是画面边界，
        // 提示条贴着它看着像被框线压住，所以再往里让 24pt。
        // 以前按 `insets.top + 8` 摆：iPhone 竖屏的顶部安全区本身就有七十来 pt，算出来几乎正好落在
        // 窗口顶边上，看着就是顶在画面头顶；窗口比安全区还靠下时（横屏、Dock 让位）也照样跟窗口走
        let bannerTop = max(insets.top + 8, windowRect().minY + 24)
        bannerHost.view.frame = CGRect(x: (b.width - w) / 2, y: bannerTop, width: w, height: h)
        layoutDock(b)
        // 键盘上推量必须按「Dock 收掉之后」的窗口算：`layoutDock` 在键盘弹起时会把 Dock 藏起来，
        // 窗口随即往下长一截（见 `availableRect`）。早一步算出来的 shift 是按旧窗口（Dock 还占位）
        // 推的，比需要的少一截 —— 用户看到的就是「第一次推得不够，再点一次才够」
        computeKeyboardShift()
        layoutVideo()
        // 浮层贴的是 Dock 右端那颗合并按钮：要等 Dock 摆完才知道它在哪，所以锚点放在这里刷
        if orbHost != nil { syncOrbAnchor() }
        // 胶囊能拖到任意位置（包括压到状态栏那一行），所以给它的范围是整块屏幕。
        // 布局口径只在排查布局问题时落盘：默认关掉，每帧布局写一次文件是白烧 IO（长会话里一直发热）
        if layoutDump { dumpLayout(b) }
        // 方向真的翻过来了（不是键盘、不只是尺寸变了）才播一遍过场
        turnIfNeeded(b.width > b.height)
    }

    /// 设备方向变了（横屏两个方向互翻也算）：界面方向这帧未必已经落地，下一帧再要一次布局
    @objc private func deviceTurned() {
        DispatchQueue.main.async { [weak self] in self?.view.setNeedsLayout() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.view.setNeedsLayout() }
    }

    private func dumpLayout(_ b: CGRect) {
        let insets = view.safeAreaInsets
        let line = String(format: "land=%d iso=%@ insets=(%.1f,%.1f,%.1f,%.1f) bounds=(%.1f,%.1f,%.1f,%.1f) dock=(%.1f,%.1f,%.1f,%.1f) avail=(%.1f,%.1f,%.1f,%.1f) game=(%.1f,%.1f,%.1f,%.1f) video=(%.1f,%.1f,%.1f,%.1f) vidsz=%@\n",
            landscape ? 1 : 0, islandOnLeft ? "L" : "R", insets.top, insets.left, insets.bottom, insets.right,
            b.minX, b.minY, b.width, b.height,
            dockContainer.frame.minX, dockContainer.frame.minY, dockContainer.frame.width, dockContainer.frame.height,
            availableRect().minX, availableRect().minY, availableRect().width, availableRect().height,
            game.frame.minX, game.frame.minY, game.frame.width, game.frame.height,
            videoWindow.frame.minX, videoWindow.frame.minY, videoWindow.frame.width, videoWindow.frame.height,
            session.videoSize.map { "\(Int($0.width))x\(Int($0.height))" } ?? "nil")
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("qh_layout.txt")
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        // 安全区变了（灵动岛区域生效、进 / 出全屏、横竖屏切换）：画面能用的那块跟着变，按新的重报一次
        if view.bounds.size == lastLayoutSize { viewportChanged() }
    }

    /// Dock 摆在哪：**按标准 App 的 Dock / 标签栏位置摆** —— 底边贴在底部安全区之上，
    /// 底下那条留给 Home 指示条，不压着它
    ///
    /// 位置由 `availableRect()` 反推 —— 画面让出 `dockReserve` 之后的底边就是 Dock 的上沿，
    /// 这样 Dock 永远挨着画面，不会出现「画面缩小了、下面却空一条」。
    /// 横屏时灵动岛（物理挖孔）在屏幕哪一侧
    ///
    /// 挖孔贴在设备原来那条顶边上，横屏后落在某一侧的垂直中段。界面朝右转（`.landscapeRight`）
    /// 时原来那条顶边转到屏幕左侧，挖孔就落在左边；朝左转则落在右边
    private var islandOnLeft: Bool {
        guard let o = view.window?.windowScene?.interfaceOrientation else { return true }
        return o == .landscapeRight
    }

    private func layoutDock(_ b: CGRect) {
        // 键盘弹起来时 Dock 收掉：屏幕上能站人的地方只剩键盘上面那一块，Dock 留在原位会被键盘
        // 整个盖住（等于白占一块布局），抬到键盘上方又会压住刚让上来的输入框。打字时就用系统
        // 键盘自带的快捷键条，键盘收起 Dock 立刻回来
        guard DockStore.shown, keyboardHeight == 0 else {
            dockContainer.isHidden = true
            dockHeight = 0
            return
        }
        dockContainer.isHidden = false
        // 朝向跟着屏幕转：竖屏 Dock 是贴底的一条横排，横屏就按「整块屏转了 90°」处理 ——
        // 同一条 Dock 跟着转成贴**右侧**的竖排。位置也照转：竖屏离屏幕底 21pt，
        // 转过来就是离屏幕右 21pt；竖屏长度是「短边扣两边各 21pt」（402 → 360），
        // 转过来还是这个长度，竖着居中。所以横屏看到的是**一模一样的那条 Dock**，
        // 只是跟着屏幕躺倒了，不是另一套尺寸、也不是另一个位置
        dockState.vertical = landscape
        // 横屏时灵动岛（物理挖孔）占住某一侧：功能 Dock 一律让到另一侧，否则挖孔压住按钮
        dockState.dockOnLeft = landscape && !islandOnLeft
        let insets = view.safeAreaInsets
        // 那条只报数的状态条恒在 Dock 的另一侧（= 挖孔那一侧），竖屏自己收起来
        layoutStatusRail(b, insets: insets)
        // 离贴边那一侧的距离：竖屏是离底，横屏是离右，横竖屏同一个数（见 `dockBottomGap`）
        let gap = dockBottomGap(insets)
        if landscape {
            // 竖条的厚度（= 竖屏时的高度）：只有 Dock 条本身。快捷键面板并进功能面板后，
            // Dock 不再随任何面板长高/长胖
            let thick = dockReserve
            dockHeight = thick
            // 长度：跟竖屏那条一样长，两端各留 `dockSideGap`，中间那道 12pt 的内缩由容器补齐；
            // 屏高比它短时（矮屏机型）才收，别溢出屏幕
            let barLen = min(b.width, b.height) - 2 * (gap - SessionDock.glassInsetSide)
            let len = min(max(barLen, 240), b.height)
            // 贴边那一侧的内缩是 `SessionDock.glassInsetBottom`（竖排时贴在玻璃的贴边侧），
            // 容器比目标位置再往外 6pt，玻璃贴边沿才正好落在 21pt
            let x: CGFloat
            if dockState.dockOnLeft {
                // 挖孔在右 → Dock 贴左
                x = b.minX + (gap - SessionDock.glassInsetBottom)
            } else {
                let right = b.maxX - (gap - SessionDock.glassInsetBottom)
                x = max(right - thick, b.minX)
            }
            dockContainer.frame = CGRect(x: x,
                                         y: b.midY - len / 2,
                                         width: thick, height: len)
            dockHost.view.frame = dockContainer.bounds
            repositionDockTip()
            return
        }
        // 玻璃自己那一块：只有 Dock 条（快捷键面板并进功能面板，Dock 不随面板长高）
        let glass = dockReserve
        dockHeight = glass
        // 宽度：左右边界跟首页那条标签栏**对齐** —— 从胶囊左沿到搜索钮右沿那一整块，
        // 两边各 `dockSideGap`（iPhone 18 Pro 竖屏量出来：胶囊左沿 21pt、搜索钮右沿 21.3pt）。
        // 玻璃自己还往里缩一圈（`SessionDock.glassInsetSide`），容器要往外补回来：
        // 不补的话算出来的是**容器**的 21pt，玻璃实际落在 33pt，看着就是窄一圈、没对齐
        //
        // **横屏不换位置、也不拉长**：Dock 的长度按**屏幕短边**算（竖屏 402pt → 360pt 宽），
        // 横屏短边还是 402pt，算出来还是 360pt 宽，水平居中、底边还是 21pt —— 屏幕只是转了
        // 90°，Dock 站在原地没动。以前按 `b.width` 算，横屏一过就拉成 832pt 长条，
        // 键位全挤到左边、右边空一大截，等于换了个 Dock
        let side = 2 * (dockSideGap - SessionDock.glassInsetSide)
        let barWidth = min(b.width, b.height) - side
        let w = min(max(barWidth, 240), b.width)
        // 底边跟首页那条系统标签栏对齐（见 `dockBottomGap`）：容器底边要比目标位置**再往下** 6pt，
        // 玻璃底部那道内缩（`SessionDock.glassInsetBottom`）补掉之后，玻璃底边才正好落在 21pt
        let bottom = b.maxY - (dockBottomGap(insets) - SessionDock.glassInsetBottom)
        dockContainer.frame = CGRect(x: b.midX - w / 2, y: max(bottom - glass, b.minY), width: w, height: glass)
        dockHost.view.frame = dockContainer.bounds
        repositionDockTip()
    }

    /// Dock 上点了一颗：在那颗旁边弹一条提示
    ///
    /// `rect` 是那颗格子在 Dock 里的位置（Dock 的宿主铺满 `dockContainer`，加容器原点就是屏幕位置）。
    /// 气泡浮在按钮**画面那一侧**上方一段（留出手指点按那一圈，别让指尖把字挡了），贴边时夹回安全区里。
    /// 同一颗再来一次（滚动 / 拖动换位后 Dock 重报坐标）只挪位置，不重新计时
    private func showDockTip(_ text: String, at rect: CGRect) {
        dockTipState = (text, rect)
        if let host = dockTipHost, host.rootView.text == text {
            placeDockTip(host)
            return
        }
        dockTipHost?.view.removeFromSuperview()
        dockTipHost?.removeFromParent()
        dockTipHost = nil

        let host = QhandHostingController(rootView: DockTipBubble(text: text))
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.loadViewIfNeeded()
        var size = host.sizeThatFits(in: CGSize(width: 260, height: 60))
        if size.width < 1 || size.height < 1 { size = CGSize(width: 120, height: 28) }
        host.view.frame = CGRect(origin: dockTipOrigin(size: size), size: size)
        host.view.alpha = 0
        host.view.isUserInteractionEnabled = false
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        dockTipHost = host
        UIView.animate(withDuration: 0.14) { host.view.alpha = 1 }

        DispatchQueue.main.asyncAfter(deadline: .now() + DockTip.seconds) { [weak self, weak host] in
            guard let self, let host, self.dockTipHost === host else { return }
            UIView.animate(withDuration: 0.22, animations: { host.view.alpha = 0 }) { _ in
                host.view.removeFromSuperview()
                host.removeFromParent()
                if self.dockTipHost === host { self.dockTipHost = nil }
            }
        }
    }

    /// 转屏 / Dock 换边之后重新摆一下还亮着的气泡
    private func repositionDockTip() {
        guard let host = dockTipHost, dockTipState != nil else { return }
        placeDockTip(host)
    }

    private func placeDockTip(_ host: QhandHostingController<DockTipBubble>) {
        let size = host.view.bounds.size
        host.view.frame = CGRect(origin: dockTipOrigin(size: size), size: size)
    }

    /// 气泡左上角：按那颗按钮的位置算，横竖屏都不许出屏幕
    ///
    /// - 竖屏：Dock 是横着的一条，气泡浮在按钮**上方**、左右跟按钮居中
    /// - 横屏：Dock 是一条竖着的，气泡让到 Dock 的**画面那一侧**（贴左就往右放，贴右就往左放），
    ///   上下跟按钮中线对齐 —— 竖条上按钮密密排着，气泡搁在正上方会压住上一颗
    private func dockTipOrigin(size: CGSize) -> CGPoint {
        guard let state = dockTipState else { return .zero }
        // Dock 里的坐标 → 画面坐标
        let dock = dockContainer.frame
        let cell = state.rect.offsetBy(dx: dock.minX, dy: dock.minY)
        var point: CGPoint
        if dock.height > dock.width {
            // Dock 是一条竖边（横屏）：气泡让到它**靠画面中间**那一侧
            if dock.midX < view.bounds.midX {
                point = CGPoint(x: cell.maxX + DockTip.gap, y: cell.midY - size.height / 2)
            } else {
                point = CGPoint(x: cell.minX - DockTip.gap - size.width, y: cell.midY - size.height / 2)
            }
        } else {
            point = CGPoint(x: cell.midX - size.width / 2, y: cell.minY - DockTip.gap - size.height)
        }
        let top = view.safeAreaInsets.top + 4
        let bottom = view.bounds.height - view.safeAreaInsets.bottom - 8
        let x = min(max(point.x, 8), max(8, view.bounds.width - size.width - 8))
        let y = min(max(point.y, top), max(top, bottom - size.height))
        return CGPoint(x: x, y: y)
    }
    /// 横屏左侧那条「只报数」的玻璃条：**与右侧 Dock 完全对称**
    ///
    /// 同样距边 21、同样厚 44、同样长（短边扣两端各 21 → 360）、同样垂直居中，左右各一条，
    /// 远程画面正好夹在中间。竖屏不显示 —— 竖屏有系统状态栏，不用自己画。
    ///
    /// 条里固定的那道断口由 `SessionStatusRail` 自己留着（横屏时灵动岛恒在侧边垂直中段，
    /// 中间常年空出来就能躲开左右两个方向），这边只管把它摆成与右侧 Dock 对称的那一条。
    private func layoutStatusRail(_ b: CGRect, insets: UIEdgeInsets) {
        // 与 Dock 同进同退：Dock 收起、键盘弹起来的时候也收掉，别单独留一条在空中
        guard landscape, DockStore.shown, !dockContainer.isHidden else {
            statusRailContainer.isHidden = true
            return
        }
        statusRailContainer.isHidden = false
        let gap = dockBottomGap(insets)
        // 长度跟 Dock 竖条一模一样：短边扣两端各 21，再把玻璃那道 12pt 内缩补回来
        let barLen = min(b.width, b.height) - 2 * (gap - SessionStatusRail.glassInsetSide)
        let len = min(max(barLen, 240), b.height)
        // 玻璃那一侧的边沿落在灵动岛边沿那条 11pt 线上（不按 Dock 的 21pt），
        // 厚度也用相机区的 36.67 —— 玻璃与挖孔同宽、同一列，中间那段断口正好让给挖孔。
        // 容器再把 `SessionStatusRail` 自己那道 12pt 内缩补回来。
        // 状态条恒在功能 Dock 的另一侧，也就是恒在挖孔那一侧
        let thick = SessionStatusRail.glassThickness + SessionStatusRail.glassInsetSide
        let inset = SessionStatusRail.islandInset - SessionStatusRail.glassInsetSide
        let x = dockState.dockOnLeft ? b.maxX - thick - inset : b.minX + inset
        statusRailContainer.frame = CGRect(x: x,
                                          y: b.midY - len / 2,
                                          width: thick, height: len)
        statusRailHost?.view.frame = statusRailContainer.bounds
    }

    /// Dock 条左右留白：**与首页那条标签栏左右对齐，已定稿**
    ///
    /// 首页量出来是左边 21pt（胶囊左沿）、右边 21.3pt（搜索钮右沿）——整块从胶囊左沿到搜索钮右沿，
    /// Dock 的左右边界就落在这一对线上（竖屏 402pt 宽 → Dock 360pt）
    private let dockSideGap: CGFloat = 21

    /// Dock 条底边距屏幕底的距离：**横竖屏同一个位置，已定稿，别再动**
    ///
    /// 首页的标签栏（远程 / 附近）是系统 `TabView` 画的浮动胶囊，量下来底边距屏幕底 20.7pt、
    /// 胶囊高 62pt（iPhone 18 Pro，安全区 34pt）——也就是系统把安全区往上收了 13pt。
    /// 所以竖屏是「安全区 34 - 13 = 21」。
    ///
    /// **横屏也取 21，不按横屏安全区（只有 21pt，减 13 就剩 8）再降**：屏幕只是转了 90°，
    /// 底边这条线的位置没变，转个方向 Dock 就往下沉 13pt 属于「换了一套位置」。
    /// 取两者较大的那个：机型安全区比 34 还大时（真机分屏、iPad）仍按系统的让位走
    private func dockBottomGap(_ insets: UIEdgeInsets) -> CGFloat {
        max(dockBottomGapBase, insets.bottom - 13)
    }

    /// 底边基准：首页系统标签栏实测落点（20.7pt，取整 21），横竖屏共用
    private let dockBottomGapBase: CGFloat = 21

    /// 画面能用的区域：**四周按同一套边距对称地让**，画面在屏幕正中间
    ///
    /// 这块矩形就是报给被控端的分辨率来源（见 `RemoteSession.viewportSource`）：报的区域和画面真正
    /// 摆的区域必须是同一块，否则桌面的最上沿会落到灵动岛底下。
    ///
    /// 以前竖屏按「横屏矩形转 90°」反推可用区（顶部扣两倍安全区），横屏扣上下安全区 ——
    /// 两套算法算出来的上下留白不一样，结果是**画面偏上、上方窄下方宽**，怎么调都不匀。
    /// 现在只按一件事算：上边让开安全区，下边让开安全区 + Dock（竖屏），左右让开安全区
    /// （横屏右侧再让 Dock）。四个方向各让各的，画面自然居中。
    ///
    /// **键盘不算在这里**：键盘弹出时可用区不变，画面不变形、不缩小，只是往上推（见 `fittedRect()`）。
    /// 以前这里减 `keyboardHeight`，可用区变矮 → 等比缩放的比率跟着变 → 一开键盘整个画面缩一圈，
    /// 远程桌面那种「字突然变小」的难受全来自这一行。
    private func availableRect() -> CGRect {
        let insets = view.safeAreaInsets
        let r = view.bounds
        // 画面**尽量大**：只让开真正躲不开的东西 —— 安全区（灵动岛 / Home 条）和 Dock 那一条，
        // 中间只留一道 `edge` 的缝。以前为了「视觉上下居中」把两侧留白做成一样宽，
        // 结果竖屏上下各空 118pt、横屏左右各空 84pt，画面缩在中间像挂了画框 —— 远程桌面看的是内容，
        // 留白不该比安全区更宽
        let edge = dockEdge
        // 横竖屏同一套：上边让开状态栏/灵动岛，下边依次让开 Home 条 + Dock + 一道 `edge` 的缝，
        // 左右让开安全区 —— 转屏只是宽高互换，规则不变
        let top = max(insets.top, dockEdge) + systemGap
        // 底下这一笔跟 Dock 一起走：Dock 显示时按它的底距算（和首页标签栏同一个位置，见 `dockBottomGap`），
        // 再由下面减掉 Dock 那一条和一道缝，画面下沿就永远贴着 Dock 上沿；Dock 收起来时只让开 Home 条
        let bottom = DockStore.shown && !dockContainer.isHidden
            ? dockBottomGap(insets)
            : max(insets.bottom, homeBarFallback)
        // 横屏：整块屏转了 90°，可用区也照竖屏**原样转置**一份 ——
        // 竖屏让开顶部那段（灵动岛 + 一道呼吸位，70pt）转过来是让开左边，
        // 竖屏让开底部那段（Dock 21 + 78 + 12 = 111pt）转过来是让开右边，
        // 竖屏左右贴边（安全区 0）转过来是上下贴边。所以横屏画面 = 竖屏画面的转置，
        // 宽高、比例、留白全都对得上。
        //
        // 这里**不能再减 `insets.right`**：那段右侧安全区（62pt）本来就落在 Dock 那 111pt 里，
        // 两边一加就是双扣 —— 画面会被削成 639pt 宽，跟竖屏转置过来的 693pt 差 54pt，
        // 横屏看着就是「画面小了一圈、右边还空一大条」
        if landscape {
            // Dock 换到左边时这一整套镜像：让位那条改到左边，右边只让安全区。
            // 这里自己算侧别、不读 `dockState` —— `game.frame` 比 `layoutDock` 先摆，
            // 读状态会慢一帧，转屏那一帧画面就被 Dock 压住一截
            let dockOnLeft = landscape && !islandOnLeft
            let dockShown = DockStore.shown && !dockContainer.isHidden
            let reserve = dockBottomGap(insets) + dockReserve + edge
            let left = dockShown && dockOnLeft ? reserve : edgeInset(insets.left)
            let right = dockShown && !dockOnLeft
                ? reserve
                : max(insets.right, homeBarFallback)
            return CGRect(x: r.minX + left,
                          y: r.minY,
                          width: max(r.width - left - right, 1),
                          height: max(r.height, 1))
        }
        // 竖屏：上边让开状态栏/灵动岛，下边让开 Home 条 + Dock 那一条 + 一道缝，左右让开安全区
        return CGRect(x: r.minX + insets.left,
                      y: r.minY + top,
                      width: max(r.width - insets.left - insets.right, 1),
                      height: max(r.height - top - bottom - dockReserve - edge, 1))
    }

    /// Dock 占掉的高度：画面要让出来的就是这一条
    ///
    /// Dock 是**参与布局**的一层，不是浮在画面上：这里让出多少，`availableRect()` 就少多少，
    /// 被控端那块屏按新的宽高比重新报上去（见 `viewportChanged`），画面不会被 Dock 压住一截。
    ///
    /// 注意：底部安全区（Home 指示条）**不在这里加**。竖屏的可用区是按「横屏安全区转 90°」
    /// 反推的，那段底部空间已经扣过了；再往这里加一次会让画面白白缩一圈。Dock 自己的下沿
    /// 让开安全区由 `layoutDock` 负责，画面「铺满时能压到多低」由 `baseFitRect` 的 room 负责。
    private var dockReserve: CGFloat {
        guard DockStore.shown, !dockContainer.isHidden else { return 0 }
        // 只算 Dock 那一条：**面板展开不再从画面里扣高度**（见 `dockPanelChanged`）
        return SessionDock.barHeight + 6
    }

    /// 画面窗口：**尺寸只由安全区与 Dock 决定，和视频尺寸无关**
    ///
    /// 这块矩形就是画面在屏幕上占的位置，也是唯一稳定的那份尺寸 —— 视频分辨率怎么跳、
    /// 上报分辨率之后被控端怎么回、Dock 面板怎么开合，它都不动。画面在窗口里等比铺满
    /// （见 `fillRect()`），所以视觉上永远是同一块画面、同一个大小，不会突然缩一圈。
    private func windowRect() -> CGRect {
        availableRect()
    }

    /// 画面铺满窗口之后的实际矩形（等比铺满，多出来的部分裁在窗口外）
    ///
    /// 用 `max` 而不是 `min`：以前按 `min` 摆，画面比例和窗口差一点就在两侧留黑边，
    /// 差得多（竖屏看横屏桌面）画面只占中间一条、四周全是留白 —— 用户说的「变小」就是它。
    /// 现在永远铺满：宽或高哪一边先到就按哪一边撑满，另一边溢出窗口，被 `videoWindow` 裁掉。
    /// 溢出量就是可以左右 / 上下拖看的余量（见 `clampOffset`），画面不会丢内容。
    ///
    /// 比例取「已经上屏的那一帧」的真实尺寸（`renderedVideoSize`），拿不到才退回上报值：
    /// 转屏那一小截里被控端已经报了新尺寸、画面还接着推旧尺寸的帧，按上报值摆会把旧帧
    /// 横向或纵向拉满窗口 —— 屏上看到的就是「撕裂」，等新帧真到了再跳一下比例。
    private func fillRect() -> CGRect {
        let win = windowRect()
        guard let vs = renderedVideoSize ?? session.videoSize, vs.width > 0, vs.height > 0 else { return win }
        let s = max(win.width / vs.width, win.height / vs.height)
        let size = CGSize(width: vs.width * s, height: vs.height * s)
        return CGRect(x: win.midX - size.width / 2, y: win.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func fittedRect() -> CGRect {
        let base = fillRect()
        guard keyboardShift > 0 else { return base }
        // 键盘开着时整体上移：尺寸一点不动，只是显示位置往上挪（见 `computeKeyboardShift`）
        return base.offsetBy(dx: 0, dy: -keyboardShift)
    }

    /// 键盘弹起后画面要上移多少 —— 一律让**整个画面**让开键盘，不按手指落点缩量
    ///
    /// 以前的规矩是「优先看手指」：点哪儿就把那一点挪到键盘上方，点得高就少推一点。真机上不行：
    /// 手指点的是远端输入框里那一格，要露的却是整块输入区，按点算出来的量总差一截 ——
    /// 用户的实际感受是「要点两次，第一次退得不够，第二次推的才是整个窗口」（第二次恰好没有落点、
    /// 按画面下沿算的那次）。实测数据也印证：有落点时 shift 只有 77～205，没有落点时 371～408。
    ///
    /// 现在的两条规矩：
    /// 1. **画面下沿让到键盘上方**：`limit` 再往上留 `margin` 给键盘上方那条快捷键条，
    ///    键盘弹出来画面就整块让开，输入框不用猜在哪，一次到位；
    /// 2. **只挪不改尺寸**：上移量不参与分辨率上报，被控端那块屏不会被缩、字不会变小。
    private func computeKeyboardShift() {
        guard keyboardHeight > 0 else {
            keyboardShift = 0
            return
        }
        // 按**看得到的那一块**算：铺满之后画面可能比窗口大，超出屏幕的部分不算数
        let base = windowRect()
        // 键盘上沿再往上留一点：键盘上方还有那条快捷键条（KeyBar），输入框别贴着它
        let margin: CGFloat = 52
        let limit = view.bounds.height - keyboardHeight - margin
        var shift = max(0, base.maxY - limit)
        // 上限：画面自身高度的七成（再多就整块跑出屏幕，用户找不着方向了）
        shift = min(shift, max(base.height * 0.7, 0))
        keyboardShift = shift
    }

    /// 画面现在显示在哪里（放大、移动之后）
    private var contentRect: CGRect {
        let fit = fittedRect()
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        return CGRect(x: fit.midX - size.width / 2 + offset.x, y: fit.midY - size.height / 2 + offset.y, width: size.width, height: size.height)
    }

    /// 画面不留空边：铺满窗口之后多出来的那部分可以拖，拖到头就停（不会拖出空边）
    ///
    /// 铺满语义下「内容比窗口大」是常态（竖屏看横屏桌面时宽出好几倍），所以这里不再要求
    /// `zoom > 1` 才允许平移：**溢出多少就能拖多少**，画面一点都不丢，只是需要用户自己挪。
    private func clampOffset() {
        let win = windowRect()
        // 用**不含键盘位移**的那份：offset 是用户拖出来的量，键盘上移是另一层偏移（见 fittedRect）
        let fit = fillRect()
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        // 居中摆放时，能拖的范围就是「内容比窗口多出来的那一半」
        func clamp(_ o: CGFloat, _ content: CGFloat, _ space: CGFloat) -> CGFloat {
            let room = (content - space) / 2
            guard room > 0 else { return 0 }
            return min(max(o, -room), room)
        }
        offset.x = clamp(offset.x, size.width, win.width)
        offset.y = clamp(offset.y, size.height, win.height)
    }

    /// 画面平均色变了：把它压暗一点铺成「上—中—下」的渐变
    ///
    /// 压暗是为了两件事：状态栏那排白字压得住；环境色只当背景，不能比画面本身还亮。
    /// 上下深、中间最深的渐变，比一整块纯色更像「画面在发光」，竖屏看横屏桌面时那两条黑边也就没了。
    private func updateAmbient(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) {
        // 先把平均色转 HSB 再抬一档：深色桌面（大片近黑像素）平均下来几乎就是黑的，
        // 直接铺上去和原来的纯黑没区别，用户根本看不出「取了画面颜色」。
        // 保住色相、把饱和度和明度抬起来，才看得见那层跟着画面走的调子；
        // 明度再压到 0.62 以下，是为了状态栏那排白字压得住。
        var hue: CGFloat = 0, sat: CGFloat = 0, val: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &sat, brightness: &val, alpha: &alpha)
        // 明度给一条下限（0.46）：远程桌面八成是深色背景，按原色走永远是黑的，
        // 这条下限就是「不管画面多暗，也看得见它是什么颜色」；上限 0.62 留给白底文档
        let bright = min(0.62, 0.46 + val * 0.26)
        let satOut = min(1, max(0.30, sat * 2.4))
        func shade(_ k: CGFloat) -> CGColor {
            UIColor(hue: hue, saturation: satOut, brightness: max(0.05, bright * k), alpha: 1).cgColor
        }
        // 换色走 0.45 秒隐式动画：画面切场景（换成白底文档、深色编辑器）时，
        // 底色淡过去，不能「啪」一下换掉，那比纯黑更扎眼
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.45)
        ambientLayer.colors = [shade(0.80), shade(0.42), shade(0.86)]
        CATransaction.commit()
    }

    private func layoutVideo() {
        clampOffset()
        let win = windowRect()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoWindow.frame = win
        // 玻璃边贴着窗口内沿 0.5pt 画：和画面裁切出来的圆角完全重合，不会露出一条缝
        videoRim.frame = win
        rimStroke.path = UIBezierPath(roundedRect: CGRect(x: 0.5, y: 0.5,
                                                          width: max(0, win.width - 1),
                                                          height: max(0, win.height - 1)),
                                      cornerRadius: max(0, Self.windowRadius - 0.5)).cgPath
        rimGradient.frame = CGRect(origin: .zero, size: win.size)
        rimGlow.path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: win.size),
                                    cornerRadius: Self.windowRadius).cgPath
        // 画面铺满窗口：坐标换到窗口自己的坐标系里，超出的部分由窗口裁掉（见 `fillRect()`）
        let r = contentRect
        video.frame = CGRect(x: r.minX - win.minX, y: r.minY - win.minY, width: r.width, height: r.height).integral
        CATransaction.commit()
        updateCursorLayer()
    }

    // ───────────────────────────── 转屏过场 ─────────────────────────────

    /// 方向翻了就把过场播一遍（见 `playTurn`）。首次布局只记住方向，不播
    private func turnIfNeeded(_ landscape: Bool) {
        let previous = lastLandscape
        lastLandscape = landscape
        guard let previous, previous != landscape, session.phase == .live else { return }
        playTurn(landscape)
    }

    /// 横竖屏切换的过场：切换一开始就把远端画面**彻底模糊掉**（一层深色玻璃盖上去），中央一颗轨道球
    /// 写着切换后的尺寸，等新方向的第一帧画面真的显示出来、尺寸也稳定了，玻璃才淡出、画面由模糊转清晰。
    ///
    /// 三条硬规矩（三端一致，Android 见 `PhoneSession.kt` 的 turnVeil，桌面端见 `styles.css` 的 `.turn-veil`）：
    /// 1. **不按固定时长收场**：收场条件是「被控端按新尺寸重建了画面 + 新尺寸下的第一帧已经显示 + 尺寸不再变」，
    ///    没有 delay(420) 这类拍脑袋的时长；
    /// 2. **不拿旧画面凑数**：模糊一盖上去旧画面就看不见了，清晰化只发生在新帧显示之后；
    /// 3. **过场期间拦触摸、结束立刻放行**：拦是 `turnHost.view.isUserInteractionEnabled`，放行就在收场的同一帧。
    /// 对方迟迟不动时 1.6 秒换「还在适配」文案、8 秒兜底收场，不会挂着一个不动的计时器。
    private func playTurn(_ landscape: Bool) {
        // 球上不写数字：转过去之后到底多大，只能拿旧尺寸「宽高互换」去猜（竖屏 1432 × 2644 互换出的
        // 2644 那种），猜出来的值几乎不会是对方最终建屏的尺寸，写上去就是误导。
        // 干脆不预设，等被控端把新尺寸报上来，`sessionChanged` 再把真值填进卡片
        beginTransition(landscape: landscape, size: nil, rebuild: false)
    }

    /// 菜单里的「重建画面」：发的就是那条 `restartCapture`，被控端重启采集的这段时间画面本来就是断的。
    /// 与其黑一下再猛地回来，不如把同一套过场盖上去 —— 玻璃糊掉旧画面、轨道球转起来，
    /// 等被控端重建出来的第一帧到了再淡开。尺寸没变，所以球上不写数字（写出来就是原地重复当前值）；
    /// 方向图标沿用当前方向，不假装要转屏
    func rebuildCapture() {
        session.system(.restartCapture)
        // 还连不上 / 已经断了的时候没有画面可盖，也就没有过场可言
        guard session.phase == .live else { return }
        beginTransition(landscape: view.bounds.width > view.bounds.height, size: nil, rebuild: true)
    }

    /// 转屏与「重建画面」共用的过场：先把旧画面彻底糊掉，再等新画面第一帧到了才淡开
    private func beginTransition(landscape: Bool, size: CGSize?, rebuild: Bool) {
        turnWork?.cancel()
        turnTicker?.invalidate()
        turnAnimator?.stopAnimation(true)
        turnUI.landscape = landscape
        turnUI.rebuild = rebuild
        // 转屏 / 重建画面的过场不走"正在连接"那套文案（首次连接会在返回后自己置上）
        turnUI.connecting = false
        turnUI.size = size
        turnUI.visible = true
        // 先拦触摸：从这一刻起手指落下的是旧画面坐标，放过去就是点错地方
        turnHost.view.isUserInteractionEnabled = true
        turnVeil.isHidden = false
        turnBaseVideoAlpha = video.alpha
        turnBaseGameAlpha = game.alpha
        // 玻璃淡进来（模糊由浅到满）+ 画面微缩：0.26 秒，前段陡的 easeOutCubic，看着像"一下就糊了"
        let animator = UIViewPropertyAnimator(
            duration: TurnMotion.inDuration,
            controlPoint1: TurnMotion.inCurve.0,
            controlPoint2: TurnMotion.inCurve.1
        ) {
            self.turnVeil.alpha = 1
            self.video.transform = CGAffineTransform(scaleX: TurnMotion.scale, y: TurnMotion.scale)
            self.game.transform = CGAffineTransform(scaleX: TurnMotion.scale, y: TurnMotion.scale)
        }
        turnAnimator = animator
        animator.startAnimation()
        // 起点：这一刻的尺寸 / 帧数。之后尺寸一变就重记，靠这两笔判断「新的画面到了没有」
        turnStartedAt = CACurrentMediaTime()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
            NSLog("[qh_turn] begin connecting=%d rebuild=%d", turnUI.connecting ? 1 : 0, turnUI.rebuild ? 1 : 0)
        }
        #endif
        turnStartSize = session.videoSize
        turnFramesAtSize = session.decoder.framesShown
        if videoSizeChangedAt < turnStartedAt { videoSizeChangedAt = turnStartedAt }
        // 0.12 秒一探：尺寸变了没有、新尺寸下的帧来了没有。用 Timer 而不是等系统回调，
        // 因为「帧数涨了」这种事不发通知，等不到。收场就把这个 Timer 掐掉，不留悬挂计时器
        let ticker = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.turnTick() }
        RunLoop.main.add(ticker, forMode: .common)
        turnTicker = ticker
        // 兜底：对方一直不重建（自适应分辨率关着、机器卡住、或者本来就不换方向）时不能一直盖着
        let work = DispatchWorkItem { [weak self] in self?.finishTurn() }
        turnWork = work
        // 三段分开给：连接场景等对方建屏，8 秒；转屏等它真的换好，4 秒；
        // 「重建画面」它本来就不改尺寸，硬等没意义，还是 0.9 秒（跟以前一样）
        let limit: TimeInterval
        if turnUI.connecting {
            limit = TurnMotion.giveUpAfter
        } else if turnUI.rebuild {
            limit = TurnMotion.turnIdleGiveUp
        } else {
            limit = TurnMotion.turnGiveUp
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit, execute: work)
    }

    /// 过场该不该收了：新尺寸的画面来了、第一帧显示了、尺寸也稳住了才算「切换成功」
    private func turnTick() {
        if !turnUI.visible {
            turnTicker?.invalidate()
            turnTicker = nil
            return
        }
        let now = CACurrentMediaTime()
        let elapsed = now - turnStartedAt
        // 首次连接：没有尺寸可比，也没有"切换"这回事 —— 连接成功、第一帧画上屏、尺寸稳住就散。
        // 门槛只有进动画那一档（模糊得先铺满，否则会"糊一下又清楚"），不额外等一个展示时长
        if turnUI.connecting {
            let shown = session.decoder.framesShown
            let firstFrame = session.phase == .live && shown > 0
            // 尺寸稳住 settle 这么久就散：首帧已经上屏了，尺寸不再变说明这块屏定了
            // （连接场景对方可能正在放视频、画面一直在动，用「没有新帧」反而不准，那说明画面正常在跑）。
            // settle 原来是 0.25：被控端报"第一帧出来了"和这一帧真的合成上屏之间还有一小截，
            // 0.25 经常不够，散开时屏幕上还是旧画面
            let steady = now - videoSizeChangedAt >= TurnMotion.settle
            // 这次连接默认就开着防窥：被控端先推的是真实屏，握手里确认之后才把防窥开起来。
            // 防窥没开起来之前不能散，否则就是「先闪一下真实屏、再黑一下」——
            // 桌面端（session.ts 的 awaitingPrivacy）、Android（RemoteSession.awaitingPrivacy）同一判据
            if elapsed >= TurnMotion.inDuration, firstFrame, steady, !session.awaitingPrivacy { finishTurn() }
            return
        }
        // 自适应分辨率关着的时候对方本来就不会重建那块屏，尺寸永远不变：这时本机重排完就算切换完成。
        // 「重建画面」本来就不改尺寸，同理不拿尺寸当条件
        let sizeMoved = turnUI.rebuild || !app.settings.adaptiveRes || session.videoSize != turnStartSize
        // 新尺寸下的第一帧已经画出来了（帧数比「尺寸变化那一刻」多），不是拿旧画面充数
        let shown = session.decoder.framesShown
        let frames = shown > turnFramesAtSize
        // 对方一点动静都没有：没换尺寸、也没有新帧 —— 说明它根本不会重建这块屏，
        // 再糊着只是让用户干等（自适应分辨率关着、老被控端不认 viewport 就是这种）。
        // 这时早点放画面出来，比对着模糊等到上限强。「重建画面」不看这条：它本来就要求新帧
        if !turnUI.rebuild, app.settings.adaptiveRes,
           elapsed >= TurnMotion.turnIdleGiveUp,
           session.videoSize == turnStartSize, shown == turnFramesAtSize {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
                NSLog("[qh_turn] idle-give-up +%.0fms", elapsed * 1000)
            }
            #endif
            finishTurn()
            return
        }
        // 画面「静下来」= 尺寸不再变（连续改尺寸时继续等）。
        // 以前这里还要求「最近 settle 这么久没有新帧」，被控端画面一直在动（视频、动画、光标闪）时
        // 那个条件永不成立，过场只能一路吃到兜底才散；「新画面真的到了」由上面的 `frames` 单独保证，
        // 不需要再靠「没帧」去推断静止
        let settled = now - videoSizeChangedAt >= TurnMotion.settle
        // 三道门都过才散：进动画走完（模糊没铺满时不许开始清晰化）、新尺寸的画面真的上屏、
        // 尺寸也稳住了。等不到就由 `turnGiveUp` 到点收场，不会一直糊着
        if elapsed >= TurnMotion.inDuration, sizeMoved, frames, settled {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
                NSLog("[qh_turn] ready +%.0fms settle=%.0fms", elapsed * 1000, (now - videoSizeChangedAt) * 1000)
            }
            #endif
            finishTurn()
        }
    }

    private func finishTurn() {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
            NSLog("[qh_turn] finish +%.0fms", (CACurrentMediaTime() - turnStartedAt) * 1000)
        }
        #endif
        turnWork?.cancel()
        turnWork = nil
        turnTicker?.invalidate()
        turnTicker = nil
        guard turnUI.visible else { return }
        turnUI.visible = false
        turnUI.rebuild = false
        turnUI.connecting = false
        // 放行就在这一帧：过场结束立刻能点
        turnHost.view.isUserInteractionEnabled = false
        // 由模糊转清晰：玻璃 0.52 秒淡出（easeOutQuint，尾巴长），画面从 0.988 缩回原大小
        turnAnimator?.stopAnimation(true)
        let animator = UIViewPropertyAnimator(
            duration: TurnMotion.outDuration,
            controlPoint1: TurnMotion.outCurve.0,
            controlPoint2: TurnMotion.outCurve.1
        ) {
            self.turnVeil.alpha = 0
            self.video.transform = .identity
            self.game.transform = .identity
        }
        turnAnimator = animator
        animator.startAnimation()
        // 淡出完成后把这块全屏模糊彻底藏掉（见 turnVeil 初始化）：留着就是白耗 GPU
        animator.addCompletion { [weak self] _ in
            guard let self, self.turnAnimator === animator else { return }
            self.turnVeil.alpha = 0
            self.turnVeil.isHidden = true
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "QhandTurnTest") {
                NSLog("[qh_turn] veil-gone +%.0fms", (CACurrentMediaTime() - self.turnStartedAt) * 1000)
            }
            #endif
        }
        if video.alpha != turnBaseVideoAlpha { video.alpha = turnBaseVideoAlpha }
        if game.alpha != turnBaseGameAlpha { game.alpha = turnBaseGameAlpha }
        // 收场之后「等待画面」那层该不该露出来（有画面就藏、真没画面才让转圈说话）由它自己判断
        updateOverlay()
    }

    // ───────────────────────────── 方向、模式 ─────────────────────────────

    /// 设置变了：操作方式 / 本机光标原来在控制栏上各有一颗按钮，现在只在设置页里改，
    /// 改完当前这次连线要立刻按新的来（拖动窗口时露不露本地光标也是同一批设置）
    private func settingsChanged() {
        _ = app.settings.touchMode
        _ = app.settings.localCursor
        _ = app.settings.wheelSpeed
        _ = app.settings.touchScrollFling
        updateMode()
        updateCursorLayer()
    }

    /// 菜单里的「旋转画面」：请系统把界面转到另一个方向。
    ///
    /// 横竖屏平时完全交给系统那把锁（见 `supportedInterfaceOrientations`）；这里只是想主动转一次，
    /// 所以临时把方向收窄成目标方向、转完立刻放回 `.all` —— 否则用户之后再怎么拿手机都转不动了
    /// （系统锁只管没被限定方向时的自动旋转）。系统锁着的时候这次请求会被系统忽略，界面不动。
    func rotate() {
        let portrait = !(view.bounds.height > view.bounds.width)
        let mask: UIInterfaceOrientationMask = portrait ? .portrait : .landscape
        AppDelegate.orientationLock = mask
        setNeedsUpdateOfSupportedInterfaceOrientations()
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        // 转完屏布局会跟着变，viewDidLayoutSubviews 里按新的可用尺寸重报一次分辨率
        DispatchQueue.main.async { [weak self] in
            AppDelegate.orientationLock = .all
            self?.setNeedsUpdateOfSupportedInterfaceOrientations()
            self?.viewportChanged()
        }
    }

    /// 可用画面尺寸变了（横竖屏切换、键盘收起 / 弹出）：把新尺寸报给被控端
    ///
    /// 拖一下再发：转屏动画里 layout 会连着来好几次，只要最后那次的尺寸。
    private func viewportChanged() {
        viewportWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.session.viewportChanged() }
        viewportWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    /// 操作方式：手机（能接收触摸就多点触摸，否则直通），电脑按设置（自动 = 触控板）或者菜单里的选择
    private func updateMode() {
        let os = session.os
        if os.isPhone {
            gestures.mode = (session.hello?.touch ?? false) ? .multitouch : .passthrough
        } else {
            gestures.mode = app.settings.touchMode == "touch" ? .touch : .trackpad
        }
        // 双指滑动的速度与惯性（设置里的两项，改完当前连线立刻生效；1…10 映射成 0.4…1.75 倍）
        let speed = CGFloat(min(max(app.settings.wheelSpeed, 1), 10))
        gestures.wheelScale = 0.4 + 0.15 * (speed - 1)
        gestures.fling = app.settings.touchScrollFling
        gestures.relative = relative
        setNeedsUpdateOfPrefersPointerLocked()
        updateCursorLayer()
    }

    // ───────────────────────────── 光标 ─────────────────────────────

    private static let defaultCursor: CGImage = {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 18, height: 26))
        let img = r.image { ctx in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 1, y: 1))
            p.addLine(to: CGPoint(x: 1, y: 21))
            p.addLine(to: CGPoint(x: 6, y: 16.5))
            p.addLine(to: CGPoint(x: 9.5, y: 24.5))
            p.addLine(to: CGPoint(x: 12.5, y: 23))
            p.addLine(to: CGPoint(x: 9, y: 15))
            p.addLine(to: CGPoint(x: 15.5, y: 15))
            p.close()
            UIColor.black.setFill()
            p.fill()
            UIColor.white.setStroke()
            p.lineWidth = 1.4
            p.stroke()
        }
        return img.cgImage!
    }()

    private func cursorChanged(_ c: CursorState) {
        let was = gestures.relative
        gestures.relative = relative
        if was != gestures.relative {
            if !gestures.relative { lockSuspended = false }
            setNeedsUpdateOfPrefersPointerLocked()
        }
        updateCursorLayer()
    }

    /// 本机画的光标：触控板模式在指针的位置，鼠标在鼠标的位置；对方隐藏了光标、相对移动时不画
    private func updateCursorLayer() {
        let c = session.cursor
        let mouse = hoverPoint != nil
        let show = session.phase == .live && !session.os.isPhone && !relative && c.visible
            && (gestures.mode == .trackpad || mouse) && (!c.inFrame || app.settings.localCursor)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard show else {
            cursorLayer.isHidden = true
            return
        }
        // 光标层挂在窗口里（跟着画面一起被裁），坐标要从根视图换到窗口坐标系
        let win = windowRect()
        let rect = contentRect.offsetBy(dx: -win.minX, dy: -win.minY)
        let img: CGImage
        let size: CGSize
        let hot: CGPoint
        if let custom = c.image {
            // 光标图像是被控端显示器的像素：按画面显示的比例缩放（画面可能比对方的屏幕小）
            let d = session.displays.first { $0.index == session.currentDisplay }
            let srcW = CGFloat(d?.width ?? Int(session.videoSize?.width ?? CGFloat(custom.width)))
            let scale = max(0.5, min(rect.width / max(srcW, 1), 2.5))
            img = custom
            size = CGSize(width: CGFloat(custom.width) * scale, height: CGFloat(custom.height) * scale)
            hot = CGPoint(x: CGFloat(c.hotX) * scale, y: CGFloat(c.hotY) * scale)
        } else {
            img = Self.defaultCursor
            size = CGSize(width: 18, height: 26)
            hot = CGPoint(x: 1, y: 1)
        }
        let p = mouse
            ? CGPoint(x: hoverPoint!.x - win.minX, y: hoverPoint!.y - win.minY)
            : CGPoint(x: rect.minX + rect.width * gestures.cursorX, y: rect.minY + rect.height * gestures.cursorY)
        cursorLayer.contents = img
        cursorLayer.frame = CGRect(x: p.x - hot.x, y: p.y - hot.y, width: size.width, height: size.height)
        cursorLayer.isHidden = false
    }

    // ───────────────────────────── 触摸 ─────────────────────────────

    func touches(_ set: Set<UITouch>, _ event: UIEvent?, _ phase: UITouch.Phase) {
        // 只能看的（对方是 iPhone / iPad）也照样处理手势：双指缩放本机的画面，发出去的输入在会话那里丢掉
        guard session.phase == .live else { return }
        var fingers: [UITouch] = []
        for t in set {
            if t.type == .indirectPointer {
                mouseTouch(t, event, phase)
            } else {
                fingers.append(t)
            }
        }
        guard !fingers.isEmpty else { return }
        let ms = (fingers.first?.timestamp ?? 0) * 1000
        func p(_ t: UITouch) -> Gestures.P {
            let id = touchIds[ObjectIdentifier(t)] ?? 0
            let l = t.location(in: view)
            return Gestures.P(id: id, x: l.x, y: l.y)
        }
        switch phase {
        case .began:
            for t in fingers {
                touchIds[ObjectIdentifier(t)] = nextTouchId
                nextTouchId += 1
                let first = activeTouches.isEmpty
                activeTouches[ObjectIdentifier(t)] = t
                if first {
                    gestures.down(p(t), ms)
                } else {
                    gestures.pointerDown(p(t), activeTouches.values.map(p), ms)
                }
            }
        case .moved:
            gestures.move(activeTouches.values.map(p), ms)
        case .ended:
            for t in fingers {
                activeTouches[ObjectIdentifier(t)] = nil
                let remaining = activeTouches.count
                if remaining == 0 { gestures.up(p(t), ms) } else { gestures.pointerUp(p(t), remaining: remaining, ms) }
                touchIds[ObjectIdentifier(t)] = nil
            }
        default:
            for t in fingers {
                activeTouches[ObjectIdentifier(t)] = nil
                touchIds[ObjectIdentifier(t)] = nil
            }
            if activeTouches.isEmpty { gestures.cancel() }
        }
        if activeTouches.isEmpty { touchIds.removeAll() }
    }

    // ── Gestures.Out ──

    func toRemote(_ p: CGPoint) -> CGPoint? {
        guard session.videoSize != nil else { return nil }
        let r = contentRect
        guard r.width > 0, r.height > 0 else { return nil }
        return CGPoint(x: min(max((p.x - r.minX) / r.width, 0), 1), y: min(max((p.y - r.minY) / r.height, 0), 1))
    }

    func contentSize() -> CGSize { contentRect.size }

    func move(_ nx: CGFloat, _ ny: CGFloat) {
        session.input([Input.move(Double(nx), Double(ny))], now: false)
        if hoverPoint == nil { updateCursorLayer() }
    }

    /// 相对移动：画面宽 / 高的比例 → 对方显示器的像素
    func delta(_ nx: CGFloat, _ ny: CGFloat) {
        let d = session.displays.first { $0.index == session.currentDisplay }
        let w = CGFloat(d?.width ?? Int(session.videoSize?.width ?? 1920))
        let h = CGFloat(d?.height ?? Int(session.videoSize?.height ?? 1080))
        sendDelta(nx * w, ny * h)
    }

    private func sendDelta(_ dx: CGFloat, _ dy: CGFloat) {
        deltaRemainder.x += dx
        deltaRemainder.y += dy
        let ix = Int(deltaRemainder.x.rounded(.towardZero)), iy = Int(deltaRemainder.y.rounded(.towardZero))
        guard ix != 0 || iy != 0 else { return }
        deltaRemainder.x -= CGFloat(ix)
        deltaRemainder.y -= CGFloat(iy)
        session.input([Input.delta(ix, iy)], now: false)
    }

    /// 游戏按键上的拖动（点）→ 转视角
    private func look(_ dx: CGFloat, _ dy: CGFloat) {
        guard relative else { return }
        let size = contentRect.size
        guard size.width > 0, size.height > 0 else { return }
        let g = gestures.lookGain ?? 1
        delta(dx / size.width * g, dy / size.height * g)
    }

    func button(_ b: String, _ down: Bool) { session.input([Input.button(b, down)]) }
    func wheel(_ dx: Int, _ dy: Int) { session.input([Input.wheel(dx, dy)]) }

    func zoom(_ factor: CGFloat, _ focus: CGPoint) {
        let old = zoom
        zoom = min(max(zoom * factor, 1), 6)
        let f = zoom / old
        // 以手指为中心缩放
        let r = contentRect
        let cx = r.midX, cy = r.midY
        offset.x += (focus.x - cx) * (1 - f)
        offset.y += (focus.y - cy) * (1 - f)
        layoutVideo()
        zoomChanged()
    }

    func pan(_ dx: CGFloat, _ dy: CGFloat) {
        // 不再要求放大才能拖：铺满窗口之后画面本来就比窗口大，溢出那块得让人拖出来看
        // （能拖多远由 `clampOffset` 兜住，拖到头就停，不会拖出空边）
        offset.x += dx
        offset.y += dy
        layoutVideo()
    }

    /// 触控板模式：指针走到边上时画面跟着走
    func follow() {
        let win = windowRect()
        let fill = fillRect()
        guard zoom > 1 || fill.width > win.width || fill.height > win.height else {
            updateCursorLayer()
            return
        }
        let r = contentRect
        let avail = win.insetBy(dx: 40, dy: 40)
        let p = CGPoint(x: r.minX + r.width * gestures.cursorX, y: r.minY + r.height * gestures.cursorY)
        if p.x < avail.minX { offset.x += avail.minX - p.x }
        if p.x > avail.maxX { offset.x -= p.x - avail.maxX }
        if p.y < avail.minY { offset.y += avail.minY - p.y }
        if p.y > avail.maxY { offset.y -= p.y - avail.maxY }
        layoutVideo()
    }

    private func zoomChanged() {
        let r = contentRect
        let s = view.window?.screen.scale ?? UIScreen.main.scale
        session.setZoom(zoom > 1.05, shown: CGSize(width: r.width * s, height: r.height * s))
    }

    func fitScreen() {
        zoom = 1
        offset = .zero
        layoutVideo()
        zoomChanged()
    }

    func haptic() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }

    func ripple(_ p: CGPoint) {
        let l = CAShapeLayer()
        l.path = UIBezierPath(ovalIn: CGRect(x: -22, y: -22, width: 44, height: 44)).cgPath
        l.position = p
        l.fillColor = UIColor(white: 1, alpha: 0.28).cgColor
        l.strokeColor = UIColor(white: 1, alpha: 0.6).cgColor
        l.lineWidth = 1.5
        l.zPosition = 20
        view.layer.addSublayer(l)
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.5
        scale.toValue = 1.3
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let g = CAAnimationGroup()
        g.animations = [scale, fade]
        g.duration = 0.35
        g.isRemovedOnCompletion = false
        g.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.add(g, forKey: nil)
        CATransaction.commit()
    }

    func toggleKeyboard() { setKeyboard(!keyField.isFirstResponder) }

    func touch(_ id: Int, _ phase: String, _ nx: CGFloat, _ ny: CGFloat) {
        session.input([Input.touch(id, phase, Double(nx), Double(ny))], now: phase != "move")
    }

    // ───────────────────────────── 键盘 ─────────────────────────────

    /// Dock 上的「显示器」键：切到下一块屏（只有一块屏时这颗键在 Dock 上是灰的）
    ///
    /// 和悬浮菜单里那个 Picker 走同一条命令（`RemoteSession.selectDisplay`），
    /// 区别只是菜单要展开两层才点得到，Dock 上一下就到。
    private func cycleDisplay() {
        let list = session.displays
        guard list.count > 1 else { return }
        let i = list.firstIndex { $0.index == session.currentDisplay } ?? -1
        session.selectDisplay(list[(i + 1) % list.count].index)
    }

    func setKeyboard(_ on: Bool) {
        if on {
            game.releaseAll()
            keyField.becomeFirstResponder()
        } else {
            keyField.resignFirstResponder()
            becomeFirstResponder()
        }
    }

    @objc private func keyboardFrame(_ n: Notification) {
        var h: CGFloat = 0
        if n.name != UIResponder.keyboardWillHideNotification, let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            let local = view.convert(f, from: nil)
            h = max(0, view.bounds.maxY - local.minY)
        }
        if h == keyboardHeight { return }
        keyboardHeight = h
        // 打字的时候游戏按键收起来（画面缩到键盘上面了，按钮挤在一起也按不准）
        game.isHidden = h > 0
        // 先按新的键盘高度算出「画面该往上让多少」，再让布局把画面摆到新位置：
        // 这一步必须排在 layoutIfNeeded 之前，否则画面会先按旧位置渲染一帧、再跳上去
        computeKeyboardShift()
        UIView.animate(withDuration: 0.25) {
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !hardwareKeys(presses, true) { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !hardwareKeys(presses, false) { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !hardwareKeys(presses, false) { super.pressesCancelled(presses, with: event) }
    }

    /// 外接键盘的 ⌘⇧F 是不是还按着（按住时系统会连发，切一次就够）
    private var fillChordHeld = false

    /// ⌘⇧F：开了就关、关了开。写回设置里「连接默认」那一项（`AppSettings.fillRemote`，和设置页那个开关
    /// 同一个），再按新的意思告诉对方一次——正连着的这台立刻跟着变（见 `RemoteSession.setFillWindows`）
    private func toggleFillWindows() {
        let on = !session.fillWindows
        app.settings.fillRemote = on
        session.setFillWindows(on)
    }

    /// 外接键盘：按物理键发（游戏要按下 / 松开）；长按 Esc 放开锁定的鼠标
    private func hardwareKeys(_ presses: Set<UIPress>, _ down: Bool) -> Bool {
        guard session.phase == .live, !session.viewOnly else { return false }
        var handled = false
        for p in presses {
            // ⌘⇧F：切换「让对方窗口铺满」（控制端的连接默认，见 `toggleFillWindows`）。外接键盘的键一律发给对方，
            // 只有这一个组合留在本机：要不要铺满是本机的意思，不该当成按键打到对面去
            if let key = p.key, key.modifierFlags.contains(.command), key.modifierFlags.contains(.shift),
               KeyMap.code(hid: key.keyCode.rawValue) == "KeyF" {
                handled = true
                if down {
                    if !fillChordHeld {
                        fillChordHeld = true
                        toggleFillWindows()
                    }
                } else {
                    fillChordHeld = false
                }
                continue
            }
            guard let key = p.key, let code = KeyMap.code(hid: key.keyCode.rawValue) else { continue }
            handled = true
            if down {
                if pressed.contains(code) { continue }
                pressed.insert(code)
            } else {
                guard pressed.remove(code) != nil else { continue }
            }
            session.input([Input.key(code, down)])
            if code == "Escape" {
                if down {
                    escDownAt = CACurrentMediaTime()
                } else if let t = escDownAt, CACurrentMediaTime() - t > 0.6, relative {
                    releasePointer()
                }
            }
        }
        return handled
    }

    private func releaseKeys() {
        if !pressed.isEmpty {
            session.input(pressed.map { Input.key($0, false) })
            pressed.removeAll()
        }
    }

    private func releasePointer() {
        session.mouseLock = false
        lockSuspended = true
        gestures.relative = relative
        setNeedsUpdateOfPrefersPointerLocked()
        updateCursorLayer()
    }

    @objc private func resignActive() {
        game.releaseAll()
        releaseKeys()
        session.input([Input.releaseAll()])
    }

    // ───────────────────────────── 鼠标 ─────────────────────────────

    @objc private func mouseConnected(_ n: Notification) {
        if let m = n.object as? GCMouse { setupMouse(m) }
    }

    @objc private func mouseDisconnected(_ n: Notification) {
        mice.removeAll { $0 === n.object as? GCMouse }
        setNeedsUpdateOfPrefersPointerLocked()
    }

    private func setupMouse(_ m: GCMouse) {
        guard !mice.contains(where: { $0 === m }), let input = m.mouseInput else { return }
        mice.append(m)
        input.mouseMovedHandler = { [weak self] _, dx, dy in
            guard let self, self.session.phase == .live, self.relative else { return }
            self.sendDelta(CGFloat(dx), CGFloat(-dy))
        }
        let buttons: [(GCControllerButtonInput?, String)] = [
            (input.leftButton, "left"), (input.rightButton, "right"), (input.middleButton, "middle"),
            (input.auxiliaryButtons?.first, "back"), (input.auxiliaryButtons?.dropFirst().first, "forward"),
        ]
        for (b, name) in buttons {
            b?.pressedChangedHandler = { [weak self] _, _, down in
                guard let self, self.session.phase == .live, !self.session.viewOnly else { return }
                if down { self.lockSuspended = false; self.setNeedsUpdateOfPrefersPointerLocked() }
                if !self.relative, let p = self.hoverPoint, let r = self.toRemote(p) { self.session.input([Input.move(r.x, r.y)]) }
                self.session.input([Input.button(name, down)])
            }
        }
        setNeedsUpdateOfPrefersPointerLocked()
    }

    /// 没有 GameController 的鼠标时（例如模拟器）：鼠标按下也是一种触摸
    private func mouseTouch(_ t: UITouch, _ e: UIEvent?, _ phase: UITouch.Phase) {
        let p = t.location(in: view)
        hoverPoint = p
        if !relative, let r = toRemote(p) { session.input([Input.move(r.x, r.y)], now: phase != .moved) }
        updateCursorLayer()
        guard mice.isEmpty, !session.viewOnly else { return }
        switch phase {
        case .began:
            let b = (e?.buttonMask.contains(.secondary) ?? false) ? "right" : "left"
            mouseButtonDown = b
            session.input([Input.button(b, true)])
        case .ended, .cancelled:
            if let b = mouseButtonDown { session.input([Input.button(b, false)]) }
            mouseButtonDown = nil
        default: break
        }
    }

    @objc private func hover(_ g: UIHoverGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            let p = g.location(in: view)
            hoverPoint = p
            if session.phase == .live, !relative, !session.viewOnly, let r = toRemote(p) {
                session.input([Input.move(r.x, r.y)], now: false)
            }
        default:
            hoverPoint = nil
        }
        updateCursorLayer()
    }

    /// 底部边缘上滑：这里什么都不做 —— 目的只是让这条手势归 App，
    /// 系统那条「上滑回桌面」就不会在第一次上滑时抢走（见上面挂手势那段的注释）
    @objc private func homeEdgeHeld(_ g: UIScreenEdgePanGestureRecognizer) {
        if g.state == .began { _ = g.translation(in: view) }
    }

    @objc private func scroll(_ g: UIPanGestureRecognizer) {
        guard session.phase == .live, !session.viewOnly else { return }
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        let dx = Int(-t.x * Gestures.wheelPerPx), dy = Int(t.y * Gestures.wheelPerPx)
        if dx != 0 || dy != 0 { session.input([Input.wheel(dx, dy)], now: false) }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        session.phase == .live && !session.os.isPhone ? .hidden() : nil
    }

    // ───────────────────────────── 功能面板 ─────────────────────────────

    /// 菜单里那些动作：浮层常驻，所以 actions 只在进会话时取一次，里面引用 self 全走 weak
    private var orbActions: SessionMenuActions {
        SessionMenuActions(
            keyboard: { [weak self] in self?.orbThen { self?.setKeyboard(true) } },
            fit: { [weak self] in self?.orbThen { self?.fitScreen() } },
            // 窗口满屏是一颗开关，不收起面板：开着时面板里那一行要能立刻显示新状态
            fillWindows: { [weak self] in self?.toggleFillWindows() },
            rotate: UIDevice.current.userInterfaceIdiom == .phone ? { [weak self] in self?.orbThen { self?.rotate() } } : nil,
            files: { [weak self] in self?.orbThen { self?.pickFiles() } },
            tips: { [weak self] in self?.orbThen { self?.showTips() } },
            disconnect: { [weak self] in self?.orbThen { self?.disconnect(confirm: true) } },
            minimize: { [weak self] in self?.orbThen { self?.app.showingSession = false } },
            rebuildCapture: { [weak self] in self?.orbThen { self?.rebuildCapture() } },
            close: { [weak self] in self?.closeOrb() },
            // 快捷键页：读 Dock 现在放的是哪几颗，改完写回偏好并让 Dock 条重读一次
            dockItems: { [weak self] in
                guard let self else { return [] }
                return DockStore.load(os: self.session.os)
            },
            setDockItems: { [weak self] items in
                guard let self else { return }
                DockStore.save(items)
                self.dockState.reloadToken += 1
            }
        )
    }

    /// 建浮层（进会话就调一次，之后一直用这一个）：建好先藏起来，点按钮才亮出来。
    /// 这样打开那一下不再现建 SwiftUI 树、不再等液态玻璃首帧渲染
    private func installOrb() {
        guard orbHost == nil else { return }
        let host = QhandHostingController(rootView: OrbToolbar(app: app, session: session,
                                                           anchor: orbAnchor, actions: orbActions))
        host.view.backgroundColor = .clear
        host.overrideUserInterfaceStyle = .dark
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // 只做透明、不做 `isHidden`：隐藏的 host 不会排版渲染，等打开时还是要现算一遍首帧。
        // 透明视图不接收触摸（UIKit 命中测试跳过 alpha≈0 的视图），也不会挡住下面的画面
        host.view.alpha = 0
        host.view.isUserInteractionEnabled = false
        // 垫在 Dock 下面：面板浮在画面上、但不挡 Dock —— 开着面板照样能点 Dock 上的键
        view.insertSubview(host.view, belowSubview: dockContainer)
        host.didMove(toParent: self)
        orbHost = host
        syncOrbAnchor()
    }

    private func openOrb() {
        game.releaseAll()
        releaseKeys()
        installOrb()
        guard let host = orbHost else { return }
        orbOpen = true
        dockState.featureOpen = true
        // 每次打开都回主菜单第一页，并按合并按钮现在的位置重排（转屏、Dock 换边都跟得上）
        orbAnchor.opens &+= 1
        host.view.frame = view.bounds
        syncOrbAnchor()
        host.view.isUserInteractionEnabled = true
        if host.view.alpha < 1 {
            host.view.alpha = 0
            // 只留一点点淡入：玻璃自己的 morph 已经给了「从按钮里长出来」的观感，
            // 再叠一段长动画就是用户说的「菜单要等一下才出来、不跟手」
            UIView.animate(withDuration: 0.09) { host.view.alpha = 1 }
        }
    }

    private func closeOrb() {
        guard let host = orbHost, orbOpen else { return }
        orbOpen = false
        dockState.featureOpen = false
        host.view.isUserInteractionEnabled = false
        // 浮层不销毁，只隐身：下次点直接亮出来
        UIView.animate(withDuration: 0.1, animations: { host.view.alpha = 0 })
        // 收起后键盘焦点回到画面（外接键盘接着能用）
        if !keyField.isFirstResponder { becomeFirstResponder() }
    }

    /// 把 Dock 右端那颗合并按钮的中心告诉浮层：浮层贴着它展开（竖屏往上、横屏往左）。
    ///
    /// 这颗按钮是整条 Dock 最外侧那一颗，位置由 Dock 玻璃的内缩 + Dock 条自己的 padding 决定，
    /// 所以这里按 `layoutDock` 算出来的容器 frame 反推 —— 转屏、Dock 换边、面板开合都跟着走
    private func syncOrbAnchor() {
        let f = dockContainer.frame
        let insets = view.safeAreaInsets
        let half: CGFloat = 15
        let c: CGPoint
        if landscape {
            // 玻璃贴边侧内缩 `glassInsetSide`、Dock 条贴边侧 5；玻璃底部内缩 `glassInsetBottom`、底部 10。
            // Dock 换到左边时这一整套左右镜像
            c = CGPoint(x: dockState.dockOnLeft
                        ? f.maxX - SessionDock.glassInsetSide - 5 - half
                        : f.minX + SessionDock.glassInsetSide + 5 + half,
                        y: f.maxY - SessionDock.glassInsetBottom - 10 - half)
        } else {
            // 玻璃右侧内缩 `glassInsetBottom`、Dock 条 trailing 10；玻璃底部内缩 `glassInsetSide`、底部 5
            c = CGPoint(x: f.maxX - SessionDock.glassInsetBottom - 10 - half,
                        y: f.maxY - SessionDock.glassInsetSide - 5 - half)
        }
        func put(_ kp: ReferenceWritableKeyPath<OrbAnchor, CGFloat>, _ v: CGFloat) {
            if abs(orbAnchor[keyPath: kp] - v) > 0.5 { orbAnchor[keyPath: kp] = v }
        }
        put(\.x, c.x)
        put(\.y, c.y)
        put(\.radius, half)
        // 面板不许压到 Dock 玻璃：竖屏给玻璃顶边的 y，横屏给玻璃左边的 x（`SessionDock.body` 的 padding
        // 让玻璃在容器里内缩，竖屏顶边不缩、横屏左边不缩，所以直接取容器对应边）
        put(\.dockOuter, landscape ? (dockState.dockOnLeft ? f.maxX : f.minX) : f.minY)
        // 功能面板落在**键位面板那一块**：位置和尺寸都照键位面板算，两块面板占同一个位置。
        // 竖屏 Dock 是贴底的横条 —— 面板就在条上面（玻璃左右各内缩 `glassInsetSide`、
        // 高 `panelHeight`、底边离条 `panelGap`）；横屏 Dock 是竖条 —— 面板在它靠画面那一侧
        // （宽 `panelWidth`、上下跟玻璃齐平、离条 `panelGap`）。
        // 这里取的是「条本身」的边沿，所以键位面板展开与否算出来都是同一个位置
        let barLen = SessionDock.barHeight
        if landscape {
            let barInner = dockState.dockOnLeft
                ? f.minX + SessionDock.glassInsetBottom + barLen
                : f.maxX - SessionDock.glassInsetBottom - barLen
            let w = SessionDock.panelWidth
            put(\.cardW, w)
            put(\.cardX, dockState.dockOnLeft ? barInner + SessionDock.panelGap
                                              : barInner - SessionDock.panelGap - w)
            put(\.cardY, f.minY + SessionDock.glassInsetSide)
            put(\.cardH, f.height - 2 * SessionDock.glassInsetSide)
        } else {
            let barTop = f.maxY - SessionDock.glassInsetBottom - barLen
            let w = f.width - 2 * SessionDock.glassInsetSide
            // 竖屏高度跟横屏那一块**同一个宽高比**：横屏那块宽 `panelWidth`、高 = 屏幕短边减去
            // 上下两侧的玻璃内缩（横屏时上下方向就是竖屏的左右方向）。竖屏按同一比例把高度放大，
            // 两块面板只是朝向不同，形状是同一块 —— 行高 44 之后竖屏 292 已经装不下几行了
            let shortSide = min(view.bounds.width, view.bounds.height)
            let aspectH = shortSide - 2 * SessionDock.glassInsetSide
            let want = w * aspectH / SessionDock.panelWidth
            // 上沿给画面和安全区留一条，别让面板一路顶到屏幕顶上；算出来比原来还矮就按原来的来
            let room = barTop - SessionDock.panelGap - insets.top - SessionDock.panelTopGap
            let h = max(min(want, room), SessionDock.panelHeight)
            put(\.cardH, h)
            put(\.cardY, barTop - SessionDock.panelGap - h)
            put(\.cardX, f.minX + SessionDock.glassInsetSide)
            put(\.cardW, w)
        }
        if orbAnchor.dockVertical != landscape { orbAnchor.dockVertical = landscape }
        if orbAnchor.dockOnLeft != dockState.dockOnLeft { orbAnchor.dockOnLeft = dockState.dockOnLeft }
        put(\.top, insets.top)
        put(\.bottom, insets.bottom)
        // 横屏刘海那一侧的安全区（竖屏时左右都是 0）：状态条左右端按它让开
        put(\.leading, insets.left)
        put(\.trailing, insets.right)
        let right = c.x > view.bounds.midX
        if orbAnchor.right != right { orbAnchor.right = right }
    }

    /// 浮层里点完一个动作：先收起浮层，再做（键盘、文件这类会自己弹东西的，别叠在浮层上）
    private func orbThen(_ f: @escaping () -> Void) {
        closeOrb()
        if !keyField.isFirstResponder { becomeFirstResponder() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: f)
    }

    /// 游戏按键的布局管理页（浮层里放不下，单独一页）
    private func openGame() {
        let page = NavigationStack {
            GamePage(app: app, session: session, edit: { [weak self] l in
                self?.presentedViewController?.dismiss(animated: true) { self?.editGame(l) }
            })
        }
        let host = QhandHostingController(rootView: page)
        host.overrideUserInterfaceStyle = .dark
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 28
        }
        present(host, animated: true)
    }

    // ── 解锁屏幕 ──

    /// 弹窗要一次对方的锁屏密码。会话不在 live（还在连、对方已下线）或者对方没开远程解锁时不弹：
    /// 悬浮菜单里那一行也是同一个条件，不会出现点了没反应的情况
    private func presentUnlock(_ reason: UnlockFailure?) {
        guard session.phase == .live, session.unlockable else { return }
        // 已经压着别的页（游戏、文件选择、上一次的解锁弹窗）：不往上叠
        guard presentedViewController == nil else { return }
        closeOrb()
        // 收起远程会话的隐藏输入框：不然弹窗的密码框抢不到焦点（键盘还是那一个）
        keyField.resignFirstResponder()
        let host = QhandHostingController(rootView: UnlockDialog(session: session, reason: reason, done: { [weak self] in
            // 弹窗关掉之后把隐藏输入框接回去，硬键盘继续直接打到对方。
            // 等一小会儿：这时候 dismiss 的动画还没走完，presentedViewController 还挂着
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard let self, self.presentedViewController == nil else { return }
                if !self.keyField.isFirstResponder { self.becomeFirstResponder() }
            }
        }))
        host.overrideUserInterfaceStyle = .dark
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = false
            sheet.preferredCornerRadius = 28
        }
        present(host, animated: true)
    }

    private func dismissThen(_ f: @escaping () -> Void) {
        if let p = presentedViewController {
            p.dismiss(animated: true) { [weak self] in
                if self?.keyField.isFirstResponder == false { self?.becomeFirstResponder() }
                f()
            }
        } else {
            f()
        }
    }

    private func pickFiles() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = filePickerDelegate
        present(picker, animated: true)
    }

    private lazy var filePickerDelegate = FilePickerDelegate { [weak self] urls in
        guard let self else { return }
        ClipFiles.offer(urls, to: self.session)
    }

    private func editGame(_ layout: GameLayout) {
        // 进编辑页前先把手里的按键全松掉：编辑期间画面被压暗、按键层也藏起来了，
        // 不松的话远端会一直收到「按住」的状态，退出后还按着
        game.releaseAll()
        game.isHidden = true
        let editor = GameEditor(app: app, original: layout, os: session.os, done: { [weak self] in
            guard let self else { return }
            // 退出编辑（点“完成”或“取消”）同样先松键再恢复按键层
            self.game.releaseAll()
            self.dismiss(animated: true)
            self.game.isHidden = self.keyboardHeight > 0
        })
        let host = QhandHostingController(rootView: editor)
        host.modalPresentationStyle = .overFullScreen
        host.view.backgroundColor = .clear
        host.overrideUserInterfaceStyle = .dark
        present(host, animated: true)
    }

    private func showTips() {
        let mode: Gestures.Mode = gestures.mode
        let host = QhandHostingController(rootView: GestureTips(mode: mode, os: session.os))
        host.overrideUserInterfaceStyle = .dark
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }

    func disconnect(confirm: Bool) {
        guard confirm, session.phase == .live else {
            close()
            return
        }
        let a = UIAlertController(title: L.t("disconnect_title"), message: L.t("disconnect_text", session.hostName), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: L.t("cancel"), style: .cancel))
        a.addAction(UIAlertAction(title: L.t("disconnect"), style: .destructive) { [weak self] _ in self?.close() })
        present(a, animated: true)
    }

    private func close() {
        game.releaseAll()
        releaseKeys()
        // 会话结束：首页卡片上那张"此刻画面"立刻作废，退回对方壁纸
        LiveMirror.shared.clear(code: session.code)
        app.closeSession()
    }
}

/// 远程画面上界面层的状态（SwiftUI 部分观察）
@Observable
final class SessionUIState {
    var hasVideo = false
}

final class FilePickerDelegate: NSObject, UIDocumentPickerDelegate {
    let picked: ([URL]) -> Void
    init(_ f: @escaping ([URL]) -> Void) { picked = f }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { picked(urls) }
}

/// 把远程画面（UIKit）全屏推出来、收回去（AppModel.showingSession 改了就调用）
enum SessionPresenter {
    /// 重试用的一次性任务与已试次数
    private static var retry: DispatchWorkItem?
    private static var attempts = 0
    /// 最多重试这么多拍（每拍 0.15 秒，合计约 1.5 秒）：足够等一张 sheet 的关闭动画走完
    private static let maxAttempts = 10

    /// 同步一次呈现状态。
    ///
    /// **为什么要重试**：握手成功（`onHello` → `.live`）那一刻，发起连接的那张 sheet
    /// （添加设备 / 配对码）可能还在关闭动画里。此时窗口最上层是那张正在消失的 sheet，
    /// 把会话页 present 到它身上，sheet 一关就把它一起收走 —— 表现就是「设备已经出现在首页，
    /// 但就是不进控制页」，过一会儿会话自己断了才弹「连接失败」。
    /// 所以拿不到稳定的宿主时不硬塞，稍后再同步一次。
    static func sync(_ app: AppModel) {
        retry?.cancel()
        retry = nil
        if apply(app) {
            attempts = 0
            return
        }
        attempts += 1
        guard attempts <= maxAttempts else {
            attempts = 0
            return
        }
        let work = DispatchWorkItem { [weak app] in
            guard let app else { return }
            sync(app)
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// 走一遍：返回 `true` = 已达成（页面在位 / 已收起，或本来就不用动）；
    /// `false` = 宿主还没定下来（sheet 正在关、视图不在窗口上），值得过一会儿再试
    private static func apply(_ app: AppModel) -> Bool {
        guard let root = keyRoot() else {
            return false
        }
        let current = findSession(root)
        if app.showingSession, let s = app.session {
            if current?.session === s { return true }
            if let current {
                if current.isBeingDismissed {
                    return false
                }
                current.dismiss(animated: false)
            }
            // 会话页要盖上去：底下这一层必须真的在窗口上，不然 present 会因为「宿主不在窗口」被系统丢掉。
            // 注意这个判据只属于「盖上去」，不能提到函数入口：会话页盖着的时候底下这层恰好不在窗口上
            guard root.view.window != nil else {
                return false
            }
            // 宿主 = 最上层那个**稳定**的呈现者：正在消失 / 已经不在窗口上的那一层跳过不算
            var host = root
            while let p = host.presentedViewController, !(p is SessionController) {
                if p.isBeingDismissed || p.view.window == nil {
                    return false
                }
                host = p
            }
            // 宿主手上还挂着别的页面时先不抢（抢了会被系统丢掉，等于什么也没发生）
            guard host.presentedViewController == nil else {
                return false
            }
            let vc = SessionController(app: app, session: s)
            host.present(vc, animated: true)
            return true
        } else if let current, !current.isBeingDismissed {
            // 收回会话页。这条路上**不许**检查 root 在不在窗口上：
            // 会话页是 `.fullScreen` 盖上来的，它盖着的时候系统把底下这层 root 移出了窗口
            // （`root.view.window == nil`），以前那个判据写在入口，收回这条路就永远走不通 ——
            // 表现就是断开后停在「会话已结束」那一屏，点关闭没反应，只能划掉后台再进
            current.dismiss(animated: true) {
                // 退出远程画面（断开连接 / 最小化）直接回竖屏，别把横屏状态带进列表
                PortraitRestore.start()
            }
            // 会话页盖着的这一层先放开方向限制，dismiss 动画期间也能开始转
            PortraitRestore.start()
        }
        return true
    }

    /// 前台那个窗口的根控制器。会话页是全屏模态，盖着的时候它底下这一层的
    /// `view.window` 会被系统摘掉，所以这里只找「根」，不看根在不在窗口上
    private static func keyRoot() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let scene else { return nil }
        let window = scene.keyWindow ?? scene.windows.first { $0.isKeyWindow } ?? scene.windows.first
        return window?.rootViewController
    }

    private static func findSession(_ root: UIViewController) -> SessionController? {
        var v: UIViewController? = root
        while let c = v {
            if let s = c as? SessionController { return s }
            v = c.presentedViewController
        }
        return nil
    }
}

/// 回到会话列表时把界面掰回竖屏。
///
/// 做法是先把 `AppDelegate.orientationLock` 压成 `.portrait`：App 报告的受支持方向只剩竖屏，
/// 系统就必须把界面转过来。这条路不依赖用户的屏幕旋转锁定（锁只管没被限定方向时的自动旋转），
/// iPad 上同样有效（iPad 分屏这种系统不让转的情形请求会被拒，重试几次仍失败就只保留竖屏限制）。
///
/// 等界面转正、设备也不再横着拿之后，再把方向锁放回 `.all`——列表本来四个方向都支持，
/// 用户接着想横着用还能转；设备还横着拿的时候不放，否则系统会立刻又转回横屏。
final class PortraitRestore {
    private static var retry: DispatchWorkItem?
    private static var observer: NSObjectProtocol?
    private static var attempt = 0

    static func start() {
        retry?.cancel()
        retry = nil
        attempt = 0
        AppDelegate.orientationLock = .portrait
        refreshRoot()
        request()
        watchDevice()
    }

    private static func scene() -> UIWindowScene? {
        let all = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return all.first { $0.activationState == .foregroundActive } ?? all.first
    }

    /// 受支持方向变了要让系统重新问一遍，根控制器才会跟着转
    private static func refreshRoot() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    /// 主动请求一次转屏：外面还盖着弹窗、设备还横着之类的场合系统会拒绝，稍后重试几次
    private static func request() {
        guard let scene = scene() else { return }
        attempt += 1
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in
            DispatchQueue.main.async {
                guard attempt < 6 else { return }
                let work = DispatchWorkItem { request() }
                retry?.cancel()
                retry = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        }
    }

    /// 设备是不是横着拿的：只有真横着的时候才要继续压着方向锁，
    /// 否则一转正（或者本来就是竖着 / 平放着）就立刻放开，免得系统马上又转回横屏
    private static func heldSideways() -> Bool {
        let o = UIDevice.current.orientation
        return o == .landscapeLeft || o == .landscapeRight
    }

    /// 盯住设备物理方向：不横着拿了就放开方向锁
    private static func watchDevice() {
        if !heldSideways() {
            finish()
            return
        }
        guard observer == nil else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        observer = NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification,
                                                          object: nil, queue: .main) { _ in
            if !heldSideways() { finish() }
        }
    }

    /// 放开方向锁：界面已经竖着、设备也竖着了，之后再怎么转交给用户
    private static func finish() {
        retry?.cancel()
        retry = nil
        attempt = 0
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        AppDelegate.orientationLock = .all
        refreshRoot()
    }
}

/// 会话页里所有 SwiftUI 层的宿主控制器
///
/// 只在外层 `SessionController` 上写 `preferredScreenEdgesDeferringSystemGestures` 不够：
/// 这些宿主是全屏铺开的子控制器，UIKit 判断「屏幕边缘手势先归谁」时问的是**最上层那个**
/// 子控制器，而 `UIHostingController` 的默认值是 `.none` —— 外层那句 `.all` 就被盖掉了，
/// 结果手指在 Dock 上一滑，系统直接当成「上滑回桌面 / 切应用」。
///
/// 这里统一声明 `.all`：底部上滑这类系统手势第一次先交给 App，要连滑两次才生效。
/// 底部小白条也一并藏掉（原来只在外层藏，子控制器一盖照样露出来）
final class QhandHostingController<V: View>: UIHostingController<V> {
    // 与外层 `SessionController` 同一口径：小白条留着显示 + 只延迟底部边缘（见那边的注释）。
    // 子控制器必须再写一遍：UIKit 问的是最上层那个子控制器
    override var prefersHomeIndicatorAutoHidden: Bool { false }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }

    override init(rootView: V) {
        super.init(rootView: rootView)
    }

    required init?(coder: NSCoder) { fatalError("QhandHostingController 只从代码创建") }
}
