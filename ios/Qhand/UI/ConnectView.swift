import AVFoundation
import SwiftUI
import UIKit

/// 首页：一张设备图库，两档（远程 / 附近）交给系统 `TabView`。
///
/// 版式借 iOS「照片」App 的图库节奏：封面铺满一格、名字和状态压在封面下沿、其余操作收进长按菜单。
/// 列数同照片 App 一样双指捏合可调：竖屏最多 2 列、横屏最多 4 列（设置页也能选，两个方向各记一档）。
///
/// **原生控件约束**：标签栏、顶栏、滚动边缘、按钮、三点菜单一律系统控件——
/// 标签栏是 `TabView` + `Tab`（系统浮动标签栏），顶栏是 `NavigationStack` 的导航栏，
/// 三点菜单是 `.contextMenu`，滚动边缘是 iOS 26 的 `scrollEdgeEffectStyle`，不再自绘仿制。
struct ConnectView: View {
    @Bindable var app: AppModel

    /// 系统标签栏的当前档（原来是一个 `nearOpen` 布尔，改成 TabView 的 selection）
    @State private var tab: HomeTab = .remote
    /// 搜索档的输入词：iOS 18 起归搜索标签页自己的 `.searchable`，iOS 17.x 退回远程页导航栏的 `.searchable`
    @State private var searchQuery = ""
    /// 首页只挂一张 sheet：添加设备 / 重命名共用同一个 item，避免两个 `.sheet` 抢同一个呈现位
    @State private var sheet: HomeSheet?
    /// 添加设备表单提交后暂存的连接意图：等这张 sheet 关干净了再发起（理由见 `runPendingAdd`）
    @State private var pendingAdd: AddDeviceSheet.Request?
    @State private var deleting: SavedDevice?

    var body: some View {
        tabs
            // iOS 26 起搜索钮默认会并回主胶囊：这里显式要求「选中搜索档就激活搜索框」，
            // 尽量让它保持独立按钮的形态（系统行为，形态不由 App 决定，只能如实说明）
            .modifier(SearchTabActivation())
        // 切到「附近」时让对方马上报一次：刚进首页时看到的是上一轮缓存的列表。
        // 发现层也跟着这一档开关：停在远程页时不用一直收广播（见 `ControllerClient.setLanWatching`）
        .onChange(of: tab) { _, now in
            let near = now == .near
            app.controller.setLanWatching(near)
            if near { app.controller.refreshPeers() }
        }
        // 重命名以前塞在 alert 里（HIG — Alerts：alert 只做确认/极短输入，复杂输入用表单）：
        // 现在和「添加设备」共用同一张 sheet，改成一颗带标题栏的小表单
        .confirmationDialog(L.t("device_delete_title"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { d in
            Button(L.t("delete"), role: .destructive) { delete(d) }
        } message: { d in
            Text(L.t("device_delete_text", d.title))
        }
        .sheet(item: $sheet, onDismiss: runPendingAdd) { item in
            switch item {
            case let .add(mode):
                AddDeviceSheet(app: app, mode: mode) { req in
                    // 只记下意图并收掉这张表：连接交给 `onDismiss`，别在 sheet 还盖着的时候握手
                    pendingAdd = req
                    sheet = nil
                    // 兜底：`onDismiss` 万一没来（系统路径调整），这一拍也要把连接发出去
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { runPendingAdd() }
                }
            case let .rename(device):
                RenameDeviceSheet(device: device) { name in
                    app.devices.rename(device.code, to: name)
                }
            case let .unlock(device):
                // 保存 / 清除的结果用首页的提示条说一句：表单自己只负责收密码
                UnlockPasswordSheet(device: device) { msg in app.show(msg) }
            }
        }
        // 输入窗口收起之后连接才失败：原因用提示条说，首页不再常驻一块错误卡
        .onChange(of: app.connectError) { _, e in
            guard let e else { return }
            app.connectError = nil
            app.show(e)
        }
    }

    // ── 连接时机 ──

    /// 发起一单「添加设备」的连接：**等 sheet 关干净再连**。
    ///
    /// 这不是仪式感：握手经常几十毫秒就完成，而 sheet 的关闭动画要几百毫秒。若在表单里就调 `connect`，
    /// 握手成功时窗口最上层仍是那张正在消失的 sheet，会话页被 present 到它身上，sheet 一关就一起收走——
    /// 用户看到的是「设备已经出现在首页，但就是进不去控制页」，过一会儿会话自己断了还弹「连接失败」。
    /// 所以表单只交意图，这里在 `onDismiss`（以及一拍兜底）里才真正发起；`SessionPresenter.sync` 里另有一层重试兜底。
    private func runPendingAdd() {
        guard let req = pendingAdd else { return }
        pendingAdd = nil
        req.run(app)
    }

    // ── 标签栏 ──

    /// 标签栏双轨：
    /// - **iOS 18+**：改用 `Tab` 描述每一档，「搜索」交给 `Tab(value:role: .search)`——
    ///   渲染成什么样（iOS 26 起脱离主胶囊的独立圆钮、iOS 27 并回栏内）全部由系统决定，App 只声明语义；
    /// - **iOS 17.x**：没有 `Tab` / `TabRole`（两者都是 iOS 18 才引入），仍是 `.tabItem` 两档，
    ///   搜索入口退回导航栏的系统 `.searchable`。
    /// 两档的捏合换列、contextMenu、会话状态都在 `HomePage` 里，切标签栏写法不影响它们。
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $tab) {
                Tab(HomeTab.remote.title, systemImage: HomeTab.remote.symbol, value: HomeTab.remote) {
                    remotePage
                }
                Tab(HomeTab.near.title, systemImage: HomeTab.near.symbol, value: HomeTab.near) {
                    nearPage
                }
                // 搜索档：`role: .search` 让系统把它渲染成搜索钮（不是普通标签位），
                // 内容用系统 `List` + `Section`，过滤在本地做
                Tab(value: HomeTab.search, role: .search) {
                    NavigationStack {
                        DeviceSearchPage(app: app, query: $searchQuery) { d in
                            tapDevice(app, d)
                        }
                        .navigationTitle(L.t("search"))
                        .navigationBarTitleDisplayMode(.inline)
                        .searchable(text: $searchQuery, prompt: Text(L.t("search_devices")))
                    }
                } label: {
                    Label(HomeTab.search.title, systemImage: HomeTab.search.symbol)
                }
            }
        } else {
            TabView(selection: $tab) {
                NavigationStack {
                    Group {
                        if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            remoteContent
                        } else {
                            // 老系统没有搜索档：在导航栏下把图库换成同一套搜索结果列表
                            DeviceSearchPage(app: app, query: $searchQuery) { d in
                                tapDevice(app, d)
                            }
                        }
                    }
                    .searchable(text: $searchQuery, prompt: Text(L.t("search_devices")))
                }
                .tabItem { Label(HomeTab.remote.title, systemImage: HomeTab.remote.symbol) }
                .tag(HomeTab.remote)

                nearPage
                    .tabItem { Label(HomeTab.near.title, systemImage: HomeTab.near.symbol) }
                    .tag(HomeTab.near)
            }
        }
    }

    private var remotePage: some View {
        NavigationStack { remoteContent }
    }

    private var remoteContent: some View {
        HomePage(app: app, tab: .remote,
                 onAdd: { openSheet($0) },
                 onRename: { sheet = .rename($0) },
                 onDelete: { deleting = $0 },
                 onUnlockPassword: { sheet = .unlock($0) })
    }

    private var nearPage: some View {
        NavigationStack {
            HomePage(app: app, tab: .near,
                     onAdd: { openSheet($0) },
                     onRename: { sheet = .rename($0) },
                     onDelete: { deleting = $0 },
                     onUnlockPassword: { sheet = .unlock($0) })
        }
    }

    /// 选择牌收起之后再弹输入窗口：同一个位置连着弹两层，隔一帧系统会把第二层丢掉
    private func openSheet(_ mode: AddDeviceSheet.Mode) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { sheet = .add(mode) }
    }

    private func delete(_ d: SavedDevice) {
        if app.session?.code == d.code { app.closeSession() }
        app.devices.remove(d.code)
        app.ask(L.t("device_deleted", d.title), primary: L.t("undo")) { app.devices.restore(d) }
    }
}

/// 首页的一档（系统标签栏的 selection 值）
private enum HomeTab: Hashable {
    case remote
    case near
    /// 系统搜索档：只有 iOS 18+ 的 `Tab(role: .search)` 会选中它，iOS 17.x 分支不存在这一档
    case search

    var title: String {
        switch self {
        case .remote: return L.t("tab_connect")
        case .near: return L.t("near")
        case .search: return L.t("search")
        }
    }

    var symbol: String {
        switch self {
        case .remote: return "rectangle.on.rectangle"
        case .near: return "dot.radiowaves.left.and.right"
        case .search: return "magnifyingglass"
        }
    }
}

/// 一档图库页：远程（我的设备）/ 附近（同一网段里能直连的）。
///
/// 两页各自持有一份捏合列数锚点与滚动视图，切档时滚动位置、捏合基准互不干扰；
/// 顶栏由 `NavigationStack` 的导航栏提供（标题「Qhand」+ 右侧服务器状态与「＋」）。
private struct HomePage: View {
    let app: AppModel
    let tab: HomeTab
    let onAdd: (AddDeviceSheet.Mode) -> Void
    let onRename: (SavedDevice) -> Void
    let onDelete: (SavedDevice) -> Void
    /// 设备卡菜单里的「解锁密码」：弹安全输入表单（contextMenu 里放不了 TextField）
    let onUnlockPassword: (SavedDevice) -> Void

    /// 捏合的基准值：手指张合跨过阈值就换一档列数
    @State private var pinchAnchor: CGFloat?

    /// 此刻手指悬停在哪个格子上（控制码）：那一格描一圈边，告诉用户「松手会插到这里」
    @State private var dropTargetCode: String?

