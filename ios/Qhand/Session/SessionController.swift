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

    /// 环境底色：画面周围那几块留白（状态栏那一条、Dock 背后、竖屏看横屏桌面时上下的黑边）
    /// 以前是画布的黑底，一眼全黑。现在取画面自己的平均色，压暗一点铺成上下渐变 ——
    /// 状态栏、Dock 玻璃背后就是它，玻璃自然就「取到画面的颜色」了
    private let ambientLayer = CAGradientLayer()
    private let cursorLayer = CALayer()
    private let gestures = Gestures(slop: 8)
    private let keyField = KeyField()
    private let keyboard = KeyboardState()
    private let game = GameLayerView()
    private let menuButton = FloatingMenuButton()
    /// 悬浮球的浮层（球旁边那一列按钮和二级面板），点球才加进来，收起就整个拿掉
    private let orbAnchor = OrbAnchor()
    /// 悬浮菜单浮层。**进会话就建好、一直活着**（关着时透明 + `isHidden`）：点球只是把它亮出来。
    /// 以前是点球时才 `UIHostingController(...)` 现建，SwiftUI 树 + 液态玻璃首帧渲染都要现做，
    /// 那一段就是「菜单弹出来要等一下、不跟手」的主要来源。
    private var orbHost: UIHostingController<OrbToolbar>?
    /// 浮层现在是不是开着：`orbHost` 常驻之后，开没开不能再拿它判断
    private var orbOpen = false
    /// 进菜单之前药丸是不是展开着：是的话菜单收起后还原（菜单面板和药丸同时出现会叠在一起）
    private var pillBeforeMenu = false
    private var overlayHost: UIHostingController<SessionOverlay>!
    /// 底部 Dock（快捷键 + 应用资源库）。**占着画面下方一条**，不是浮在上面的悬浮层：
    /// 它占掉的高度在 `availableRect()` 里从画面可用区扣掉，被控端那块屏按新比例走
    private var dockHost: UIHostingController<SessionDock>!
    /// Dock 那块的位置容器：`UIHostingController` 的根视图背景默认不透明、还会自己吃手势，
    /// 套一层透明的壳，只把 Dock 自己的范围交给它
    private let dockContainer = DockPassView()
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
    private var dockPanelOpen = false
    /// 提示条外壳：`SessionBanner` 还挂着 `.prompts(_:)` 修饰器，返回的是擦除后的视图，
    /// 所以类型定成 `AnyView`，不能再写死成 `UIHostingController<SessionBanner>`
    private var bannerHost: UIHostingController<AnyView>!
    /// 提示条内容真正占的高度，以及量出这个高度时的宽度（SessionBanner 报上来的，见 `bannerHeightChanged`）
    private var bannerContentHeight: CGFloat = 0
    private var bannerContentWidth: CGFloat = 0
    /// 转屏过场（见 `playTurn`）：盖在画面上的那颗轨道球，方向翻了才露出来
    private var turnHost: UIHostingController<TurnOverlay>!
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
    @ObservationIgnored private var turnLastFrames = 0
    @ObservationIgnored private var turnLastFrameAt: CFTimeInterval = 0
    /// 画面尺寸最后一次变动的时刻（被控端按新方向重建那块屏的时刻），以及上次看到的尺寸
    private var videoSizeChangedAt: CFTimeInterval = 0
    private var lastSeenVideoSize: CGSize?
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
        /// 太短会让过场在旧画面上散开（桌面端 session.ts 的 RESIZE_SETTLE_MS 同一口径）
        static let settle: TimeInterval = 0.5
        /// 出：模糊淡出。比进慢，收尾才「渐渐」变清楚
        static let outDuration: TimeInterval = 0.52
        /// 进出的曲线：进用 easeOutCubic，出用 easeOutQuint（尾巴更长、观感更贵）
        static let inCurve = (CGPoint(x: 0.22, y: 0.61), CGPoint(x: 0.36, y: 1))
        static let outCurve = (CGPoint(x: 0.16, y: 1), CGPoint(x: 0.30, y: 1))
        /// 画面在过场里缩这么一点：模糊 + 微缩，比单纯压暗高级
        static let scale: CGFloat = 0.988
        /// 兜底：对方一直不换（自适应分辨率关着、机器卡住）时也不能一直盖着
        static let giveUpAfter: TimeInterval = 8
    }
    /// 上一次布局时的方向（宽 > 高 即横屏）：真翻过来才播过场，键盘收起 / 弹出这种只改尺寸的不算
    private var lastLandscape: Bool?
    private var accessory: UIHostingController<KeyBar>!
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
    /// 最近一次手指落在画面上的点（view 坐标）：键盘弹起时按它判断输入框在哪
    private var lastTouchPoint: CGPoint?
    /// 上面那个点是什么时候记的 —— 太久以前的点击跟这次键盘没关系，不作数
    private var lastTouchAt: CFTimeInterval = 0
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
        // 上面 `prefersStatusBarHidden` / `preferredStatusBarStyle` 才会由本控制器说了算
        // （这个属性是可读写的，只能赋值，不能像上面那两条一样 override）
        modalPresentationCapturesStatusBarAppearance = true
        // 报给被控端的分辨率，取这界面里画面真正摆着的那块（见 `availableRect()`）
        session.viewportSource = { [weak self] in
            guard let self, self.view.bounds.width > 1, self.view.bounds.height > 1 else { return nil }
            let scale = self.view.window?.screen.scale ?? UIScreen.main.scale
            return (self.availableRect().size, scale)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 状态栏显示系统原生内容（时间、信号、电量）
    ///
    /// 以前会话页把状态栏整个藏掉，头顶就成了一条黑边 —— 用户看不见时间 / 电量，也不知道
    /// 现在有没有网。现在按系统原样显示：`false` + 深色内容（会话页背景是深的，白字才看得清）。
    /// 状态栏占的那块由 `availableRect()` 让开（顶部安全区里已经有它的高度），画面不会被它压住。
    override var prefersStatusBarHidden: Bool { false }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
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
        accessory = UIHostingController(rootView: KeyBar(state: keyboard, os: session.os, hide: { [weak self] in self?.setKeyboard(false) }))
        accessory.view.backgroundColor = .clear
        accessory.sizingOptions = [.intrinsicContentSize]
        accessory.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 54)
        accessory.view.autoresizingMask = [.flexibleWidth]
        keyField.inputAccessoryView = accessory.view
        view.addSubview(keyField)

        menuButton.onTap = { [weak self] in self?.toggleOrb() }
        menuButton.onDragEnd = { [weak self] in self?.closeOrb() }
        // 双击浮标开键盘（设置里那一项，和 Android `Settings.doubleTapKeyboard` 同一项）：
        // 这一项关着 → 单击**立刻**开菜单（零等待）；开着 → 单击挂起一个很短的判定窗口，窗口内再点一下算双击开 / 收键盘
        menuButton.doubleTapKeyboard = { [weak self] in self?.app.settings.doubleTapKeyboard ?? false }
        menuButton.onDoubleTap = { [weak self] in
            guard let self else { return }
            if self.orbOpen { self.closeOrb() }
            self.toggleKeyboard()
        }
        // 球上的实时数字：帧率 / 延时直接取会话里现成的统计（被控端每秒推的 stats），不另算一套；
        // 没连上或还没有统计就回 nil，球保持圆形不展开
        menuButton.metrics = { [weak self] in
            guard let s = self?.session, s.phase == .live, let st = s.stats else { return nil }
            return OrbMetrics(fps: st.fps, rttMs: st.rttMs)
        }
        view.addSubview(menuButton)
        // 球的玻璃底（和悬浮菜单卡片同一套）：需要父控制器接管 UIHostingController
        menuButton.installGlass(in: self)
        // 浮层现在就建好（透明、隐藏）：点球那一下不用再等 SwiftUI 建树和玻璃首帧
        installOrb()

        // 会话里需要人点一下的提示（例如对方发来文件、点「保存到文件」）用系统 `.alert`：
        // 会话界面是 UIKit 推出来的一屏，挂在首页那次 `.prompts` 上弹不出来，所以在这一屏自己挂一份
        bannerHost = UIHostingController(rootView: AnyView(SessionBanner(session: session, app: app, onHeight: { [weak self] h in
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

        overlayHost = UIHostingController(rootView: SessionOverlay(session: session, close: { [weak self] in self?.disconnect(confirm: false) }))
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
        dockHost = UIHostingController(rootView: SessionDock(
            session: session,
            actions: DockActions(
                keyboard: { [weak self] in self?.setKeyboard(true) },
                fit: { [weak self] in self?.fitScreen() },
                // 旋转是 iPhone 专有动作（iPad 跟随系统横竖屏），拿不到就传 nil，Dock 自己去灰
                rotate: UIDevice.current.userInterfaceIdiom == .phone ? { [weak self] in self?.rotate() } : nil,
                files: { [weak self] in self?.pickFiles() },
                rebuild: { [weak self] in self?.rebuildCapture() },
                minimize: { [weak self] in self?.app.showingSession = false },
                nextDisplay: { [weak self] in self?.cycleDisplay() }
            ),
            onPanel: { [weak self] open in self?.dockPanelChanged(open) },
            host: dockState
        ))
        dockHost.view.backgroundColor = .clear
        dockHost.safeAreaRegions = []
        // 容器规范：先 addChild，再把 view 挂进去，最后 didMove
        addChild(dockHost)
        dockContainer.addSubview(dockHost.view)
        dockHost.didMove(toParent: self)

        turnHost = UIHostingController(rootView: TurnOverlay(state: turnUI))
        turnHost.view.backgroundColor = .clear
        turnHost.view.isUserInteractionEnabled = false
        addChild(turnHost)
        view.addSubview(turnHost.view)
        turnHost.didMove(toParent: self)

        gestures.out = self
        session.decoder.onFirstFrame = { [weak self] in DispatchQueue.main.async { self?.ui.hasVideo = true; self?.updateOverlay() } }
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
        view.addInteraction(UIPointerInteraction(delegate: self))

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardFrame(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardFrame(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mouseConnected(_:)), name: .GCMouseDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mouseDisconnected(_:)), name: .GCMouseDidDisconnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resignActive), name: UIApplication.willResignActiveNotification, object: nil)
        GCMouse.mice().forEach(setupMouse)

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
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "QhandNoTips") { app.settings.tipsShown = true }
        if UserDefaults.standard.bool(forKey: "QhandSelfTest") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.selfTest() } }
        if UserDefaults.standard.bool(forKey: "QhandOpenMenu") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.openOrb() } }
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
        menuButton.isHidden = !live
        if !live {
            closeOrb()
            // 掉线了数据就没了：别留一个空药丸
            pillBeforeMenu = false
            menuButton.setExpanded(false, animated: false)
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
        CATransaction.commit()
        // 过场那层玻璃永远铺满：转屏过程中它自己跟着 frame 走，转完还是糊的
        turnVeil.frame = b
        game.frame = availableRect()
        game.setNeedsLayout()
        // 球的可用区：左右按手机物理屏幕边缘算（只留 3pt），上下仍避开状态栏与底部手势条。
        // Dock 在哪一侧就从哪一侧让开 —— 竖屏让底部高度，横屏让右侧宽度，球不会停在 Dock 上
        var ballArea = b
        ballArea.origin.y = view.safeAreaInsets.top
        // Dock 在哪一侧就从哪一侧让开：竖屏让底部那一条，横屏让右侧那一条，球不会停在 Dock 上
        ballArea.size.height = max(b.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
                                   - (landscape ? 0 : dockReserve), 1)
        if landscape {
            ballArea.size.width = max(ballArea.width - dockReserve, 1)
        }
        menuButton.layoutIn(ballArea)
        if let orb = orbHost {
            orb.view.frame = b
            syncOrbAnchor()
        }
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
        bannerHost.view.frame = CGRect(x: (b.width - w) / 2, y: insets.top + 8, width: w, height: h)
        layoutDock(b)
        layoutVideo()
        dumpLayout(b)
        // 方向真的翻过来了（不是键盘、不只是尺寸变了）才播一遍过场
        turnIfNeeded(b.width > b.height)
    }

    private func dumpLayout(_ b: CGRect) {
        let insets = view.safeAreaInsets
        let line = String(format: "land=%d insets=(%.1f,%.1f,%.1f,%.1f) bounds=(%.1f,%.1f,%.1f,%.1f) dock=(%.1f,%.1f,%.1f,%.1f) avail=(%.1f,%.1f,%.1f,%.1f) game=(%.1f,%.1f,%.1f,%.1f) video=(%.1f,%.1f,%.1f,%.1f) vidsz=%@\n",
            landscape ? 1 : 0, insets.top, insets.left, insets.bottom, insets.right,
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
        // Dock 的「位置」是相对用户视角定的：竖屏在画面下方，横过来之后就在画面右侧。
        // 转屏只是把整块屏幕连同 Dock 一起转 90°，绝不把横屏的 Dock 挪到底部去
        if dockState.vertical != landscape { dockState.vertical = landscape }
        let insets = view.safeAreaInsets
        // 玻璃自己那一条（Dock 收起时就是 Dock 条 + 边上那点缝）。
        // 面板展开时容器朝画面里长一块，玻璃也跟着长 —— 但**画面不参与**：
        // 多出来的这块是浮在画面上的（`dockReserve` 不随面板变，`availableRect()` 也就不变）
        let panelBlock = landscape ? SessionDock.panelBlockWidth : SessionDock.panelBlockHeight
        let glass = dockReserve + (dockPanelOpen ? panelBlock : 0)
        dockHeight = glass
        if landscape {
            // 横屏：竖排条贴着**右侧**。这里的「距右」用的就是竖屏那个「距底」——
            // 竖屏 Dock 让开的是 Home 条本身，横过来之后 Home 条跑到侧边、系统不再报这个值，
            // 所以直接拿同一个 `homeBarFallback` 顶上，横竖屏到边缘的距离才是同一个数
            let right = b.maxX - max(insets.bottom, homeBarFallback)
            dockContainer.frame = CGRect(x: max(right - glass, b.minX), y: b.minY, width: glass, height: b.height)
        } else {
            // 竖屏：贴底，只让开 Home 指示条本身（`insets.bottom`），不加呼吸位 ——
            // 小白条位置保住了，Dock 又尽量靠边，画面还能多让出 8pt
            let bottom = b.maxY - max(insets.bottom, homeBarFallback)
            dockContainer.frame = CGRect(x: b.minX, y: max(bottom - glass, b.minY), width: b.width, height: glass)
        }
        dockHost.view.frame = dockContainer.bounds
    }

    /// Dock 里的面板开合了：面板**浮在画面上**，画面尺寸、比例一律不动
    ///
    /// 以前这里会按新高度重报一次分辨率，自适应分辨率开着时被控端那块屏跟着换宽高比、
    /// 整个桌面重排一遍 —— 开一下快捷键面板，画面「被推开」并抖一下，就是这条引起的。
    /// 现在只重摆 Dock 容器（玻璃向上长高覆盖画面），`availableRect()` 一点没变。
    private func dockPanelChanged(_ open: Bool) {
        guard dockPanelOpen != open else { return }
        dockPanelOpen = open
        view.setNeedsLayout()
    }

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
        let bottom = max(insets.bottom, homeBarFallback)
        if landscape {
            // 横屏 = 竖屏整块转 90°，四条边的让位一一对应，横竖屏的「位置」才是同一个位置：
            //   竖屏顶（状态栏/灵动岛）→ 横屏左：`max(insets.left, dockEdge) + systemGap`
            //   竖屏底（Home 条 + Dock）→ 横屏右：`homeBarFallback` + Dock + 一道缝
            //   竖屏左右（0）→ 横屏上下（0）
            // 以前这里按横屏自己的 insets 各让各的，横屏 68/20、竖屏 68/34 混着用，
            // 算出来的画面和竖屏差一截 —— 看着就是「位置不一样」
            let lead = max(insets.left, dockEdge) + systemGap
            let trail = max(insets.bottom, homeBarFallback)
            return CGRect(x: r.minX + lead,
                          y: r.minY,
                          width: max(r.width - lead - trail - dockReserve - edge, 1),
                          height: max(r.height, 1))
        }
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
    private func fillRect() -> CGRect {
        let win = windowRect()
        guard let vs = session.videoSize, vs.width > 0, vs.height > 0 else { return win }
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

    /// 键盘弹起后画面要上移多少 —— 按「正在输入的那一行」定，不是按画面底边定
    ///
    /// 三条规矩：
    /// 1. **优先看手指**：用户点哪儿弹出键盘，那儿就是输入框（远端窗口里那一格），
    ///    只要那一点会被键盘压住，就把画面往上让到它露出来为止；
    /// 2. **没手指记录时看画面下沿**：从菜单 / 药丸开键盘时没有点击点，
    ///    就按「画面下沿也要露在键盘上方」推，这样底部那排内容（输入框常在的位置）一定看得见；
    /// 3. **只挪不改尺寸**：上移量不参与分辨率上报，被控端那块屏不会被缩、字不会变小。
    private func computeKeyboardShift() {
        guard keyboardHeight > 0 else {
            keyboardShift = 0
            return
        }
        // 关注点按**看得到的那一块**算：铺满之后画面可能比窗口大，超出屏幕的部分不算数
        let base = windowRect()
        // 键盘上沿再往上留一点：键盘上方还有那条快捷键条（KeyBar），输入框别贴着它
        let margin: CGFloat = 52
        let limit = view.bounds.height - keyboardHeight - margin
        // 关注点：手指点过的位置（且确实落在画面上、还是刚刚点的），没有就按画面下沿
        var focus = base.maxY
        if let p = lastTouchPoint, CACurrentMediaTime() - lastTouchAt < 20, base.insetBy(dx: -1, dy: -1).contains(p) {
            focus = p.y
        }
        var shift = max(0, focus - limit)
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
        turnStartSize = session.videoSize
        turnFramesAtSize = session.decoder.framesShown
        turnLastFrames = turnFramesAtSize
        turnLastFrameAt = turnStartedAt
        if videoSizeChangedAt < turnStartedAt { videoSizeChangedAt = turnStartedAt }
        // 0.12 秒一探：尺寸变了没有、新尺寸下的帧来了没有。用 Timer 而不是等系统回调，
        // 因为「帧数涨了」这种事不发通知，等不到。收场就把这个 Timer 掐掉，不留悬挂计时器
        let ticker = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.turnTick() }
        RunLoop.main.add(ticker, forMode: .common)
        turnTicker = ticker
        // 兜底：对方一直不重建（自适应分辨率关着、机器卡住、或者本来就不换方向）时不能一直盖着
        let work = DispatchWorkItem { [weak self] in self?.finishTurn() }
        turnWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + TurnMotion.giveUpAfter, execute: work)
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
            if shown != turnLastFrames {
                turnLastFrames = shown
                turnLastFrameAt = now
            }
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
        if shown != turnLastFrames {
            turnLastFrames = shown
            turnLastFrameAt = now
        }
        let frames = shown > turnFramesAtSize
        // 画面「静下来」了：尺寸不再变（连续改尺寸时继续等），并且最近 settle 这么久也没有新帧上来。
        // 原来是只看尺寸变动后 0.25 秒：过场散开时屏幕上常常还是调整前那张旧画面，要再等一会儿才顶上来。
        // 用「没有新帧」而不是「一直在来新帧」判断：画面完全静止时编码器本来就不发帧，
        // 那时候屏幕上那幅画就是稳的
        let settled = now - max(videoSizeChangedAt, turnLastFrameAt) >= TurnMotion.settle
        // 唯一的门槛是进动画走完（模糊还没铺满时不许开始清晰化，否则会"糊一下又清楚"）。
        // 除此之外不看时长：新尺寸的画面真的上屏且静下来才散 —— 快就快散，慢就一直等到画面稳
        if elapsed >= TurnMotion.inDuration, sizeMoved, frames, settled { finishTurn() }
    }

    private func finishTurn() {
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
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
                    // 记下手指落点：键盘弹起时按它判断「正在输入的框在哪」，只对上屏位置负责，
                    // 不改发出去的坐标（见 computeKeyboardShift）
                    lastTouchPoint = t.location(in: view)
                    lastTouchAt = CACurrentMediaTime()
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
        // 键盘收起时把这条记录清掉：下次弹键盘如果没点画面（从菜单开），按画面下沿算
        if h == 0 { lastTouchPoint = nil }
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

    /// 外接键盘：按物理键发（游戏要按下 / 松开）；长按 Esc 放开锁定的鼠标
    private func hardwareKeys(_ presses: Set<UIPress>, _ down: Bool) -> Bool {
        guard session.phase == .live, !session.viewOnly else { return false }
        var handled = false
        for p in presses {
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

    // ───────────────────────────── 悬浮球 ─────────────────────────────

    /// 点球：开着就收起，没开就展开到球旁边（球一直贴在画面边上的原位置）
    private func toggleOrb() {
        if orbOpen {
            // 点球收起：面板 / 下拉开着时先关它，和点空白、桌面端 Esc、Android 返回键同一顺序
            if DismissStack.shared.dismissTop() { return }
            closeOrb()
        } else { openOrb() }
    }

    /// 菜单里那些动作：浮层常驻，所以 actions 只在进会话时取一次，里面引用 self 全走 weak
    private var orbActions: SessionMenuActions {
        SessionMenuActions(
            keyboard: { [weak self] in self?.orbThen { self?.setKeyboard(true) } },
            fit: { [weak self] in self?.orbThen { self?.fitScreen() } },
            rotate: UIDevice.current.userInterfaceIdiom == .phone ? { [weak self] in self?.orbThen { self?.rotate() } } : nil,
            files: { [weak self] in self?.orbThen { self?.pickFiles() } },
            tips: { [weak self] in self?.orbThen { self?.showTips() } },
            disconnect: { [weak self] in self?.orbThen { self?.disconnect(confirm: true) } },
            minimize: { [weak self] in self?.orbThen { self?.app.showingSession = false } },
            rebuildCapture: { [weak self] in self?.orbThen { self?.rebuildCapture() } },
            close: { [weak self] in self?.closeOrb() }
        )
    }

    /// 建浮层（进会话就调一次，之后一直用这一个）：建好先藏起来，点球才亮出来。
    /// 这样点球那一下不再现建 SwiftUI 树、不再等液态玻璃首帧渲染
    private func installOrb() {
        guard orbHost == nil else { return }
        let host = UIHostingController(rootView: OrbToolbar(app: app, session: session,
                                                           anchor: orbAnchor, actions: orbActions))
        host.view.backgroundColor = .clear
        host.overrideUserInterfaceStyle = .dark
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // 只做透明、不做 `isHidden`：隐藏的 host 不会排版渲染，等点球时还是要现算一遍首帧。
        // 透明视图不接收触摸（UIKit 命中测试跳过 alpha≈0 的视图），也不会挡住下面的画面
        host.view.alpha = 0
        host.view.isUserInteractionEnabled = false
        // 垫在球下面：球永远在最上层，开着菜单也点得到
        view.insertSubview(host.view, belowSubview: menuButton)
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
        menuButton.open = true
        // 菜单面板要占球内侧那一块地方，药丸先收回圆球（不收动画，免得球在动画里挪位置、卡片跟着飘）；
        // 记一下，菜单收起后还回去
        pillBeforeMenu = menuButton.expanded
        menuButton.setExpanded(false, animated: false)
        // 每次打开都回主菜单第一页，并按球现在的位置重排（拖过球、转过屏都跟得上）
        orbAnchor.opens &+= 1
        host.view.frame = view.bounds
        syncOrbAnchor()
        view.bringSubviewToFront(menuButton)
        host.view.isUserInteractionEnabled = true
        if host.view.alpha < 1 {
            host.view.alpha = 0
            // 只留一点点淡入：玻璃自己的 morph 已经给了「从球里长出来」的观感，
            // 再叠一段长动画就是用户说的「菜单要等一下才出来、不跟手」
            UIView.animate(withDuration: 0.09) { host.view.alpha = 1 }
        }
    }

    private func closeOrb() {
        guard let host = orbHost, orbOpen else { return }
        orbOpen = false
        menuButton.open = false
        host.view.isUserInteractionEnabled = false
        // 浮层不销毁，只隐身：下次点球直接亮出来
        UIView.animate(withDuration: 0.1, animations: { host.view.alpha = 0 })
        // 收起后键盘焦点回到画面（外接键盘接着能用）
        if !keyField.isFirstResponder { becomeFirstResponder() }
        // 菜单收起，药丸还原（进菜单前本来就是药丸的话）
        if pillBeforeMenu, session.phase == .live {
            pillBeforeMenu = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.menuButton.setExpanded(true)
            }
        } else {
            pillBeforeMenu = false
        }
    }

    /// 把球现在的落点告诉浮层：浮层贴着球（同一侧、隔开一点点）展开。
    /// 位置取圆球本身的坐标 —— 药丸展开着、收缩动画进行中，`frame` 都不是圆球的位置
    private func syncOrbAnchor() {
        let c = menuButton.ballCenter
        let insets = view.safeAreaInsets
        func put(_ kp: ReferenceWritableKeyPath<OrbAnchor, CGFloat>, _ v: CGFloat) {
            if abs(orbAnchor[keyPath: kp] - v) > 0.5 { orbAnchor[keyPath: kp] = v }
        }
        put(\.x, c.x)
        put(\.y, c.y)
        put(\.radius, FloatingMenuButton.size / 2)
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
        let host = UIHostingController(rootView: page)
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
        let host = UIHostingController(rootView: UnlockDialog(session: session, reason: reason, done: { [weak self] in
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
        let host = UIHostingController(rootView: editor)
        host.modalPresentationStyle = .overFullScreen
        host.view.backgroundColor = .clear
        host.overrideUserInterfaceStyle = .dark
        present(host, animated: true)
    }

    private func showTips() {
        let mode: Gestures.Mode = gestures.mode
        let host = UIHostingController(rootView: GestureTips(mode: mode, os: session.os))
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

/// 悬浮球上要显示的实时数字：帧率 / 延时。
/// 数据直接取会话里现成的 `RemoteSession.stats`（被控端每秒推一次的那条 `stats`），不另算一套统计。
struct OrbMetrics {
    var fps: Double
    /// 延时的口径就是会话统计里的 rttMs（直连 UDP 时可能没有）
    var rttMs: Double?
    /// 帧率掉到这以下、延时超过这个值，数字转 warn 色：
    /// 60 帧的串流跌到 24 帧以下肉眼已经能看出卡，延时过了 150ms 拖窗口会明显发飘
    static let lowFps: Double = 24
    static let highRtt: Double = 150
}

/// 可以随意拖动的小圆钮：拖到哪停在哪（不再被吸到左右边），点开是菜单。
///
/// 两种形态，共用同一块玻璃（`OrbBallSurface` 是 Capsule，宽 = 高时画出来就是一个圆）：
/// * **圆态**（默认）：只有一个图标，点击开菜单、拖动换位置——和以前一模一样；
/// * **药丸态**：长按球展开，球朝屏幕内侧水平延展，露出「分隔 + 帧率 · 延时」（如 `60 fps · 18 ms`），
///   数字 0.5s 刷一次。药丸上点图标那一端仍然是开菜单，点数字那一端收回圆球；照样能拖，拖动就是同一套逻辑。
///   没连上 / 还没有统计（`metrics` 回 nil）时长按不展开，展开过程中掉数据也会自己缩回圆球。
final class FloatingMenuButton: UIView {
    var onTap: () -> Void = {}
    /// 拖完松手：浮层跟着收起（球换了位置，浮层还留在原处看着乱）
    var onDragEnd: (() -> Void)?
    /// 双击浮标开键盘这项是否开着（设置里那一项，和 Android `Settings.doubleTapKeyboard` 同一项）
    var doubleTapKeyboard: () -> Bool = { false }
    /// 双击：直接开 / 收键盘
    var onDoubleTap: (() -> Void)?
    /// 双击窗口：从 0.3s 收到 0.24s —— 开着这一项时单击要等这么一小会儿才开菜单（给双击留判定时间），
    /// 窗口再短就分不清「双击」和「连点两下」，再长就是之前那个「按了没反应」的手感
    private static let doubleTapWindow: TimeInterval = 0.24
    /// 上一拍按下的时间（窗口内再点一下才算双击）
    private var lastTapAt: CFTimeInterval = 0
    /// 挂起中的单击：双击成立就取消它（这就是「开着设置时单击稍等」的那一拍）
    private var pendingTap: DispatchWorkItem?
    /// 药丸态要显示的数字：nil = 没连上 / 还没有统计（此时不长成药丸）
    var metrics: (() -> OrbMetrics?)? {
        didSet { refreshValues() }
    }
    /// 浮层正开着：图标换成叉，再点一下收起
    var open = false {
        didSet {
            guard open != oldValue else { return }
            updateIcon()
        }
    }
    private let icon = UIImageView(image: UIImage(systemName: "circle.grid.2x2.fill"))
    /// 图标 / 分隔 / 数字都装在里面：药丸展开、收缩时靠这层裁掉还在球外的半截，
    /// 球本身的阴影在 layer 上，不受这层 clipsToBounds 影响
    private let content = UIView()
    /// 药丸上的数值（数字等宽：跳数时宽度不抖）
    private let valueLabel = UILabel()
    /// 图标与数值之间那条分隔线（和菜单卡片里的一样细）
    private let divider = UIView()
    /// 球的玻璃底：SwiftUI 那块 `OrbBallSurface`（和悬浮菜单卡片同一套玻璃），塞进球里当背景
    private var glassHost: UIHostingController<OrbBallSurface>?
    /// 横向比例：老版本只记了「在左还是在右」，第一次跑到新版本时按那个换算出位置
    private var xFraction: CGFloat = {
        if let x = UserDefaults.standard.object(forKey: "menu.x") as? CGFloat { return x }
        let right = UserDefaults.standard.object(forKey: "menu.right") as? Bool ?? true
        return right ? 0.97 : 0.03
    }()
    private var yFraction = UserDefaults.standard.object(forKey: "menu.y") as? CGFloat ?? 0.42
    private var area: CGRect = .zero
    private var dragging = false
    private var grab = CGPoint.zero
    /// 药丸态：true = 已经往内侧延展（frame 比圆球宽）
    private(set) var expanded = false
    /// 延展方向：球在右半屏就朝左长，在左半屏就朝右长（都朝屏幕内侧）
    private var anchorRight = false
    /// 药丸总宽：图标 46 那一截 + 分隔 + 数字
    private var pillWidth: CGFloat = 0
    /// 数值刷新定时器：只在药丸展开时跑
    private var ticker: Timer?
    static let size: CGFloat = 46
    /// 左右两侧留出的最小空隙：贴住物理屏幕边缘，只留 3pt，手指够得到的位置球都能去
    static let edgeInset: CGFloat = 3
    /// 药丸内部尺寸：图标外侧留白（和圆态一样 13）、图标 20×20、间距 8、分隔线 1、数字右侧留白 12
    private static let sideInset: CGFloat = 13
    private static let iconBox: CGFloat = 20
    private static let gap: CGFloat = 8
    private static let textTrailing: CGFloat = 12
    private static let textFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)

    /// 球心横向可移动的行程（已扣掉球直径与两侧空隙）
    private func xSpan(in a: CGRect) -> CGFloat {
        max(a.width - Self.size - Self.edgeInset * 2, 1)
    }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.size, height: Self.size))
        // 底色不再自己画：深色实底 + 白描边 + 0.9 半透明那套在明亮画面上比菜单卡片闷，
        // 现在交给玻璃层 OrbBallSurface（跟主栏 / 二级面板同一块玻璃、同一档染色、同一套系统透明度）
        backgroundColor = .clear
        // 不给玻璃加外投影：Liquid Glass 的层级感由系统渲染（玻璃会自己从下方内容取光），
        // 手写一层黑板阴影既违反「不手绘玻璃光影」，也会在明亮画面上糊出一圈脏边
        content.clipsToBounds = true
        content.isUserInteractionEnabled = false
        addSubview(content)
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        // 玻璃底变透之后，白色图标压在明亮画面上会糊：跟菜单行图标同款那一层很淡的投影，把图标托出来
        icon.layer.shadowColor = UIColor.black.cgColor
        icon.layer.shadowOpacity = 0.38
        icon.layer.shadowRadius = 1.2
        icon.layer.shadowOffset = CGSize(width: 0, height: 0.5)
        content.addSubview(icon)
        divider.isHidden = true
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        divider.layer.cornerRadius = 0.5
        content.addSubview(divider)
        valueLabel.isHidden = true
        valueLabel.font = Self.textFont
        valueLabel.textColor = .white
        valueLabel.numberOfLines = 1
        valueLabel.lineBreakMode = .byClipping
        // 数字也压在画面上，同样给一层很淡的投影保证可读
        valueLabel.layer.shadowColor = UIColor.black.cgColor
        valueLabel.layer.shadowOpacity = 0.45
        valueLabel.layer.shadowRadius = 1.2
        valueLabel.layer.shadowOffset = CGSize(width: 0, height: 0.5)
        content.addSubview(valueLabel)
        accessibilityLabel = L.t("menu_more")
        isAccessibilityElement = true
        accessibilityTraits = .button
        // 长按球：圆态延展成药丸看数字，药丸上再长按收回。
        // 手势一旦识别，UIKit 会取消这次触摸（cancelsTouchesInView），所以不会顺带开菜单；
        // 想在球上拖动就照旧拖（拖过 10pt 长按即失效），点击路径完全没动
        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        press.minimumPressDuration = 0.4
        addGestureRecognizer(press)
    }

    // ── 无障碍：手势的等价动作（HIG — Accessibility：自定义手势必须提供可访问的替代操作） ──
    //
    // 这颗球原本只能靠手势用：拖拽换位、0.4s 长按展开药丸、双击开收键盘。
    // VoiceOver 用户拖不动也长按不了，所以这里把三件事各补一个自定义动作，
    // 从转子的「动作」里就能全部完成，功能不再依赖手势。

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            var actions: [UIAccessibilityCustomAction] = [
                UIAccessibilityCustomAction(name: L.t(expanded ? "a11y_orb_collapse" : "a11y_orb_expand")) { [weak self] _ in
                    guard let self else { return false }
                    self.setExpanded(!self.expanded)
                    return true
                },
            ]
            // 换位：贴到左上 / 右上（横向拉满到两侧、纵向回到上沿），读屏用户也能挪开挡住的画面
            actions.append(UIAccessibilityCustomAction(name: L.t("a11y_orb_move_top_left")) { [weak self] _ in
                self?.move(toX: 0, y: 0)
                return true
            })
            actions.append(UIAccessibilityCustomAction(name: L.t("a11y_orb_move_top_right")) { [weak self] _ in
                self?.move(toX: 1, y: 0)
                return true
            })
            // 双击开收键盘这一项只有开了设置才有，动作也跟着出现
            if let onDoubleTap, doubleTapKeyboard() {
                actions.append(UIAccessibilityCustomAction(name: L.t("a11y_orb_keyboard")) { _ in
                    onDoubleTap()
                    return true
                })
            }
            return actions
        }
        set { super.accessibilityCustomActions = newValue }
    }

    /// 用比例把球挪到指定位置：和手指拖出来的结果写同一份记录，重启后位置一样
    private func move(toX x: CGFloat, y: CGFloat) {
        xFraction = min(max(x, 0), 1)
        yFraction = min(max(y, 0), 1)
        UserDefaults.standard.set(xFraction, forKey: "menu.x")
        UserDefaults.standard.set(yFraction, forKey: "menu.y")
        applyFrame(animated: true)
        onDragEnd?()
        UIAccessibility.post(notification: .layoutChanged, argument: self)
    }

    /// 挂上玻璃底。UIHostingController 需要父控制器才能正确接管生命周期，
    /// 球是被 `view.addSubview` 直接放上去的，拿不到 next responder 链，所以由外面显式传进来
    func installGlass(in parent: UIViewController) {
        guard glassHost == nil else { return }
        let host = UIHostingController(rootView: OrbBallSurface())
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.safeAreaRegions = []
        parent.addChild(host)
        insertSubview(host.view, at: 0)
        host.didMove(toParent: parent)
        host.view.frame = bounds
        glassHost = host
    }

    required init?(coder: NSCoder) { fatalError() }

    // ───────────────────────────── 两种形态 ─────────────────────────────

    /// 外部（会话页）切换形态：菜单展开时收回、收起后恢复
    func setExpanded(_ on: Bool, animated: Bool = true) {
        if on { expand() } else { collapse(animated: animated) }
    }

    /// 圆态 → 药丸：先按当前数字量出宽度，再把 frame 朝屏幕内侧长出去
    func expand() {
        guard !expanded, let m = metrics?() else { return }
        expanded = true
        updateText(m)
        pillWidth = Self.textWidth(valueLabel.attributedText) + Self.pillChrome
        valueLabel.isHidden = false
        divider.isHidden = false
        applyFrame(animated: true)
        startTicker()
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    /// 药丸 → 圆态
    private func collapse(animated: Bool = true) {
        guard expanded else { return }
        expanded = false
        stopTicker()
        // 文字立刻撤掉：不然收缩过程中数字会被挤在半截球里
        valueLabel.isHidden = true
        divider.isHidden = true
        applyFrame(animated: animated)
    }

    /// 图标的宽度 + 两侧留白 + 间距 + 分隔线 + 数字右侧留白：药丸比圆球多出来的那一截
    private static var pillChrome: CGFloat {
        sideInset + iconBox + gap * 2 + 1 + textTrailing
    }

    private static func textWidth(_ s: NSAttributedString?) -> CGFloat {
        guard let s, s.length > 0 else { return 0 }
        return ceil(s.size().width)
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        setExpanded(!expanded)
    }

    /// 取一次数字刷到药丸上；没有数据（未连接 / 还没有统计）就缩回圆球
    private func refreshValues() {
        guard expanded else { return }
        guard let m = metrics?() else {
            collapse()
            return
        }
        if updateText(m) { applyFrame(animated: true) }
    }

    /// 把数字写上去；位数变了（99 → 100 fps 之类）返回 true，让药丸宽度跟着补一下
    @discardableResult
    private func updateText(_ m: OrbMetrics) -> Bool {
        let fps = max(m.fps, 0)
        let low = fps < OrbMetrics.lowFps
        let rtt = m.rttMs.map { max($0, 0) }
        let high = (rtt ?? 0) > OrbMetrics.highRtt
        let normal = UIColor.white.withAlphaComponent(0.95)
        let warn = UIColor(Theme.warn)
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: "\(Int(fps.rounded())) fps", attributes: [.foregroundColor: low ? warn : normal]))
        // 没有 rtt（直连 UDP 之类）就只显示帧率，不编一个假的延时出来
        if let rtt {
            s.append(NSAttributedString(string: " · ", attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.45)]))
            s.append(NSAttributedString(string: "\(Int(rtt.rounded())) ms", attributes: [.foregroundColor: high ? warn : normal]))
        }
        // 字体写进富文本里：量宽度和画出来的必须同一套字体，否则药丸会宽窄对不上
        s.addAttribute(.font, value: Self.textFont, range: NSRange(location: 0, length: s.length))
        if let old = valueLabel.attributedText, s.isEqual(to: old) { return false }
        valueLabel.attributedText = s
        let w = Self.textWidth(s) + Self.pillChrome
        guard expanded, abs(w - pillWidth) > 0.5 else { return false }
        pillWidth = w
        return true
    }

    private func startTicker() {
        stopTicker()
        // 约 0.5s 一下：被控端的统计本来就是每秒一条，再快也只是把同一条刷两遍
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshValues() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 会话页关掉（摘出窗口）就别留着定时器，也别留一个药丸在内存里
        if window == nil { collapse(animated: false) }
    }

    private func updateIcon() {
        let conf = UIImage.SymbolConfiguration(pointSize: open ? 15 : 17, weight: open ? .bold : .regular)
        icon.image = UIImage(systemName: open ? "xmark" : "circle.grid.2x2.fill", withConfiguration: conf)
    }

    // ───────────────────────────── 布局 ─────────────────────────────

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        content.frame = bounds
        glassHost?.view.frame = bounds
        if expanded {
            // 图标留在球原来那一端（朝屏幕外），数字占新增出来的那一截（朝屏幕内）
            let x = anchorRight ? bounds.width - Self.sideInset - Self.iconBox : Self.sideInset
            icon.frame = CGRect(x: x, y: (h - Self.iconBox) / 2, width: Self.iconBox, height: Self.iconBox)
            let divX = anchorRight ? x - Self.gap - 1 : x + Self.iconBox + Self.gap
            divider.frame = CGRect(x: divX, y: (h - 14) / 2, width: 1, height: 14)
            let textW = max(bounds.width - (Self.pillChrome), 0)
            let textX = anchorRight ? divX - Self.gap - textW : divX + 1 + Self.gap
            valueLabel.textAlignment = anchorRight ? .right : .left
            valueLabel.frame = CGRect(x: textX, y: 0, width: textW, height: h)
        } else {
            icon.frame = bounds.insetBy(dx: 13, dy: 13)
        }
        // 玻璃层跟着球一起变形：圆态是正圆，延展成药丸时同一块玻璃跟着拉长，不再有第二种渲染
    }

    /// 圆球（不含延展部分）的左上角：位置比例记的始终是圆球本身，药丸怎么长都不影响还原
    private var ballOrigin: CGPoint {
        let spanY = max(area.height - Self.size, 1)
        return CGPoint(x: area.minX + Self.edgeInset + xSpan(in: area) * min(max(xFraction, 0), 1),
                       y: area.minY + spanY * min(max(yFraction, 0), 1))
    }

    /// 圆球本身的位置（药丸态、药丸收缩动画进行中都一样准）：浮层按这个点贴着球展开。
    /// 不能拿 `frame` 算 —— 药丸态下 `frame` 是整条药丸的框，球贴在它的一端
    var ballCenter: CGPoint {
        let o = ballOrigin
        return CGPoint(x: o.x + Self.size / 2, y: o.y + Self.size / 2)
    }

    /// 真正摆 frame 的地方：按记录的比例定住圆球，药丸再从圆球朝屏幕内侧长出去
    private func applyFrame(animated: Bool) {
        // 还没量到可用区（view 刚建、第一次 layout 之前）：等 viewDidLayoutSubviews 再来摆
        guard area.width > 0 else { return }
        let origin = ballOrigin
        anchorRight = origin.x + Self.size / 2 > area.midX
        let w = expanded ? max(pillWidth, Self.size) : Self.size
        let x = expanded && anchorRight ? origin.x + Self.size - w : origin.x
        let target = CGRect(x: x, y: origin.y, width: w, height: Self.size)
        guard animated else {
            frame = target
            return
        }
        UIView.animate(withDuration: 0.26, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.frame = target
            self.layoutIfNeeded()   // 图标 / 数字 / 玻璃一起跟着变宽，别让它们瞬间跳
        }
    }

    func layoutIn(_ a: CGRect) {
        area = a
        guard !dragging else { return }
        applyFrame(animated: false)
    }

    // ───────────────────────────── 触摸 ─────────────────────────────

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        grab = touches.first?.location(in: self) ?? .zero
        dragging = false
        UIView.animate(withDuration: 0.12) { self.transform = CGAffineTransform(scaleX: 0.92, y: 0.92) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, let sv = superview else { return }
        let p = t.location(in: sv)
        if !dragging, hypot(p.x - center.x, p.y - center.y) < 10 { return }
        dragging = true
        // 一拖动就不算点按：把还没落地的那一次单击撤掉（别拖完球又冒出个菜单）
        pendingTap?.cancel()
        pendingTap = nil
        // 拖动时就跟手，但左右各留 edgeInset、上下夹在画面内（别被拖到屏幕边缘拿不回来）
        let spanY = max(area.height - Self.size, 0)
        let minX = area.minX + Self.edgeInset
        let maxX = max(minX, area.maxX - frame.width - Self.edgeInset)
        frame.origin = CGPoint(x: min(max(p.x - grab.x, minX), maxX),
                               y: min(max(p.y - grab.y, area.minY), area.minY + spanY))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        UIView.animate(withDuration: 0.12) { self.transform = .identity }
        if dragging {
            // 停在哪就记在哪：比例存下来，转屏 / 重进会话都还原到同一个相对位置
            let ball = ballRect
            xFraction = (ball.minX - area.minX - Self.edgeInset) / xSpan(in: area)
            yFraction = (ball.minY - area.minY) / max(area.height - Self.size, 1)
            UserDefaults.standard.set(xFraction, forKey: "menu.x")
            UserDefaults.standard.set(yFraction, forKey: "menu.y")
            // 老键继续写：退回旧版本时球还在原来那侧
            UserDefaults.standard.set(ball.midX > area.midX, forKey: "menu.right")
            dragging = false
            // 拖到另一半屏去了就掉头：药丸改朝新的内侧长
            applyFrame(animated: false)
            onDragEnd?()
        } else if expanded, !iconHit(touches.first) {
            // 药丸态点数字那一端：收回圆球（开菜单仍走图标那一端）
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            collapse()
        } else if doubleTapKeyboard(), onDoubleTap != nil {
            // 双击开键盘这一项开着：单击**先挂起**，等 0.24s 窗口过去再开菜单 —— 这一小段就是留给双击的判定时间；
            // 窗口内再点一下 = 双击，撤掉挂起的单击，直接开 / 收键盘（菜单不会先闪一下）
            let now = CACurrentMediaTime()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if now - lastTapAt < Self.doubleTapWindow {
                lastTapAt = 0
                pendingTap?.cancel()
                pendingTap = nil
                onDoubleTap?()
            } else {
                lastTapAt = now
                let work = DispatchWorkItem { [weak self] in
                    self?.pendingTap = nil
                    self?.onTap()
                }
                pendingTap?.cancel()
                pendingTap = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.doubleTapWindow, execute: work)
            }
        } else {
            // 这一项关着：没有双击要分辨，单击**立刻**开菜单
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onTap()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        dragging = false
        transform = .identity
        applyFrame(animated: false)
    }

    /// 当前圆球那 46×46 的位置（药丸态下 frame 比它宽）
    private var ballRect: CGRect {
        guard expanded else { return frame }
        let x = anchorRight ? frame.maxX - Self.size : frame.minX
        return CGRect(x: x, y: frame.minY, width: Self.size, height: Self.size)
    }

    /// 点到的是不是图标那一端（命中区比图标本身放宽一圈，手指好点）
    private func iconHit(_ touch: UITouch?) -> Bool {
        guard let p = touch?.location(in: self) else { return false }
        return icon.frame.insetBy(dx: -Self.gap, dy: -Self.gap).contains(p)
    }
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