    /// 「我的设备」这几台在不在线（控制码 → 在不在）：服务器给的，和本地缓存的会话状态无关。
    /// 只停在首页这一档时才问（见 `presenceLoop`），问不到的那一轮留白、不冒充「不在线」
    @State private var presence: [String: Bool] = [:]
    /// 自动问「在不在线」的周期（纳秒）：和桌面端 `PRESENCE_EVERY_MS` 取同一个数
    private static let presenceEvery: UInt64 = 12_000_000_000
    /// App 在不在前台：退到后台就停问，回前台立刻补一轮
    @Environment(\.scenePhase) private var scenePhase

    // HIG — Layout：列数上限按 size class 判定（iPad 分屏 / 旋转都能走对分支），不再只看宽高比
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass

    private var isNear: Bool { tab == .near }

    var body: some View {
        GeometryReader { geo in
            // 列数上限交给 size class 判定（HIG — Layout：用 size classes 适配多任务与旋转）：
            // 只看宽高比的话，iPad 分屏那种“窄 + regular”的组合会走错分支
            let maxCols = maxColumns(width: geo.size.width)
            let landscape = maxCols > 2
            let cols = min(max(landscape ? app.settings.homeColsLandscape : app.settings.homeColsPortrait, 1), maxCols)
            Group {
                if isNear {
                    // 「附近」不摆图库大卡：这一档拿不到对方的真壁纸，16:9 封面只能填一层渐变，
                    // 却占掉快半屏，信息密度反而低于一行文字，所以改回系统列表行（见 `nearList`）
                    nearList
                } else {
                    gallery(cols: cols)
                        // 照片 App 改列数就是双指捏合：放大 → 格子变大（列数减），捏小 → 列数加
                        .simultaneousGesture(pinch(landscape: landscape, maxCols: maxCols))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(background)
        }
        // 顶栏交给系统导航栏：标题走 `.navigationTitle`，左右两侧都是原生工具栏项，滚动边缘交给系统
        .navigationTitle("Qhand")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            // 左侧：设置入口，系统 Button + `gearshape`，不另加任何自绘底
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(L.t("tab_settings"))
            }
            // 右侧两颗独立按钮：左「已连接」（点开是连接详情），右「加号」（添加设备）。
            // 以前两者塞进同一个 `Menu` 的 label 里，点哪儿都是弹「加哪一种」——状态那半边看不了也用不上。
            // 只并排还不够：iOS 26 会把同一个位置上的相邻项合进一块 shared glass，看起来仍是一颗长胶囊，
            // 所以中间夹一枚 `ToolbarSpacer(.fixed)` 把它们分成两组，各拿各的玻璃底。
            // 老系统没有 shared glass（每项本来就是独立按钮），不需要这一枚。
            ToolbarItem(placement: .topBarTrailing) {
                ServerStatusButton(app: app)
            }
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                AddDeviceButton(onAdd: onAdd)
            }
        }
        // 「附近」的刷新只由 TabView 的 selection 触发（见 ConnectView 的 `.onChange(of: tab)`）：
        // 这里不再挂 `.onAppear`，否则第一次切到「附近」时 onAppear 与 onChange 会各刷一次，
        // 同一轮广播发两遍、列表闪一下
    }

    /// 底色仍是定稿的 #1C1C1C，补一层极淡的径向提亮：纯平色上系统玻璃采样不到层次，玻璃就等于隐形。
    private var background: some View {
        ZStack {
            Home.bg
            RadialGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0)],
                           center: UnitPoint(x: 0.5, y: 0.94),
                           startRadius: 0, endRadius: 430)
        }
        .ignoresSafeArea()
    }

    // ── 列数 ──

    /// 列数上限：宽屏（iPad 全屏 / 分屏宽档）按宽度给 3 或 4 列，紧凑宽度（iPhone 竖屏、分屏窄档）2 列，
    /// iPhone 横屏（宽紧凑 + 高紧凑）仍是 4 列 —— 用 size class 判，不再用宽高比猜。
    private func maxColumns(width: CGFloat) -> Int {
        if hSizeClass == .regular {
            return width >= 700 ? 4 : 3
        }
        // 紧凑宽度：横屏（高度也紧凑）给 4 列，竖屏 2 列
        return vSizeClass == .compact ? 4 : 2
    }

    /// 按方向收上限：竖屏最多 2、横屏最多 4（存档里的值再夹一次，转屏不会崩版）
    private func setColumns(_ n: Int, landscape: Bool) {
        let v = min(max(n, 1), landscape ? 4 : 2)
        var s = app.settings
        if landscape { s.homeColsLandscape = v } else { s.homeColsPortrait = v }
        guard s != app.settings else { return }
        app.settings = s
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        app.show(L.t("home_cols_value", v))
    }

    private func pinch(landscape: Bool, maxCols: Int) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02)
            .onChanged { v in
                guard let anchor = pinchAnchor, anchor > 0 else { pinchAnchor = v.magnification; return }
                let now = min(max(landscape ? app.settings.homeColsLandscape : app.settings.homeColsPortrait, 1), maxCols)
                let k = v.magnification / anchor
                if k > 1.3, now > 1 {
                    setColumns(now - 1, landscape: landscape)
                    pinchAnchor = v.magnification
                } else if k < 0.77, now < maxCols {
                    setColumns(now + 1, landscape: landscape)
                    pinchAnchor = v.magnification
                }
            }
            .onEnded { _ in pinchAnchor = nil }
    }

    // ── 图库 ──

    private var peers: [LanDevice] { app.controller.peers }

    /// 局域网会话不在“我的设备”里（没有控制码、也不存盘），单独占一格，否则连上以后首页看不到它
    private var lanSession: RemoteSession? {
        guard let s = app.session, s.phase.isActive else { return nil }
        return app.devices.list.contains { $0.code == s.code } ? nil : s
    }

    /// 图库的格数（只算「我的设备」这一档；「附近」走 `nearList` 的列表，不摆格子）
    private var cellCount: Int {
        app.devices.list.count + (lanSession == nil ? 0 : 1)
    }

    private func gallery(cols: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if app.settings.server.trimmingCharacters(in: .whitespaces).isEmpty {
                    serverRow
                }
                // 两档共用同一条判定：一格都没有就走空态，有格子才画网格。
                // 空态只给图标 + 一句说明，不摆卡片；添加设备统一走导航栏右侧的状态胶囊
                if cellCount == 0 {
                    empty
                } else {
                    grid(cols: cols)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        // 滚动边缘：iOS 26 起交给系统的 `scrollEdgeEffectStyle`，老系统退回等效渐隐遮罩
        .nativeTopScrollEdge()
        // 「只停在首页才自动刷新」：这个循环挂在图库这一档上，切到「附近」、进设置、进远程画面
        // 都会把视图摘走、连带取消循环；`id` 用设备列表本身，增删改一台就立刻补问一轮
        .task(id: app.devices.list.map { "\($0.code):\($0.resume)" }.joined(separator: ",")) {
            await presenceLoop()
        }
        // 三处「刚空出来」的时刻各补问一轮，不必干等 12 秒那一拍：从远程画面回到主页
        // （`showingSession` 落回 false）、App 回前台、中转服务器刚连上（`handle` 从 0 变非 0，
        // 那之前 `look` 一律问不出去，只能留白）
        .onChange(of: app.showingSession) { _, showing in
            if !showing { askPresence() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { askPresence() }
        }
        .onChange(of: app.controller.server) { _, server in
            if server.isConnected { askPresence() }
        }
    }

    /// 停在首页这一档时每 12 秒问一次「在不在线」，连同第一轮。
    /// 退到后台就不发（`scenePhase`），回前台不等满一轮、下一拍立刻补问；
    /// 进了远程画面（`showingSession`）也不问——首页在导航栈里还留着，只该在它自己露着的时候问
    private func presenceLoop() async {
        while !Task.isCancelled {
            if scenePhase == .active && !app.showingSession { askPresence() }
            try? await Task.sleep(nanoseconds: Self.presenceEvery)
        }
    }

    /// 问一轮：只问有重连凭证的那几台（服务器要验过凭证才肯说谁在线）。
    /// 问不到就留着上一轮的结果，首轮问不到则整片留白——宁可不说，也不冒充「不在线」
    private func askPresence() {
        let items = app.devices.list
            .filter { !$0.resume.isEmpty }
            .map { (code: $0.code, resume: $0.resume) }
        guard !items.isEmpty else { return }
        app.controller.look(items) { got in
            guard let got else { return }
            var next: [String: Bool] = [:]
            for it in items { next[it.code] = got.contains(it.code) }
            presence = next
        }
    }

    /// 一格的在线状态：「我的设备」里的每一台都连接成功过，凭证一定在；剩下就只看这一轮服务器答没答。
    /// 没答（没连上中转服务器 / 超时 / 对面服务器版本不认识 `Look`）= 未知，不冒充「不在线」
    private func presenceState(for d: SavedDevice) -> DevicePresence {
        guard let online = presence[d.code] else { return .unknown }
        return online ? .online : .offline
    }

    // ── 「附近」：系统列表行 ──

    /// 「附近」这一档用系统 `List`（`.insetGrouped`）而不是图库网格：
    /// 附近设备没有真壁纸（拿不到对方的桌面画面），16:9 大卡的封面只能填渐变，
    /// 分组、行高、分隔线、高亮、置灰全交给系统，一行读完「平台 · 名字 · 地址 · 能不能连」。
    /// 列数捏合在这一档没有意义，所以也不挂 `pinch`。
    /// 连过、但这会儿没被发现到的那些（按指纹排、也按地址排一遍：万一对方的指纹变了，地址还在同一台）
    /// 口径是"只收连接成功过的"（见 `LanSeenStore`），发现层 20 秒过期不再把卡片带走，只把它标成不在线
    private var offlineSeen: [LanSeen] {
        let ids = Set(peers.map(\.id))
        let addrs = Set(peers.map(\.addr))
        return app.lanSeen.items.filter { !ids.contains($0.id) && !addrs.contains($0.addr) }
    }

    private var nearList: some View {
        List {
            // 一台设备一张卡片：`.insetGrouped` 的圆角卡片是「每个 Section 一张」，
            // 所以这里不再把所有设备塞进同一个 Section（那样多台会共用一张卡、被分隔线串成一串），
            // 改成每台设备各自一个 Section。分组头只挂在每一段的第一张卡上，避免每张卡都顶一行小标题
            ForEach(Array(peers.enumerated()), id: \.element.id) { i, d in
                Section {
                    NearbyRow(app: app, device: d)
                } header: {
                    if i == 0 { Text(L.t("discovered_devices")) }
                }
            }
            // 连接成功过的：不随发现层过期消失，排成第二段，标"不在线"；只在这里给移除。
            // 同样一台一张卡
            ForEach(Array(offlineSeen.enumerated()), id: \.element.id) { i, s in
                Section {
                    NearbyRow(app: app, device: s.offlineDevice, online: false, canForget: true)
                } header: {
                    // 组间距已经压小（见下面 `.listSectionSpacing`），这里补一道上边距，
                    // 让「发现的」和「已保存的」两段之间还看得出分界
                    if i == 0 { Text(L.t("near_saved")).padding(.top, 14) }
                }
            }
        }
        .listStyle(.insetGrouped)
        // 一台设备一个 Section 之后，卡片之间的空隙就完全由「组间距」决定，而 `.insetGrouped`
        // 默认给了约 35pt —— 连着几台就稀成一片。这里压到 8，卡片挨得紧一些
        .listSectionSpacing(8)
        .overlay {
            // 空态交给系统的 `ContentUnavailableView`：和搜索档的空结果同一套观感，不自绘
            if peers.isEmpty && offlineSeen.isEmpty { nearEmpty }
        }
    }

    /// 「附近」的空态：系统空态容器 + 那颗统一的绿色圆底放大镜
    private var nearEmpty: some View {
        ContentUnavailableView {
            Label {
                Text(L.t("near_empty"))
            } icon: {
                NearbyGlyph(size: 34)
            }
        } description: {
            Text(L.t("near_empty_help"))
        }
    }

    /// 分组头：两档共用同一套排版（`.headline`、`Home.text`、左对齐、读屏当标题），
    /// 只差文案 key——「我的设备」/「发现的设备」
    private func sectionHeader(_ key: String) -> some View {
        Text(L.t(key))
            .font(.headline)
            .foregroundStyle(Home.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func grid(cols: Int) -> some View {
        // 卡片形态：16:9 宽扁封面 + 卡片下方两行信息，格间放到 18（参考版式的疏密），两侧仍留 20
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: cols), spacing: 22) {
            // 只画「我的设备」：附近那档走 `nearList` 的系统列表，不再进这套网格
            if let s = lanSession {
                LanSessionTile(session: s) { app.showCurrentSession() }
            }
            // 分组头「我的设备」：交给 LazyVGrid 的 Section header 渲染，系统会把它排成横跨所有列的一整行，
            // 不占卡片格位，因此 16:9 卡片尺寸、18/22 间距、捏合换列与 contextMenu 均不受影响。
            // 局域网会话不在「我的设备」里，所以留在 Section 之外
            Section {
                ForEach(app.devices.list) { d in
                    DeviceTile(
                        device: d,
                        session: app.session?.code == d.code ? app.session : nil,
                        connecting: app.connectingCode == d.code,
                        presence: presenceState(for: d),
                        onTap: { tap(d) },
                        onRename: { onRename(d) },
                        onCopy: {
                            UIPasteboard.general.string = Code.format(d.code)
                            app.show(L.t("copied"))
                        },
                        onUnlockPassword: { onUnlockPassword(d) },
                        // 封面只换本机偏好：和桌面端一样默默切换、不弹提示，卡片自己会变
                        onCycleCover: { _ = app.devices.cycleCover(d.code) },
                        onDelete: { onDelete(d) },
                        onDisconnect: { app.closeSession() }
                    )
                    // 长按拖动排序：顺序只由用户决定（`DeviceStore.move` 落盘），不再有任何自动排序。
                    // 系统 `.draggable` 的预览就是这张卡的快照，抬起、飞行、落位全由系统给，
                    // 不另造拖动手势，也不改卡片的点按与菜单（菜单已挪到封面右上角的「⋯」，
                    // 长按这一下让给拖动——两者都是长按起步，放在同一块区域上必然互相抢手势）
                    .draggable(d.code)
                    .dropDestination(for: String.self) { items, _ in
                        guard let from = items.first else { return false }
                        withAnimation(.snappy(duration: 0.22)) {
                            app.devices.move(from, to: d.code)
                        }
                        dropTargetCode = nil
                        return true
                    } isTargeted: { inside in
                        // 拖动经过时给目标格描边；离开就撤掉，只留当前这一格亮
                        if inside {
                            dropTargetCode = d.code
                        } else if dropTargetCode == d.code {
                            dropTargetCode = nil
                        }
                    }
                    .overlay {
                        // 描边只是提示，不吃点击（`allowsHitTesting(false)`），否则卡片点不动
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Home.good, lineWidth: 2)
                            .opacity(dropTargetCode == d.code ? 1 : 0)
                            .allowsHitTesting(false)
                    }
                }
            } header: {
                sectionHeader("my_devices")
            }
        }
        .padding(.horizontal, 20)
    }

    private func tap(_ d: SavedDevice) {
        tapDevice(app, d)
    }

    /// 空图库（「我的设备」这一档）：照片 App 的空态也是居中的一句话，不摆卡片。
    /// 「附近」的空态在 `nearEmpty`，走系统的 `ContentUnavailableView`
    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle.slash")
                .scaledFont(size: 30, weight: .light)
                .foregroundStyle(Home.text3)
            Text(L.t("my_devices_empty"))
                .scaledFont(size: 14)
                .foregroundStyle(Home.text2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 44)
        .padding(.top, 64)
    }

    /// 还没填服务器：图库顶上一行提示，不占一张卡（点了直接进设置）。
    /// 用系统 `Button(.borderless)` 承载，图标 + 文字 + 尾部 chevron 都是原生控件的内容，不再手排可点区域。
    private var serverRow: some View {
        Button { app.showSettings = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                Text(L.t("setup_server_title"))
                Spacer(minLength: 6)
                Text(L.t("go_settings"))
                Image(systemName: "chevron.right")
            }
            .font(.subheadline)
            .padding(.horizontal, 20)
            .frame(height: 44)
        }
        .buttonStyle(.borderless)
    }
}

// ───────────────────────────── 首页共用的 sheet ─────────────────────────────

/// 点一台已存设备之后的走向。原来只写在 `HomePage.tap(_:)` 里，
/// 现在首页格子和搜索档的列表都要用，抽成一份，两条入口不会跑偏。
private func tapDevice(_ app: AppModel, _ d: SavedDevice) {
    guard let s = app.session, s.code == d.code else {
        app.connect(code: d.code)
        return
    }
    switch s.phase {
    case .live: app.showCurrentSession()
    case .connecting, .reconnecting, .waitingHost: break   // 正在进行：格子自己在转圈，不重复发
    case .failed, .ended, .closed: app.connect(code: d.code)   // 上一轮已经结束：点它就是重连
    }
}

/// 搜索档的激活方式：`tabViewSearchActivation` 是 iOS 26 才有的，
/// 这里明确要「选中搜索档就激活搜索框」（`.searchTabSelection`），
/// 目的只是尽量让搜索钮保持独立按钮形态——最终形态仍由系统版本决定。
private struct SearchTabActivation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabViewSearchActivation(.searchTabSelection)
        } else {
            content
        }
    }
}

/// 搜索档的内容：系统 `List` + `Section`，按设备名与控制码在本地过滤。
///
/// 结果行用系统列表行（不再是 16:9 网格卡）：搜索是一次性挑一台，列表行的行高、分隔线、
/// 高亮、滑动删除都由系统给。空结果交给系统的 `ContentUnavailableView.search(text:)`，
/// 自带「无结果」图标与文案，不自绘空态。
private struct DeviceSearchPage: View {
    let app: AppModel
    @Binding var query: String
    /// 命中项点击：走和首页格子完全相同的连接逻辑
    let onTap: (SavedDevice) -> Void

    /// 去掉首尾空白后的搜索词
    private var keyword: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 控制码只认数字：敲「123 456」「123456」「123-456」都能命中
    private var digits: String { keyword.filter { $0.isASCII && $0.isNumber } }

    private var hits: [SavedDevice] {
        guard !keyword.isEmpty else { return app.devices.list }
        return app.devices.list.filter { d in
            d.title.localizedStandardContains(keyword)
                || Code.format(d.code).localizedStandardContains(keyword)
                || d.code.localizedStandardContains(keyword)
                || (!digits.isEmpty && d.code.contains(digits))
        }
    }

    var body: some View {
        List {
            if !hits.isEmpty {
                Section {
                    ForEach(hits) { d in
                        Button { onTap(d) } label: { row(d) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text(L.t("my_devices"))
                }
            }
        }
        .overlay {
            if hits.isEmpty {
                ContentUnavailableView.search(text: keyword)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// 一行：机型符号（系统层级渲染）+ 设备名 / 控制码 + 右侧状态
    private func row(_ d: SavedDevice) -> some View {
        let connecting = app.connectingCode == d.code
        let live = app.session?.code == d.code && app.session?.phase == .live
        return HStack(spacing: 12) {
            Image(systemName: OsKind.thumbSymbol(hostOs: d.hostOs))
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 20))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title)
                    .lineLimit(1)
                Text(Code.format(d.code))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            if connecting {
                ProgressView()
            } else if live {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Home.good)
                    .accessibilityHidden(true)
            }
        }
        // 行内任何位置都能点（不只是文字），命中区与系统列表行一致
        .contentShape(Rectangle())
        // 读屏：把两行读成一句，再把「正在连接 / 在线」当状态念
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L.list([d.title, Code.format(d.code)]))
        .accessibilityValue(connecting ? L.t("connecting") : (live ? L.t("device_online") : ""))
    }
}

/// 首页只挂一张 sheet：添加设备（远程 / 局域网）与重命名共用同一个 `.sheet(item:)`，
/// 两个独立的 `isPresented` 抢同一个呈现位时会互相顶掉。
private enum HomeSheet: Identifiable {
    case add(AddDeviceSheet.Mode)
    case rename(SavedDevice)
    /// 设备卡菜单里的「解锁密码」：contextMenu 收不了输入框，改弹这张表单
    case unlock(SavedDevice)

    var id: String {
        switch self {
        case let .add(mode): return "add-\(mode)"
        case let .rename(device): return "rename-\(device.code)"
        case let .unlock(device): return "unlock-\(device.code)"
        }
    }
}

/// 重命名设备：以前是 `.alert` 里内嵌 `TextField`，改成一张小表单
/// （HIG — Alerts：alert 只做确认与极短输入，改名这种带校验的输入应该用表单）
private struct RenameDeviceSheet: View {
    let device: SavedDevice
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var focused: Bool

    init(device: SavedDevice, onSave: @escaping (String) -> Void) {
        self.device = device
        self.onSave = onSave
        _name = State(initialValue: device.title)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField(L.t("device_name_placeholder"), text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(save)
                    // HIG — Accessibility：输入框要有可读名称
                    .accessibilityLabel(L.t("device_name"))
            }
            .navigationTitle(L.t("rename"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // HIG — Modals：模态要有「取消」这条出口，只留保存会让用户没有退路
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("save"), action: save)
                        .disabled(trimmed.isEmpty || trimmed == device.title)
                }
            }
            .onAppear { focused = true }
        }
        // HIG — Sheets / Keyboard：大字号或横屏下键盘弹起会把保存按钮顶出可视区，留一档 .large
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave(trimmed)
        dismiss()
    }
}

/// 记这台设备的解锁密码：桌面端在设备卡菜单里就地展开一段输入区，
/// iOS 的 `.contextMenu` 里放不了 `TextField`、弹出菜单也会随点击收起，所以改成一张独立表单。
///
/// 存储直接复用 `UnlockSecrets`（按 hostKey 在钥匙串里分区，和桌面端 `lib/unlock` 的分区口径一致），
/// 连上时由既有解锁流程自动取用——这里只负责收密码、存密码、清密码。
private struct UnlockPasswordSheet: View {
    let device: SavedDevice
    /// 保存 / 清除之后回报一句，交给首页的提示条显示
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    /// 安全输入：密码在屏幕上只显示圆点
    @State private var password = ""
    /// 内存里也不攥着明文：初值取「有 / 没有」，真正的密码始终只在钥匙串里
    @State private var stored: Bool
    @FocusState private var focused: Bool

    init(device: SavedDevice, onDone: @escaping (String) -> Void) {
        self.device = device
        self.onDone = onDone
        _stored = State(initialValue: UnlockSecrets.has(device.hostKey))
    }

    private var trimmed: String { password.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L.t("unlock_password_placeholder"), text: $password)
                        .focused($focused)
                        .submitLabel(.done)
                        .textContentType(.password)
                        .onSubmit(save)
                        // HIG — Accessibility：安全输入框也要有可读名称
                        .accessibilityLabel(L.t("unlock_password"))
                } footer: {
                    Text(L.t("unlock_password_help", device.title))
                }
                // 已存过密码才给「清除」：没有密码时这条按钮无处可点
                if stored {
                    Section {
                        Button(L.t("unlock_password_clear"), role: .destructive) { clear() }
                    }
                }
            }
            .navigationTitle(L.t("unlock_password"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("save"), action: save)
                        .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        UnlockSecrets.save(device.hostKey, trimmed)
        // `UnlockSecrets.save` 不回报错误（钥匙串被锁、没有指纹时会静默不写）：
        // 这里回读一次确认真的落进钥匙串了，存失败就说失败，不假装成功
        guard UnlockSecrets.has(device.hostKey) else {
            onDone(L.t("unlock_password_failed"))
            return
        }
        onDone(L.t("unlock_password_saved"))
        dismiss()
    }

    private func clear() {
        UnlockSecrets.forget(device.hostKey)
        guard !UnlockSecrets.has(device.hostKey) else {
            onDone(L.t("unlock_password_failed"))
            return
        }
        onDone(L.t("unlock_password_cleared"))
        dismiss()
    }
}

// ───────────────────────────── 图库里的格子 ─────────────────────────────

/// 格子外壳：封面本身是 **16:9 宽扁矩形**（参考版式的设备卡比例）。
/// 用 `Color.clear` 先按 16:9 定出格子，封面铺在这块尺寸里再裁掉溢出，
/// 这样 `scaledToFill` 的原始比例不会反过来撑大格子。
/// 卡片里只留封面，上面压一颗在线状态胶囊（见 `PresenceBadge`）；设备名 / 副标题画在**卡片下方**
/// （见 `TileCaption`），「⋯」菜单占名称行最右端。
///
/// 形状与配色全部交回系统，不再有 18pt 圆角 / 1px 描边 / 白光渐变卡面这三样手写数字：
/// - 形状：iOS 26 用 `ConcentricRectangle`（圆角半径由容器的同心关系推导，跟外层卡片、屏幕边距
///   自动对齐），并**显式给下限** `.concentric(minimum: .fixed(18))`——无参的 `ConcentricRectangle()`
///   在网格卡这种没有同心父容器的位置上推导不出半径，会退化成 0（卡面变成直角），
///   所以这里钉一个 18pt 的地板，和下面老系统分支的 `cornerRadius: 18` 对齐；
///   老系统退回 `RoundedRectangle(cornerRadius: 18, style: .continuous)`；
/// - 卡面：`.fill` 系统语义色（深色 / 浅色、增强对比度都由系统给）；
/// - 描边：`.separator` 系统语义色，粗细按 `displayScale` 换算成 1 物理像素。
private struct TileShell<Content: View>: View {
    @Environment(\.displayScale) private var displayScale

    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    /// 1 物理像素的描边（系统 `displayScale` 换算，不是硬编码的 1pt）
    private var hairline: CGFloat { 1 / max(displayScale, 1) }

    /// 卡面圆角：老系统与 iOS 26 共用同一个数字，两档视觉才对得上
    private static var cornerRadius: CGFloat { 18 }

    var body: some View {
        // iOS 26 的 `ConcentricRectangle` 只符合 `Shape`，不符合 `InsettableShape`，
        // 所以不擦成 `AnyShape`（`.containerShape` 会编译不过）、也不用 `.containerShape`，
        // 各系统版本直接各走一条具体形状的分支
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                // 同心圆角 + 明确下限：能同心就跟外层对齐，推导不出（网格卡没有同心父容器）就落到 18pt，
                // 不再退化成直角；四个角同参（`isUniform`），和老系统的连续圆角一致
                shell(ConcentricRectangle(corners: .concentric(minimum: .fixed(Self.cornerRadius)),
                                          isUniform: true))
            } else {
                shell(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            }
        #else
            shell(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        #endif
    }

    /// 外壳本体：形状以 `Shape` 泛型传入，填充 / 裁切 / 描边 / 命中区用同一个形状
    private func shell<S: Shape>(_ shape: S) -> some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .background { shape.fill(Color(.secondarySystemBackground)) }
            .overlay { content }
            .clipShape(shape)
            .overlay { shape.stroke(.separator, lineWidth: hairline) }
            .contentShape(shape)
    }
}

/// 卡片里的内容只有封面这一层，按本机记的封面档（`SavedDevice.cover`）画：
/// * 真壁纸档（默认）：对方报上来的**真实远程壁纸**优先，还没连过（拿不到壁纸）时退成系统底色 + 一颗平台符号；
/// * 画面档：iOS 侧没有帧缓存，同样落到真壁纸，再没有就落到符号；
/// * 渐变档：按对端系统配色画渐变（桌面端 `.hc-cover-grad` 的同一套颜色与方向）。
/// 任何一档都不压名字，名字与副标题统一在下面的 `TileCaption`；封面上只有外层叠的那颗状态胶囊
/// （`PresenceBadge`），卡片形状由外层 `TileShell` 决定。
private struct TileCover: View {
    /// 平台对应的 SF Symbols 机型符号（唯一来源：`OsKind.thumbSymbol(hostOs:)`）
    let symbol: String
    /// 真实远程壁纸；没有就 nil
    let paper: UIImage?
    let spinning: Bool
    /// 会话正在跑时的「此刻画面」（见 `LiveMirror`）：这一层铺在壁纸上面
    var liveLayer: AVSampleBufferDisplayLayer? = nil
    /// 封面档（本机偏好，来源 `SavedDevice.cover`）。默认真壁纸：只有 `DeviceTile` 会传，
    /// `LanSessionTile`（局域网会话拿不到壁纸）不传就走默认档
    var kind: CoverKind = .auto
    /// 对端系统：只用来挑「渐变」档的配色（桌面端 `f-mac / f-win / f-linux …` 的同一套）
    var os: OsKind = .unknown

    /// 静态封面：对方报上来的壁纸。会话正跑着时上面还会再铺一层实时画面（`liveLayer`），
    /// 那是独立的一层，不走这里 —— 跟桌面端 `frame ?? real ?? paper` 的回落顺序一致：
    /// 实时画面 → 对方壁纸 → 机型符号。渐变档是用户自己选的「不画图」，任何图都不上
    private var image: UIImage? {
        guard kind != .gradient else { return nil }
        return paper
    }

    var body: some View {
        ZStack {
            // 底：系统语义底色（深色 / 浅色、增强对比度由系统给）
            Color(.secondarySystemBackground)
            if kind == .gradient {
                // 渐变档：配色 / 色标位置 / 方向都照桌面端 `.hc-cover-grad.f-*`（135° = 左上 → 右下）。
                // 桌面端这一档本就不画任何图，所以不上图标、也不压下沿黑边
                LinearGradient(stops: CoverGradient.stops(os),
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else if let image {
                // 壁纸是被控端压过的缩略图（最长边 1280），卡片按 3x 还要再放大一档：
                // 放大用高质量插值，边缘不会出现廉价的双线性锯齿
                Image(uiImage: image).resizable().interpolation(.high).antialiased(true).scaledToFill()
            } else {
                // 还没拿到真实壁纸：一颗系统机型符号，形状与明暗都是系统画的
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .imageScale(.large)
                    .font(.system(size: 34))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            // 实时画面：会话还在跑就铺这一层（透明的，没帧时下面是壁纸）。它和会话页吃的是
            // 同一条解码通路，所以是真的在动，不是抽一帧定格
            if let liveLayer {
                MirrorSurface(layer: liveLayer)
                    .allowsHitTesting(false)
            }
            if kind != .gradient {
                // 图档下沿压一点点黑：浅色壁纸下白色加载指示不会消失。
                // 渐变档不上这条边（桌面端 `.hc-cover-grad` 本身没有这层遮罩）
                Rectangle()
                    .fill(.linearGradient(colors: [.clear, Color.black.opacity(0.28)],
                                          startPoint: .center, endPoint: .bottom))
            }
            if spinning {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.85)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// 「渐变」档的配色：逐字照抄桌面端 `client/src/styles.css` 的 `.hc-cover-grad.f-*`。
/// 桌面端写的是 `linear-gradient(135deg, A, B 55%, C)`，这里用 `Gradient.Stop` 的 `location` 表达同一个 55% 色标
private enum CoverGradient {
    static func stops(_ os: OsKind) -> [Gradient.Stop] {
        // 三个色值按 0/55%/100% 三个色标落位（桌面端 `linear-gradient(135deg, A, B 55%, C)`）
        let rgb: (UInt32, UInt32, UInt32)
        switch os {
        case .mac: rgb = (0x2B1D5E, 0x6C4BD8, 0xC387FF)
        case .windows: rgb = (0x0A2148, 0x1467D8, 0x51B4FF)
        case .linux: rgb = (0x2A0A16, 0xA6361F, 0xF0863A)
        case .ios: rgb = (0x2A1B5C, 0x8B5CF6, 0x5AC8FA)
        case .android: rgb = (0x0E2A2A, 0x2C8C7A, 0xA7E8C8)
        case .unknown: rgb = (0x2C3140, 0x555F75, 0x555F75)
        }
        return [Gradient.Stop(color: Color(rgb: rgb.0), location: 0),
                Gradient.Stop(color: Color(rgb: rgb.1), location: 0.55),
                Gradient.Stop(color: Color(rgb: rgb.2), location: 1)]
    }
}

private extension Color {
    /// 桌面端配色是 CSS 里的 `#rrggbb`，挪过来按同值解成 sRGB
    init(rgb: UInt32) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255,
                  opacity: 1)
    }
}

/// 「我的设备」里一格的在线状态，三档。
///
/// 「我的设备」里的每一台都连接成功过（列表只加连通的设备），所以手上都有重连凭证，`look` 会带上它
/// 去问服务器（见 `ClientMsg::Look`：服务器只回答凭证对得上的查询）。那么只剩两种情况会让状态问不出来：
/// 中转服务器没连上 / 超时，或者对面的服务器版本还不认识 `Look`——那是**不知道**，不是**不在线**，
/// 必须单独一档显示，不能留白，也不能冒充「不在线」。
private enum DevicePresence {
    /// 服务器说在线（会话正在跑时也是这一档）
    case online
    /// 服务器说不在线（这一轮问到了答复，只是被控端没在）
    case offline
    /// 这一轮没问出结果：没连上中转服务器、超时，或者对面服务器版本还不认识 `Look`
    case unknown

    var labelKey: String {
        switch self {
        case .online: "device_online"
        case .offline: "device_away"
        case .unknown: "device_unknown"
        }
    }

    /// 有实心点的是服务器真答过的两档；`unknown` 用空心圈，形状上就与「确定」区分开
    var solid: Bool { self == .online || self == .offline }
}

/// 封面左上角的在线标记：一颗小圆点 + 一档文字（在线 / 不在线 / 未知），压在封面上的半透明胶囊。
///
/// 位置与桌面端设备卡一致：`client/src/components/ConnectView.tsx` 的 `.hc-state` 也贴在封面左上角，
/// 两端同一个信息落同一个位置，来回切端不用重新找。
///
/// 口径：会话在跑 = 确定在线；没在跑就看服务器这一轮的答复。问不出来时给的是「未知」，
/// 不再整块留白——留白看着像坏了，也分不清「不在线」和「没问到」。
private struct PresenceBadge: View {
    let presence: DevicePresence

    /// 圆点颜色：在线是绿点；不在线给实心浅白；未知给空心圈，形状上就与「确定」区分开
    private var mark: Color {
        switch presence {
        case .online: Home.good
        case .offline: Color.white.opacity(0.75)
        case .unknown: Color.white.opacity(0.75)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            // 实心 = 服务器答过；空心 = 这一轮没问到
            Circle()
                .fill(presence.solid ? mark : .clear)
                .overlay(Circle().strokeBorder(mark, lineWidth: 1))
                .frame(width: 6, height: 6)
            Text(L.t(presence.labelKey))
                .scaledFont(size: 10.5, weight: .medium)
                .foregroundStyle(Color.white)
                .lineLimit(1)
        }
        // 形状定死，不随名字长短变化
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        // 和桌面端那颗胶囊同一个底色：封面是亮壁纸还是暗画面，白字都压得住
        .background(Color.black.opacity(0.26), in: Capsule())
        // 卡片整体的 accessibilityLabel 已经含状态，这里不重复念
        .accessibilityHidden(true)
    }
}

/// 卡片下方的两行信息：第一行设备名（较大、加粗）＋最右端的插槽，第二行状态 / 控制码 / 地址 / 最后连接时间。
/// 行宽跟卡片同宽并向左对齐，长名字截断，不换行把整排卡片撑歪。
///
/// 名称行最右端留了一个尾随插槽：设备卡在那儿放「⋯」菜单（在线状态已挪到封面左上角，见 `PresenceBadge`），
/// 不做菜单的格子（例如局域网会话）传 `EmptyView()` 即可。
private struct TileCaption<Trailing: View>: View {
    let title: String
    let subtitle: String
    let subtitleTint: Color
    /// 名称行最右端那一格：设备卡放「⋯」菜单，别的格子不传就是空的
    private let trailing: Trailing

    init(title: String, subtitle: String, subtitleTint: Color,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleTint = subtitleTint
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // 名称行：名字占满剩余宽度、放不下就截尾，尾随插槽钉在最右端
            HStack(alignment: .center, spacing: 6) {
                Text(title)
                    .scaledFont(size: 14, weight: .semibold)
                    .foregroundStyle(Home.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                trailing
            }
            Text(subtitle)
                .scaledFont(size: 11.5)
                .foregroundStyle(subtitleTint)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }
}

/// 「我的设备」里的一格：封面 16:9 + 卡下方两行信息；点封面连接，长按出系统菜单（`.contextMenu`）
private struct DeviceTile: View {
    let device: SavedDevice
    let session: RemoteSession?
    let connecting: Bool
    /// 这台在不在线（见 `DevicePresence`：问不出来也有「未知」这一档说法，不留白）
    let presence: DevicePresence
    let onTap: () -> Void
    let onRename: () -> Void
    let onCopy: () -> Void
    /// 菜单里的「解锁密码」：contextMenu 里放不了输入框，交给首页弹一张安全输入的表单
    let onUnlockPassword: () -> Void
    /// 菜单里的「封面」：点一下换下一档（本机偏好，立刻存盘）
    let onCycleCover: () -> Void
    let onDelete: () -> Void
    /// 卡片右下角那颗「断开」：会话在跑时取代「⋯」，在首页就能挂掉
    let onDisconnect: () -> Void

    private var waiting: Bool {
        if case .waitingHost = session?.phase { return true }
        return false
    }

    /// 会话正在跑：这台设备此刻确定在线
    private var live: Bool { session?.phase == .live }

    /// 封面：对方报上来的真实壁纸（连过一次就有了，按控制码存在内存里）
    private var paper: UIImage? { DevicePapers.shared.paper(for: device.code) }

    /// 封面上的平台符号（唯一来源：`OsKind.thumbSymbol(hostOs:)`）
    private var symbol: String { OsKind.thumbSymbol(hostOs: device.hostOs) }

    /// 这把 hostKey 能不能在钥匙串里分区存密码（和 `UnlockSecrets.account` 同一判定：
    /// 64 位十六进制的公钥指纹。没连过的设备没有指纹，存不了）
    private var unlockStorable: Bool { UnlockSecrets.storable(device.hostKey) }

    /// 本机是否记着这台设备的解锁密码（钥匙串读一次；首页设备卡只有几格，读取成本可忽略）
    private var unlockStored: Bool { UnlockSecrets.has(device.hostKey) }

    /// 「解锁密码」这一项的文字：存不了就把原因写进这一行，不让它点了没反应
    private var unlockTitle: String {
        let head = L.t("unlock_password")
        guard unlockStorable else { return "\(head) · \(L.t("unlock_no_key"))" }
        return "\(head) · \(L.t(unlockStored ? "unlock_state_saved" : "unlock_state_none"))"
    }

    /// 名称右端的在线标记：会话在跑 = 确定在线；没在跑就看服务器这一轮的答复；问不出来就是未知
    private var presenceMark: DevicePresence { live ? .online : presence }

    private var subtitle: String {
        if waiting { return L.t("device_waiting") }
        if connecting { return L.t("connecting") }
        var parts: [String] = []
        parts.append(Code.format(device.code))
        if !device.hostOs.isEmpty { parts.append(device.hostOs) }
        if device.lastConnected > 0 { parts.append(relativeTime(device.lastConnected)) }
        return parts.joined(separator: " · ")
    }

    /// 卡片菜单的内容（封面 → 重命名 → 解锁密码 → 复制控制码 →（分隔）→ 移除）。
    ///
    /// 项序与分组照桌面端设备卡菜单（client/src/components/ConnectView.tsx 的 `DeviceCard`）。
    /// 桌面端每项右侧都带一个值（当前档位名 / 已保存·未保存 / 控制码），系统菜单画不出右侧槽位，
    /// 所以值并进标题（`封面 · 真壁纸`）表达同一信息。
    /// 桌面端还有一项「配对码」，iOS 侧没有按设备编辑配对码的入口，未臆造，待确认后再补
    @ViewBuilder private var menuItems: some View {
        Button { onCycleCover() } label: {
            Label("\(L.t("cover")) · \(L.t(device.cover.labelKey))",
                  systemImage: "square.stack.3d.up")
        }
        Button { onRename() } label: { Label(L.t("rename"), systemImage: "pencil") }
        // 解锁密码：密码用 `UnlockSecrets` 按 hostKey 存本机钥匙串，没有指纹的设备存不了，
        // 这时整项禁用（标题里已写明原因），不会点了没反应
        Button { onUnlockPassword() } label: {
            Label(unlockTitle, systemImage: "lock")
        }
        .disabled(!unlockStorable)
        Button { onCopy() } label: { Label(L.t("copy_code"), systemImage: "doc.on.doc") }
        // 桌面端用一条 `.dd-sep` 把「移除」和上面几项隔开，这里用系统菜单的分隔线表达同一分组
        Divider()
        Button(role: .destructive) { onDelete() } label: { Label(L.t("forget"), systemImage: "trash") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 封面和左上角那颗状态胶囊是 ZStack 里的两个兄弟：封面整块合成一个无障碍元素
            // （`.accessibilityElement(children: .ignore)` + 下面那串标签），状态只是画上去的，
            // 不吃点击、也不进合成元素
            ZStack(alignment: .topLeading) {
                TileShell {
                    TileCover(symbol: symbol, paper: paper, spinning: connecting,
                              liveLayer: live ? LiveMirror.shared.layer(for: device.code) : nil,
                              kind: device.cover, os: device.os)
                }
                // 会话还在跑（人已经点过「回到首页」）：卡片外面套一圈呼吸光，
                // 首页上一眼就能认出「这台还连着」，不用回会话里确认
                .liveGlow(active: live)
                .onTapGesture {
                    guard !connecting, !waiting else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onTap()
                }
                .accessibilityElement(children: .ignore)
                // 分隔符按语言来：中文全角逗号、英文半角逗号加空格
                // （原来硬编码「，」，英文界面下读屏会念成中文标点 — HIG — Accessibility：标签需本地化）
                // 在线状态画在封面左上角，读屏标签里照样念在名字后面：
                // 「名字、在线、控制码…」，顺序与视觉上的「先看到状态再看名字」不冲突
                .accessibilityLabel(L.list(
                    [device.title, L.t(presenceMark.labelKey)] + [subtitle]
                ))
                .accessibilityAddTraits(.isButton)

                // 在线状态贴在封面左上角，与桌面端 `.hc-state` 同一个位置
                PresenceBadge(presence: presenceMark)
                    .padding(8)
                    .allowsHitTesting(false)
            }


            // 名称行最右端原来是状态标记，现在归「⋯」菜单（项与分组见 `menuItems`）。
            // 菜单本身仍是系统 `Menu`，分隔线、置灰、动效都由系统给；长按这一下留给拖动排序
            // （见 `ConnectView.grid(cols:)`），菜单改由这颗按钮点开，两者不再抢同一个手势
            //
            // 副标题固定用次级文字色：在线状态已经由封面左上角的 `PresenceBadge` 表达，
            // 名称下面那行（控制码 · 系统 · 上次连接）不再跟着染绿
            TileCaption(title: device.title, subtitle: subtitle,
                        subtitleTint: Home.text2) {
                if live {
                    // 这一台正连着：⋯ 换成断开，图形与写法照会话功能面板右上角那颗
                    // （`OrbToolbar` 的 `topBarTrailing`：矩形带右箭头 + 「断开」二字，同一种红）。
                    // 会话页里那套二次确认在这里不做 —— 首页点卡片本来就是「再进去」，断开要的是快
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onDisconnect()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 12, weight: .semibold))
                            Text(L.t("disconnect"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Home.bad)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .fixedSize()
                        // 胶囊画出来只有 22 高：命中区用负 inset 撑到 44，别撑高名称行
                        .contentShape(Rectangle().inset(by: -11))
                    }
                    // 胶囊底和会话过场里那颗「取消连接」同一套玻璃（`.orbGlass(Capsule())`），
                    // 首页其它地方也都是这一种底，不另画一种
                    .orbGlass(Capsule(), interactive: true)
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.t("disconnect"))
                } else {
                    Menu {
                        menuItems
                    } label: {
                        Image(systemName: "ellipsis")
                            .scaledFont(size: 16, weight: .bold)
                            .foregroundStyle(Home.text2)
                            // 画的是 30×20，命中区用负 inset 往外扩到 44 高：既不撑高名称行，
                            // 手指也够得着（HIG — 最小可点区 44×44）
                            .frame(width: 30, height: 20)
                            .contentShape(Rectangle().inset(by: -12))
                    }
                    .accessibilityLabel(L.t("more"))
                }
            }
        }
    }
}

/// 「附近」里的一行：同一网段里的一台，点一下直连（没有控制码）。
///
/// **为什么是列表行**：这一档拿不到对方的真壁纸，16:9 大卡的封面只能填一层渐变，
/// 占掉快半屏却几乎不传达信息；改成系统列表行后分组、行高、分隔线、高亮、置灰全归系统。
/// 行内排布与搜索档的行保持一致：平台符号 + 名字 / 地址 + 尾部状态，不另加自绘底。
private struct NearbyRow: View {
    let app: AppModel
    let device: LanDevice
    /// 这一行是不是刚被发现到的：不是的话（连过、这轮没看见）标"不在线"
    var online: Bool = true
    /// 能不能从存档里移除：只有存档里的行才给，发现到的行删掉它下次还会冒出来，给了反而误导
    var canForget: Bool = false

    private var connecting: Bool { online && app.connectingLan == device.addr }

    /// 平台符号（唯一来源：`OsKind.thumbSymbol(hostOs:)`）
    private var symbol: String { OsKind.thumbSymbol(hostOs: device.os) }

    /// 尾部状态：只有「正在连」和「连不上」才有话说；能连的时候留空——
    /// 系统列表里行本身就是入口，不再多摆一颗按钮
    private var note: String? {
        if connecting { return L.t("near_connecting") }
        if !online { return L.t("near_offline") }
        if device.busy { return L.t("near_busy") }
        if !device.accepting { return L.t("near_waiting") }
        return nil
    }

    /// 从存档里移除这一台：下次不再留在「附近」（对方再被发现在线时照旧出现，那是发现层的事）
    private func forget() {
        let old = app.lanSeen.items.first { $0.id == device.id }
        app.lanSeen.forget(device.id)
        // 和「我的设备」里删除一样给一次撤销：手滑删掉还能放回来
        app.ask(L.t("near_forgotten", device.title), primary: L.t("undo")) {
            if let old { app.lanSeen.restore(old) }
        }
    }

    private func connect() {
        guard online, device.connectable, !connecting else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        app.connectLan(device)
    }

    var body: some View {
        // 整行是 `Button`：命中区与系统列表行一致，读屏也自带按钮语义；
        // 不给 `.disabled`（会把长按菜单一起冻住），能不能连在动作里判、视觉上用透明度表达
        Button(action: connect) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 20))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.title)
                        .lineLimit(1)
                    Text(device.addr)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if connecting {
                    ProgressView()
                        .controlSize(.small)
                } else if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .contentShape(Rectangle())
        }
        // `.plain`：列表里不该再摆高填充按钮——`.borderedProminent` 是页面主操作的样式，
        // 一屏十行全是蓝钮既重也不合列表惯例
        .buttonStyle(.plain)
        .opacity(online && (device.connectable || connecting) ? 1 : 0.55)
        // 存档里的行左滑移除：和"我的设备"里那一套一致
        .swipeActions(edge: .trailing) {
            if canForget {
                Button(role: .destructive, action: forget) {
                    Label(L.t("near_forget"), systemImage: "trash")
                }
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = device.addr
                app.show(L.t("copied"))
            } label: { Label(L.t("copy_addr"), systemImage: "doc.on.doc") }
            if canForget {
                Button(role: .destructive, action: forget) {
                    Label(L.t("near_forget"), systemImage: "trash")
                }
            }
        }
        // 读屏：整行念成一句「名字，地址」，状态当值；`.ignore` 不让地址被念两遍
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.list([device.title, device.addr]))
        .accessibilityValue(note ?? "")
    }
}

/// 局域网会话（不在“我的设备”里）占的一格：点一下回到画面
private struct LanSessionTile: View {
    let session: RemoteSession
    let onOpen: () -> Void

    /// 封面上的平台符号（唯一来源：`OsKind.thumbSymbol(hostOs:)`）
    private var symbol: String { OsKind.thumbSymbol(hostOs: session.os.rawValue) }

    private var live: Bool { session.phase == .live }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TileShell {
                TileCover(symbol: symbol, paper: nil, spinning: session.phase != .live)
            }
            .onTapGesture { if live { onOpen() } }

            TileCaption(title: session.hostName,
                        subtitle: live ? L.t("session_live_card") : L.t("connecting"),
                        subtitleTint: live ? Home.good : Home.text2) {
                EmptyView()
            }
        }
    }
}


// ───────────────────────────── 添加设备的输入窗口 ─────────────────────────────

/// 「＋」选完之后的那张输入窗口：远程（6 位控制码 + 可选配对码 + 可选锁屏密码）/ 局域网（地址 + 可选锁屏密码）。
/// 骨架仍是系统弹窗那四件东西：一行标题、一颗关闭圆钮、圆角输入槽、一颗主按钮；配对码和锁屏密码
/// 都做成可选槽（留空就走原来的流程：连的时候对方再问配对码、锁屏时再弹密码窗）。
struct AddDeviceSheet: View {
    enum Mode: String, Identifiable {
        case remote, lan
        var id: String { rawValue }
    }

    /// 局域网直连的默认端口，和 Rust 的 `DEFAULT_LAN_PORT`、桌面端设置里的默认值一致
    static let defaultLanPort = 60000

    let app: AppModel
    let mode: Mode
    /// 提交：只把「连哪台、带什么口令」这一份意图交出去，**不在表单里直接发起连接**。
    /// 表单自己在 dismiss 的同时就握手的话，握手常常几十毫秒就回来，而这张 sheet 的关闭动画还没走完：
    /// 会话页会被挂到这张正在消失的 sheet 上、跟着一起被收走 —— 设备进了首页却不进控制页，
    /// 过一会儿会话断了才弹「连接失败」。所以交给外面，等 sheet 关干净再连（见 `ConnectView.runPendingAdd`）
    let onRequest: (Request) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    /// 可选：第一次连这台设备要的配对码（留空也行，连的时候对方会再问一次）
    @State private var pair = ""
    /// 可选：对方的锁屏密码。填了就在握手后存进本机钥匙串，对方锁屏时自动投
    @State private var unlockPw = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private var isRemote: Bool { mode == .remote }

    /// 配对码只在填满 6 位时才算数：少一位当没填，不做半截配对
    private var pairCode: String? { pair.count == 6 ? pair : nil }

    /// 去空白后的锁屏密码，空串等于没填
    private var unlockSecret: String? {
        let p = unlockPw.trimmingCharacters(in: .whitespaces)
        return p.isEmpty ? nil : p
    }

    private var ready: Bool { isRemote ? Code.parse(text) != nil : Self.parseLan(text) != nil }

    var body: some View {
        // 系统表单：`.navigationTitle` 出标题、`.cancellationAction` 出「取消」、
        // `Form` + `TextField` 出原生输入行。原来那套「手排标题 + 30pt 玻璃圆钮 + 自绘圆角输入槽
        // + 主按钮样式」全部删掉（HIG — Forms / Text fields）
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) {
                        // 控制码保持 24pt 大号数字（这是这张表单唯一要突出的输入），字号行内指定
                        TextField("",
                                  text: $text,
                                  prompt: Text(isRemote ? "123456" : L.t("lan_addr_placeholder"))
                                            .foregroundStyle(Home.text3))
                            .keyboardType(isRemote ? .numberPad : .URL)
                            .textContentType(isRemote ? .oneTimeCode : nil)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .scaledFont(size: isRemote ? 24 : 17, weight: .semibold, design: .rounded)
                            .multilineTextAlignment(isRemote ? .center : .leading)
                            .monospacedDigit()
                            .focused($focused)
                            .onChange(of: text) { _, v in
                                if isRemote {
                                    // 控制码只有 6 位数字：多输的当场吃掉，粘进来的整段也收得干净
                                    let c = String(v.filter { $0.isASCII && $0.isNumber }.prefix(6))
                                    if c != v { text = c }
                                }
                                error = nil
                            }
                            .accessibilityLabel(isRemote ? L.t("code_label") : L.t("lan_addr"))
                        if isRemote {
                            Button { paste() } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L.t("connect_paste"))
                        }
                    }
                } footer: {
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Home.errorText)
                    } else {
                        Text(isRemote ? L.t("connect_hint") : L.t("lan_addr_hint"))
                    }
                }

                // 配对码 / 锁屏密码都是可选项：留空就走原来的流程（连的时候对方再问配对码、
                // 锁屏时再弹密码窗）。标签交给表单左侧行首，不再手拼「标签 + 自绘输入槽」
                if isRemote {
                    Section {
                        TextField(L.t("pairing_label"), text: $pair,
                                  prompt: Text(L.t("add_pair_placeholder")))
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .monospacedDigit()
                            .onChange(of: pair) { _, v in
                                // 和主码一样：只留 6 位数字，粘进来的整段也收得干净
                                let c = String(v.filter { $0.isASCII && $0.isNumber }.prefix(6))
                                if c != v { pair = c }
                                error = nil
                            }
                    }
                }

                Section {
                    SecureField(L.t("unlock_field"), text: $unlockPw,
                                prompt: Text(L.t("add_unlock_placeholder")))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: unlockPw) { _, _ in error = nil }
                }

                Section {
                    Button { submit() } label: {
                        Text(L.t("connect")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!ready)
                }
            }
            .navigationTitle(isRemote ? L.t("add_remote") : L.t("add_lan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 关闭：系统的取消按钮（原来是自己画的 30pt 玻璃圆钮 + xmark）
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("cancel")) { dismiss() }
                }
            }
            .onAppear { focused = true }
        }
    }

    private func paste() {
        guard let s = UIPasteboard.general.string, let code = Code.find(s) else {
            app.show(L.t("connect_no_code_in_clipboard"))
            return
        }
        text = code
    }

    private func submit() {
        if isRemote {
            guard let code = Code.parse(text) else {
                error = L.t("problem_invalid_code")
                return
            }
            // 配对码填了半截就别往下走：6 位是协议里定死的长度，少一位必然配对失败
            if !pair.isEmpty, pairCode == nil {
                error = L.t("add_pair_incomplete")
                return
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequest(.remote(code: code, pairing: pairCode, unlock: unlockSecret))
        } else {
            guard let addr = Self.parseLan(text) else {
                error = L.t("lan_addr_invalid")
                return
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequest(.lan(addr: addr, unlock: unlockSecret))
        }
    }

    /// 局域网地址：`IP:端口`；只写 IP 就补默认端口（和 Rust 默认的 60000 一致），端口越界算填错
    static func parseLan(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !s.contains(" ") else { return nil }
        let parts = s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let host = String(parts[0]).trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !host.contains("/") else { return nil }
        guard parts.count == 2 else { return "\(host):\(defaultLanPort)" }
        guard let port = Int(parts[1].trimmingCharacters(in: .whitespaces)), port > 0, port < 65536 else { return nil }
        return "\(host):\(port)"
    }
}

extension AddDeviceSheet {
    /// 一次「添加设备」的意图：表单只负责收集，真正发起连接的时机由外面在 sheet 关干净之后决定
    enum Request {
        case remote(code: String, pairing: String?, unlock: String?)
        case lan(addr: String, unlock: String?)

        func run(_ app: AppModel) {
            switch self {
            case let .remote(code, pairing, unlock):
                app.connect(code: code, pairing: pairing, unlock: unlock)
            case let .lan(addr, unlock):
                // 地址在表单里已经规范化过（`parseLan` 补了默认端口），这里只把它包成一台设备
                let d = LanDevice(id: addr, name: "", os: "", addr: addr, accepting: true, busy: false)
                app.connectLan(d, unlock: unlock)
            }
        }
    }
}

// ───────────────────────────── 顶栏：连接状态 / 添加设备 ─────────────────────────────

/// 「已连接」按钮（导航栏右侧靠左那颗）：只讲状态，点开是连接详情。
///
/// 外观走系统原生：不自绘胶囊、不关 shared glass 底（iOS 26 的系统胶囊由系统自己画）、不加内边距，
/// 内容落在工具栏项的默认基线上，和旁边的加号同高。
/// **不放转圈**：`ProgressView` 是无限动画，一直让 Core Animation 按刷新率出帧，
/// 首页静止也降不下来；而「转」这个动作本身不传达任何信息，点色加文案已经说清了。
/// 「连接中」挂太久由 `ControllerClient.connectingTimeout` 兜底落成离线
///
/// **弹的是小窗不是 sheet**：详情只有几行数字，撑满一屏既打断上下文，还要多按一次「完成」才退出；
/// 这里用 `.popover` 贴着按钮弹出，量级和旁边「＋」的下拉一致，点窗外就收。
/// iPhone 紧凑宽度下系统默认会把 popover 退化成 sheet，所以显式声明 `presentationCompactAdaptation(.popover)`
/// 要求它保持小窗形态（iOS 16.4+，本项目最低 17.0）。
struct ServerStatusButton: View {
    let app: AppModel
    @State private var showDetail = false

    private var state: (color: Color, text: String) { ServerStateStyle.of(app.controller.server) }

    var body: some View {
        let s = state
        Button { showDetail.toggle() } label: {
            HStack(spacing: 5) {
                Circle().fill(s.color)
                    .frame(width: 8, height: 8)
                    // HIG — Accessibility：状态已由文案表达，状态点是纯视觉冗余，读屏不重复念
                    .accessibilityHidden(true)
                Text(s.text)
                    .lineLimit(1)
            }
        }
        .accessibilityLabel(L.t("conn_detail_title"))
        .accessibilityValue(s.text)
        .accessibilityHint(L.t("conn_detail_hint"))
        .popover(isPresented: $showDetail, arrowEdge: .top) {
            ServerInfoPopover(app: app)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// 「加号」按钮（导航栏右侧靠右那颗）：动作和以前一样，只是不再借状态文案当门面。
/// 系统 `Menu` 给下拉、命中区、读屏与深浅外观，不自绘弹层
struct AddDeviceButton: View {
    /// 选完「加哪一种」之后交给首页：远程控制码 / 局域网地址
    let onAdd: (AddDeviceSheet.Mode) -> Void

    var body: some View {
        Menu {
            Button(L.t("add_remote")) { onAdd(.remote) }
            Button(L.t("add_lan")) { onAdd(.lan) }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel(L.t("add_device"))
    }
}

/// 服务器状态 → 点色 / 文案。顶栏那颗按钮和详情面板用同一套，颜色与说法不会两处各写一遍
enum ServerStateStyle {
    static func of(_ state: ServerState) -> (color: Color, text: String) {
        switch state {
        case .connected: return (Home.good, L.t("server_online"))
        case .connecting: return (Home.warn, L.t("server_connecting"))
        case .disconnected: return (Home.bad, L.t("server_offline"))
        }
    }
}

/// 连接详情：只留「服务器地址」和「延迟」两行（外加一行状态），其余一律不摆。
///
/// 形态是**贴着顶栏按钮弹出的小窗**（`.popover`），不是整屏 sheet：详情就两行数字，
/// 用户按「点开 → 扫两眼 → 点窗外收起」的节奏走，撑满一屏既打断上下文，还得多按一次「完成」。
/// 所以这里不套 `NavigationStack` / `Form` 那套整页模板，改成紧凑的「标题 + 状态 + 两行键值」，
/// 行距与字号按弹层尺寸收一档；底色交给系统的 popover 材质，不另铺一层。
///
/// **不放「重新测量」按钮，也不显示证书指纹**：延迟在小窗打开时自动量一次，量不到就显示「—」；
/// 指纹属于诊断信息，要看它去设置页（那边有完整的一行），不该占着小窗的地方。
///
/// 延迟口径：有会话就报对方回的实时往返（`Stats.rttMs`），没有会话就量一次本机到中转服务器的往返
/// （`measureLatency`：借一台有重连凭证的设备问一句 `look`）。量不到就显示「—」，不编数字。
struct ServerInfoPopover: View {
    let app: AppModel

    /// 量出来的往返（毫秒）；nil = 没量到
    @State private var latency: Double?
    @State private var measuring = false

    /// 小窗宽度：放得下「名称 + 数值」两列，又不至于宽成一张卡片页
    private static let width: CGFloat = 292

    private var state: (color: Color, text: String) { ServerStateStyle.of(app.controller.server) }

    private var serverText: String {
        let s = app.settings.server.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? L.t("server_not_set") : s
    }

    /// 离线原因（有就显示在状态下面）
    private var problemText: String? {
        if case .disconnected(let p) = app.controller.server { return Messages.problem(p) }
        return nil
    }

    /// 面板展示的延迟：会话的实时往返优先，其次才用这次量到的值
    private var latencyText: String {
        if let rtt = app.session?.stats?.rttMs { return L.t("latency_ms", Int(rtt.rounded())) }
        if measuring { return L.t("conn_detail_measuring") }
        if let ms = latency { return L.t("latency_ms", Int(ms.rounded())) }
        return "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header

            if let p = problemText {
                Text(p)
                    .scaledFont(size: 11)
                    .foregroundStyle(Home.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle()
                .fill(Home.cardLine)
                .frame(height: 1)
                .padding(.vertical, 1)

            VStack(alignment: .leading, spacing: 7) {
                row(L.t("server_address"), serverText, monospaced: true)
                row(L.t("conn_detail_latency"), latencyText, monospaced: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: Self.width)
        .task { measure() }
    }

    /// 小窗头部：一行小标题 + 状态点与状态文案
    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L.t("conn_detail_title"))
                .scaledFont(size: 11, weight: .semibold)
                // 品牌橙的小字档：标题是这扇小窗的「强调」，正文仍是中性灰白
                .foregroundStyle(Theme.accentText)
            HStack(spacing: 6) {
                Circle().fill(state.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(state.text)
                    .scaledFont(size: 13, weight: .semibold)
                    .foregroundStyle(Home.text)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 一行键值：左边名称（三级色）、右边数值（一级色，数字等宽，过长从中间截断）
    private func row(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .scaledFont(size: 11.5)
                .foregroundStyle(Home.text3)
            Spacer(minLength: 8)
            Text(value)
                .scaledFont(size: 12, weight: .medium, monospacedDigit: monospaced)
                .foregroundStyle(Home.text)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
    }

    /// 量一次往返：只拿有重连凭证的设备去问（服务器要验过凭证才肯答）。
    /// 小窗打开时自动量这一下（`.task`），量到就填进「延迟」那一行；量不到显示「—」，不编数字
    private func measure() {
        guard !measuring else { return }
        guard app.session?.stats?.rttMs == nil else { return }
        let items = app.devices.list
            .filter { !$0.resume.isEmpty }
            .map { (code: $0.code, resume: $0.resume) }
        guard !items.isEmpty, app.controller.server.isConnected else { return }
        measuring = true
        app.controller.measureLatency(items) { ms in
            latency = ms
            measuring = false
        }
    }
}

/// 输入配对码（对方要求配对、或者对方的身份变了）
struct PairingSheet: View {
    let app: AppModel
    let request: AppModel.PairingRequest
    @State private var code = ""
    /// 提交后暂存的这次连接（配对码 + 要不要扔掉旧公钥），等这张表消失再真正发起
    @State private var pending: Pending?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    struct Pending {
        let lanAddr: String?
        let lanName: String
        /// 用户刚输入的配对码（不是控制码：控制码在 `request.code` 里）
        let pairing: String
        let forget: Bool
    }

    private var problem: String { Messages.problem(request.problem) }

    var body: some View {
        // 系统表单 + 系统导航栏：标题、取消钮、输入行都由系统给。
        // 原来那套「手排标题 + 30pt 玻璃圆钮 + 6 格自绘验证码 + 主按钮样式」全部删掉
        // （HIG — Forms / Text fields：一次性密码用 `.textContentType(.oneTimeCode)` 交给系统）
        NavigationStack {
            Form {
                Section {
                    TextField(L.t("pairing_label"), text: $code, prompt: Text("000000"))
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .focused($focused)
                        .monospacedDigit()
                        .scaledFont(size: 24, weight: .semibold, design: .rounded)
                        .accessibilityLabel(L.t("pairing_label"))
                        .accessibilityValue(L.t("pairing_code_value", code.count))
                        .onChange(of: code) { _, v in
                            let c = String(v.filter { $0.isASCII && $0.isNumber }.prefix(6))
                            if c != v { code = c } else if c.count == 6 { submit() }
                        }
                } footer: {
                    Label(problem,
                          systemImage: request.problem.kind == "hostKeyChanged"
                                        ? "exclamationmark.shield.fill" : "lock.shield.fill")
                        .foregroundStyle(request.problem.kind == "pairingRequired" ? Home.text2 : Home.warn)
                }

                Section {
                    Text(L.t("pairing_hint"))
                        .foregroundStyle(Home.text2)
                }

                Section {
                    Button { submit() } label: {
                        Text(L.t("connect")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(code.count != 6)
                }
            }
            .navigationTitle(L.t("pairing_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("cancel")) { dismiss() }
                }
            }
            .onAppear { focused = true }
            // 这张表走了才开始连（`submit` 只记意图）
            .onDisappear { fire() }
        }
    }

    private func submit() {
        guard code.count == 6 else { return }
        // 和「添加设备」同一个道理：先把要连什么记下来，等这张表消失再发起。
        // 边关边连的话，握手若在关闭动画里就成功，会话页会挂在正在消失的 sheet 上被一起收走
        pending = Pending(lanAddr: request.lanAddr,
                          lanName: request.lanName,
                          pairing: code,
                          // 对方公钥变了 = 它重装过 / 换了机器：先把按地址记下的那枚扔掉，
                          // 否则永远卡在「指纹对不上」
                          forget: request.problem.kind == "hostKeyChanged")
        dismiss()
    }

    /// 表单关了再发：局域网来的原路交回 `connectLan`（局域网会话没有控制码，`code` 是空串，
    /// 走中转那条路拿空串去解析必然报「控制码应为 6 位数字」）
    private func fire() {
        guard let p = pending else { return }
        pending = nil
        if let addr = p.lanAddr {
            app.connectLan(LanDevice(addr: addr, name: p.lanName), pairing: p.pairing, forgetKey: p.forget)
        } else {
            app.connect(code: request.code, pairing: p.pairing, forgetKey: p.forget)
        }
    }
}

/// 会话在跑时卡片外面的那圈呼吸光：品牌色渐变描边 + 一层同色外发光，1.8 秒一个来回。
///
/// 为什么放在首页而不是只留那颗状态胶囊：回到首页后会话照旧在跑（画面还在往这台手机送，
/// 只是不显示了），光靠左上角一颗小小的「在线」标签，看不出「这一路正连着」和「只是服务器说它在线」
/// 的区别。外圈光在余光里就能看见，又不会动到卡面内容。
///
/// HIG — Motion：开启「减弱动态效果」时不做呼吸，只留一圈静态细描边（信息还在，不再动）。
private struct LiveGlow: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Theme.c1, Theme.c3, Theme.c1],
                                           startPoint: .topLeading,
                                           endPoint: .bottomTrailing),
                            lineWidth: pulse ? 2.4 : 1.2
                        )
                        .opacity(pulse ? 0.95 : 0.5)
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: active ? Theme.c1.opacity(pulse ? 0.38 : 0.12) : .clear,
                    radius: pulse ? 14 : 7)
            .onAppear { start() }
            .onChange(of: active) { _, on in
                if on { start() } else { pulse = false }
            }
    }

    private func start() {
        guard active, !reduceMotion else {
            pulse = false
            return
        }
        withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { pulse = true }
    }
}

private extension View {
    func liveGlow(active: Bool) -> some View { modifier(LiveGlow(active: active)) }
}

/// 首页卡片上的「此刻画面」：把解码器喂的那一层 `AVSampleBufferDisplayLayer` 原样铺在这里。
///
/// 不用 `Image`：那要先把帧转成位图，一帧一次渲染，代价随卡片数量翻倍；这里同一份
/// `sampleBuffer` 直接进显示层，GPU 顺手裁成卡片大小，画面还是逐帧的。
/// 透明背景 —— 没帧的时候看不见，底下就是壁纸。
private struct MirrorSurface: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    final class Host: UIView {
        var surface: AVSampleBufferDisplayLayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            // 卡片尺寸变化（列数、旋转）：跟着改层的 frame，关掉隐式动画，免得画面滑一下
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface?.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Host {
        let v = Host()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        layer.videoGravity = .resizeAspectFill
        v.surface = layer
        v.layer.addSublayer(layer)
        // 告诉解码器「卡片现在真的在屏上」：会话页那一层早就摘了，解码还继续跑就靠这个标记
        LiveMirror.shared.setAttached(layer, true)
        return v
    }

    func updateUIView(_ v: Host, context: Context) {
        if v.surface !== layer {
            if let old = v.surface {
                LiveMirror.shared.setAttached(old, false)
                old.removeFromSuperlayer()
            }
            v.surface = layer
            v.layer.addSublayer(layer)
            LiveMirror.shared.setAttached(layer, true)
        }
        layer.videoGravity = .resizeAspectFill
    }

    static func dismantleUIView(_ v: Host, coordinator: ()) {
        // 卡片滚出屏幕：层摘下来，解码器那边 `mirrorTick` 看到标记为 false 就不再喂帧
        if let old = v.surface { LiveMirror.shared.setAttached(old, false) }
        v.surface?.removeFromSuperlayer()
        v.surface = nil
    }
}
