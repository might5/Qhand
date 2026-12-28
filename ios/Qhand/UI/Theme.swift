import SwiftUI
import UIKit

/// 配色和图标的渐变一致（#F79046 → #F7A855 → #FFDB9E，取自 `assets/icon.png` 新图标的橙色圆环），深色界面，和 Android 版一样
///
/// 品牌色换代（金 → 橙）：图标重画之后，`Theme.c1/c2/c3`、`Theme.accent/accentText`、`Home.brand1/2/3`、
/// `Home.focusLine/focusWell/focusGlow`、`AccentColor` 全部按新图标的橙色取样，一处定义、全 App 生效；
/// 组件层不改写法，只换 token 的值。
/// 全 App 的底色与层级：**一套中性灰**，和首页 `Home.bg` 的 #1C1C1C 同族。
///
/// 以前这里是一套偏蓝的深色（#0B0D14 / #151925 / #1D2231），首页换成 #1C1C1C 之后，
/// 设置、共享本机、会话菜单、解锁这几页还是蓝的，点进弹层就换了套色板。
/// 现在底色直接取首页那一档，菜单 / 弹层只靠**明暗**（card / cardHi）和描边分层，
/// 不再出现任何一种独立配色的「蓝板」。可读性靠文字三级色（text / sub / faint）保证。
enum Theme {
    /// 品牌橙三档：深橙（图标外缘）→ 主橙（图标主体）→ 浅橙高光（图标内侧反光）
    static let c1 = Color(hex: 0xF79046)
    static let c2 = Color(hex: 0xF7A855)
    static let c3 = Color(hex: 0xFFDB9E)
    /// 品牌强调色：用于 `.tint`、选中态、较大字号与图形（#F7A855 在 bg / card / cardHi 上均 ≥ 8:1）
    static let accent = Color(hex: 0xF7A855)
    /// 小字场景的强调色（C3）：主橙在小字号上略沉，提亮一档更透气，且与主橙拉开层级
    /// （#FFC078 在 bg / card / cardHi 上约 10.8 / 10.0 / 9.2:1）。
    /// 规则：用 `.caption` / `.footnote` 及以下字号承载强调色时用这一档。
    static let accentText = Color(hex: 0xFFC078)
    static let good = Color(hex: 0x4FB98A)
    /// 状态色转琥珀：品牌色换代成橙之后，warn 必须与 accent 拉开距离，
    /// 否则「忙碌 / 提醒」和「强调」混成一片（原来品牌是金时，warn 反过来提成橙）
    static let warn = Color(hex: 0xEFC24B)
    static let bad = Color(hex: 0xF26574)
    /// 页面底色：与首页 `Home.bg` 同一档 #1C1C1C
    static let bg = Color.adaptive(dark: 0x1C1C1C, light: .systemBackground)
    /// 一级面（卡片 / 菜单）：比底色亮一档，中性灰
    static let card = Color.adaptive(dark: 0x232323, light: .secondarySystemBackground)
    /// 二级面（弹层 / 对话框）：再亮一档
    static let cardHi = Color.adaptive(dark: 0x2A2A2A, light: .tertiarySystemBackground)
    /// 描边：跟随「增强对比度」（A5）。默认 0.07，开启增强后提到 0.22，卡片边界不再消失
    static let stroke = Color.adaptiveStroke(normal: 0.07, high: 0.22)
    /// 文字三级：与首页 `Home.text / text2 / text3` 同一套语义
    static let text = Color.adaptive(dark: 0xF1F0ED, light: .label)
    static let sub = Color.adaptive(dark: 0xA2A19C, light: .secondaryLabel)
    /// 三级文字（C2）：品牌 hex 从 #6B6A65 提到 #919190。
    /// 原值在 bg / card / cardHi 上只有 3.14 / 2.90 / 2.65，10–12pt 说明文字不达 4.5:1；
    /// 新值在各面上为 5.40 / 4.98 / 4.55，全部 ≥ 4.5:1，层级仍是「比 sub 淡一档」。
    static let faint = Color.adaptive(dark: 0x919190, highContrast: 0xA9A8A5, light: .tertiaryLabel)

    static let gradient = LinearGradient(colors: [c1, c2, c3], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let softGradient = LinearGradient(colors: [c1.opacity(0.28), c2.opacity(0.18), c3.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: alpha)
    }

    // ───────────── 语义色层（C1）─────────────
    //
    // 色板不再是一组「写死的 hex」，而是「品牌 hex + 环境规则」：同一个 token 由系统按当前
    // `colorScheme` 与 `colorSchemeContrast` 解析出具体值，组件只管用 `Theme.bg / card / text`
    // 这类语义名。
    //
    // 深色是本产品的品牌外观（根节点 `preferredColorScheme(.dark)` 锁定），浅色分支只做兜底：
    // 交给系统语义色（`.systemBackground` / `.label` 等），不另设一套白底品牌色板，也不改现有深色观感。

    /// 深色面用品牌 hex，浅色面交给系统语义色；`highContrast` 是「增强对比度」开启时的深色档
    static func adaptive(dark: UInt32, highContrast: UInt32? = nil, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            guard traits.userInterfaceStyle != .light else { return light }
            return UIColor(hex: traits.accessibilityContrast == .high ? (highContrast ?? dark) : dark)
        })
    }

    /// 描边/分隔线这类白色叠加层：增强对比度时提高不透明度（A5）
    static func adaptiveStroke(normal: Double, high: Double) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor.white.withAlphaComponent(traits.accessibilityContrast == .high ? high : normal)
        })
    }
}

extension UIColor {
    /// 与 `Color(hex:)` 同一套取色规则：`UIColor` 动态色里要返回 UIKit 实例，所以这里再写一份
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: alpha)
    }
}

// ───────────────────────────── 液态玻璃 ─────────────────────────────

/// 全 App **唯一**的玻璃渲染入口：悬浮球、首页三处（状态药丸 / 粘贴胶囊 / dock）、
/// 会话页状态条与二级面板、提示条、键盘工具条、游戏布局编辑条，全部走这一个 View。
///
/// 严格按苹果 Liquid Glass 规范（WWDC25「Meet Liquid Glass」/「Build a SwiftUI app with Liquid Glass」）：
/// 1. **只用系统 API 生成玻璃**：`Color.clear.glassEffect(_:in:)`，变体一律 `Glass.regular`。
///    不手写 opacity、不叠白色高光渐变、不给玻璃描边、不给玻璃加投影——那些都是自绘模拟。
/// 2. **不染色**：不使用 `Glass.tint`。染色只应用于表达语义（强调某个按钮），不用来压明暗。
///    历史上的 `tint(0.5)` 就是拿染色替玻璃撑场面，已删除。
/// 3. **玻璃底下不垫任何衬底**：垫层会被系统认作「玻璃下的内容层」，backdrop 缓冲常驻有效，
///    静态画面也在维持离屏合成（无会话首页发热的主因之一）。历史上的 `dim` 垫层已删除。
/// 4. **同屏相邻玻璃必须进 `GlassGroup`（`GlassEffectContainer`）**统一采样，不要每块各自采样一遍。
/// 5. **需要展开 / 收起的玻璃传 `glassID` + `namespace`**，由系统负责 morph 形变，不自己写 scale/opacity 过渡。
/// 6. **可交互玻璃**（整块可点）传 `interactive: true`，交给 `Glass.interactive()` 出按压高光与形变；
///    玻璃上的图标按钮**不再叠第二块玻璃**（玻璃套玻璃违规），按压反馈交给系统按钮样式。
///
/// 老系统（无 Liquid Glass）退回**单层** `.ultraThinMaterial` + 一根细描边：材质由系统给，
/// 不是自绘高光，也不再叠第二层着色。
struct OrbGlassSurface<S: InsettableShape>: View {
    let shape: S
    /// 可交互玻璃：整块都可点的区域传 `true`（如粘贴胶囊、悬浮球）
    var interactive: Bool = false
    /// 参与容器 morph 的标识（配合 `namespace` 使用），如状态条 → 二级面板的展开
    var glassID: String? = nil
    var namespace: Namespace.ID? = nil

    var body: some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                liquid
            } else {
                fallback
            }
        #else
            fallback
        #endif
    }

    #if compiler(>=6.2)
        /// iOS 26 系统液态玻璃：不染色、不垫层、不描边、不投影，明暗与透明度全归系统，
        /// 跟随「设置 → 显示与亮度 → Liquid Glass → 透明 / 色调」的用户偏好。
        @available(iOS 26.0, *)
        @ViewBuilder
        private var liquid: some View {
            let base: Glass = interactive ? .regular.interactive() : .regular
            if let glassID, let namespace {
                Color.clear
                    .glassEffect(base, in: shape)
                    .glassEffectID(glassID, in: namespace)
            } else {
                Color.clear.glassEffect(base, in: shape)
            }
        }
    #endif

    /// 老系统兜底：只有一层材质 + 一根定边描边，不叠着色层、不叠高光层。
    private var fallback: some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay {
                shape.strokeBorder(Color.adaptiveStroke(normal: 0.16, high: 0.34), lineWidth: 0.8)
            }
    }
}

// ─────────────────── 玻璃的正确用法：玻璃在内容下面，内容在玻璃上面 ───────────────────

/// **所有玻璃界面都必须走这两个入口**，不要自己写 `.background { OrbGlassSurface(...) }`。
///
/// 为什么要有这一层：`Color.clear.glassEffect(...)` 单独作为 `.background` 的兄弟视图时，
/// 系统把这块玻璃当成一个独立渲染层合成，玻璃会被画到**内容之上**——文字、图标全被压在玻璃底下，
/// 看上去就是「东西沉进玻璃里，看不见了」。原来 8 处就是这么写的，全线中招。
///
/// 按苹果的标准做法，玻璃是**内容自身的背景**，要贴着内容一起提交：
/// - `.orbGlass(shape)`：内容 + 玻璃，玻璃由系统画在内容**下面**（`glassEffect` 贴到内容视图本身）；
/// - `.orbGlassBackdrop(shape)`：确实需要「玻璃铺满、内容浮在上面」时用这个显式分层版本，
///   ZStack 里玻璃在前、内容在后，层级由代码写死，不依赖系统合成顺序。
///
/// 老系统（无 Liquid Glass）两套都退回单层 `.ultraThinMaterial` + 一根细描边。
extension View {
    /// 内容自带一块玻璃底：系统把玻璃画在这段内容**下面**（推荐用法）
    @ViewBuilder
    func orbGlass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            } else {
                self.background { LegacyGlassShape(shape: shape) }
            }
        #else
            self.background { LegacyGlassShape(shape: shape) }
        #endif
    }

    /// 内容自带玻璃底，且参与容器 morph（状态条 ↔ 二级面板那样由系统做形变过渡）
    ///
    /// 老系统没有 morph，退回材质底。
    @ViewBuilder
    func orbGlassMorph<S: InsettableShape>(_ shape: S, id: String, namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.glassEffect(.regular, in: shape).glassEffectID(id, in: namespace)
            } else {
                self.background { LegacyGlassShape(shape: shape) }
            }
        #else
            self.background { LegacyGlassShape(shape: shape) }
        #endif
    }

    /// 玻璃铺底 + 内容浮在上面：显式 ZStack 分层，玻璃一定在内容之下
    @ViewBuilder
    func orbGlassBackdrop<S: InsettableShape>(_ shape: S,
                                             interactive: Bool = false,
                                             glassID: String? = nil,
                                             namespace: Namespace.ID? = nil) -> some View {
        ZStack {
            OrbGlassSurface(shape: shape, interactive: interactive, glassID: glassID, namespace: namespace)
            self
        }
    }
}

/// 老系统兜底的玻璃底：单层材质 + 一根细描边（不自绘高光、不叠着色）
private struct LegacyGlassShape<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay { shape.strokeBorder(Color.adaptiveStroke(normal: 0.16, high: 0.34), lineWidth: 0.8) }
    }
}

/// 悬浮球底：直接复用共享玻璃，球不再自己画深色实底 + 白色描边 + 0.9 半透明
///
/// 形状取 `Capsule` 而不是 `Circle`：宽高相等时胶囊画出来就是一个正圆（圆态观感不变），
/// 球延展成药丸（宽 > 高）时同一份玻璃、同一档染色自然变成两端半圆的长条，
/// 不用为药丸再写第二套渲染，也不会有两套参数漂掉的问题。
struct OrbBallSurface: View {
    var body: some View {
        // 不染色 + interactive：和首页三处、菜单卡片同一套 Dock 标准。
        // 球是整块可点的区域（点击开菜单、拖动换位），交给系统玻璃给按压高光与形变。
        OrbGlassSurface(shape: Capsule(), interactive: true)
    }
}

/// 多处玻璃的**合并容器**：iOS 26 规范要求把同屏相邻的玻璃放进 `GlassEffectContainer`，
/// 由系统合并成一批采样/合成，而不是每块玻璃各自对背景采样一遍。老系统没有这个类型，直接透传。
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) { content }
            } else {
                content
            }
        #else
            content
        #endif
    }
}

/// 圆角卡片
///
/// 只开了颜色口子（`fill` / `line`）：首页传和设备行同一套的 `Home.cardFill`（白光渐变叠在 #1C1C1C 上）+ 细描边，
/// 其它页面不传就走实色 `Theme.card`。**卡片本身不是玻璃**——按苹果规范，玻璃只给浮在内容之上的
/// 控件层（dock、工具栏、菜单、悬浮球、提示条），铺在背景上的大面积内容容器用实色，避免为「透出背景」
/// 维持一份常驻背景采样。
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    /// 卡面填充：传 `Home.cardFill` 这类渐变也行（设备行同款），不传走实色 `Theme.card`
    var fill: AnyShapeStyle?
    var line: Color = Theme.stroke
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // iOS 26 上卡片原本也是液态玻璃，但**只有首页传了 fill**；不传 fill 的管理页（如「共享本机」）
            // 底下是静态深色背景，玻璃透不出任何内容、只剩背景采样成本，大面积卡片尤其不该用。
            // 原来那块玻璃本来也被 0.55 染色压成深色，改实色后观感几乎一致。
            .background {
                if let fill {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(fill)
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(line))
    }
}

struct SectionTitle: View {
    let text: String
    var color: Color = Theme.sub
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(color).textCase(nil)
            .padding(.horizontal, 4)
    }
}

/// 状态小圆点 + 文字
struct StatusPill: View {
    let color: Color
    let text: String
    var spinning = false
    var fill: Color?
    var line: Color = Theme.stroke
    var textColor: Color = Theme.sub

    var body: some View {
        HStack(spacing: 6) {
            if spinning {
                ProgressView().controlSize(.mini).tint(color)
            } else {
                Circle().fill(color).frame(width: 7, height: 7)
                    .shadow(color: color.opacity(0.8), radius: 4)
            }
            Text(text).font(.caption.weight(.medium)).foregroundStyle(textColor).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background {
            if let fill {
                Capsule().fill(fill)
            } else {
                // 和 Card 同因：状态胶囊出现在静态深色页面上，玻璃没有可透的内容，改实色
                Capsule().fill(Theme.card)
            }
        }
        .overlay(Capsule().stroke(line))
    }
}

/// 设备图标（系统类型）
struct DeviceIcon: View {
    let os: OsKind
    var size: CGFloat = 44
    /// 首页按桌面端传：深色实底 + 细描边 + 中性灰图标；不传仍是原来的品牌渐变底
    var solid: Color?
    var lineColor: Color = Color.adaptiveStroke(normal: 0.08, high: 0.26)
    var iconTint: Color = .white

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(solid ?? Color.clear)
                .overlay {
                    if solid == nil {
                        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Theme.softGradient)
                    }
                }
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(lineColor)
            Image(systemName: os.symbol).scaledFont(size: size * 0.42, weight: .medium).foregroundStyle(iconTint)
        }
        .frame(width: size, height: size)
    }
}

/// 设备缩略图：**不再画机身**。
///
/// 原来这里是按参考稿自绘的一整套机型插画——手机的中框、灵动岛、打孔，Mac 的屏幕盖加底座，
/// Windows / Linux 的显示器加支架，屏幕里再填一张「每个系统最眼熟的那张假壁纸」。
/// 那是对系统设备的仿制：缩到列表里只有 46pt，看着也就是一团色块，还得跟着系统外观自己维护明暗。
/// 现在按 HIG 交回系统：**一台设备 = 一颗 SF Symbols 机型符号**，形状、描边、明暗都由系统给，
/// 平台差异靠符号本身表达（iPhone / iPad / Mac / PC / 通用显示器 / Apple TV）。
struct DeviceThumb: View {
    let os: OsKind
    /// 设备的原始系统串（如 `SavedDevice.hostOs`）：`ipad` / `appletv` 只有看原串才分得出来
    var hostOs: String? = nil
    var size: CGFloat = 46
    /// 系统语义色，不写死白色
    var tint: Color = Color(uiColor: .secondaryLabel)

    var body: some View {
        Image(systemName: OsKind.thumbSymbol(hostOs: hostOs ?? os.rawValue))
            .symbolRenderingMode(.hierarchical)
            .imageScale(.large)
            .font(.system(size: size * 0.72))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension OsKind {
    /// 平台 → 系统符号（首页卡片封面与设备列表缩略图都走这里）
    ///
    /// 跟 `OsKind.symbol`（`DeviceIcon` 那种 12~36pt 的行内小图标，用 `pc` / `smartphone` 的细线字形）
    /// 分开：这里要的是「一台设备」的形状，要能撑满一张卡片封面。
    /// 粗粒度按 `OsKind` 分；`ipad` / `appletv` 只有拿到原始系统串才分得出来——`OsKind.of` 把
    /// iPadOS 并进 `.ios`、分不清的都落到 `.linux`，所以先看原串再退回粗分。
    /// Android 在 SF Symbols 里没有设备符号，按约定用通用 `display` 兜底。
    static func thumbSymbol(hostOs: String?) -> String {
        let raw = (hostOs ?? "").lowercased()
        if raw.contains("ipad") { return "ipad" }
        if raw.contains("appletv") || raw.contains("tvos") || raw.contains("apple tv") { return "appletv" }
        switch of(hostOs) {
        case .ios: return "iphone"
        case .android: return "display"          // SF Symbols 无 Android 设备符号 → display 兜底
        case .mac: return "laptopcomputer"
        case .windows: return "desktopcomputer"
        case .linux: return "display"
        case .unknown: return "display"
        }
    }

    /// 没有原始系统串时的粗粒度符号
    var thumbSymbol: String { Self.thumbSymbol(hostOs: rawValue) }
}

/// 底部弹出的提示条：只报一句状态，不带任何按钮
/// （要人点一下的提示统一走 `PromptHost` 的系统 `.alert`，见 `AppModel.ask`）
struct ToastView: View {
    let toast: AppModel.Toast

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.text).font(.subheadline).foregroundStyle(.white).lineLimit(3)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        // 提示条也是一块玻璃：走共享玻璃（系统 Liquid Glass / 老系统材质兜底），
        // 不再自己叠材质 + 白描边 + 黑板阴影那三层手绘模拟
        // 玻璃走统一入口，文字在玻璃之上
        .orbGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }
}

/// 系统标签栏从屏幕底往上占多高，给浮在底部的提示条让位。
///
/// 首页是系统 `TabView`（「远程」「附近」两档）。提示条走 `overlay(alignment: .bottom)`，
/// 对齐的是屏幕底边，而 iOS 26 起标签栏是一层浮在内容之上的玻璃胶囊（搜索钮还分出去一颗独立圆钮），
/// 于是提示条直接压到标签栏身上——捏合改列数弹出的「2 列」就叠在「远程 / 附近」上面。
/// 系统不对外给这个高度，只能从 UIKit 侧量：窗口里那颗 `UITabBar` 的顶边到屏幕底，就是至少要让开的量。
enum TabBarSpace {
    /// 提示条该离屏幕底多远：首页让开标签栏再留 12pt 呼吸；远程会话里没有标签栏，用原来的 24pt
    static func bottomGap(session: Bool) -> CGFloat {
        guard !session, let height = height() else { return 24 }
        // 胶囊本体之外系统还会留一段底边距；量出来的偏小也给个下限，免得又贴上去
        return max(height, 64) + 12
    }

    /// 屏幕底到标签栏顶边的距离；量不到（不在 TabView 里、标签栏已收起）时返回 nil，调用方回退默认值
    private static func height() -> CGFloat? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first,
              let bar = tabBar(in: window), !bar.isHidden, bar.alpha > 0.01 else { return nil }
        let gap = window.bounds.maxY - bar.convert(bar.bounds, to: window).minY
        return gap > 0 ? gap : nil
    }

    private static func tabBar(in view: UIView) -> UITabBar? {
        if let bar = view as? UITabBar { return bar }
        for sub in view.subviews {
            if let bar = tabBar(in: sub) { return bar }
        }
        return nil
    }
}

/// 在任意视图上叠一个提示条（AppModel.toast），几秒后自动消失
struct ToastHost: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = app.toast {
                ToastView(toast: t)
                    // 首页要让开系统标签栏，不然提示条压在上面（见 TabBarSpace）
                    .padding(.bottom, TabBarSpace.bottomGap(session: app.session != nil))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t.id) {
                        try? await Task.sleep(for: .seconds(2.6))
                        if app.toast?.id == t.id { withAnimation { app.toast = nil } }
                    }
            }
        }
        .animation(.spring(duration: 0.35), value: app.toast)
    }
}

/// 需要人点一下的提示：系统 `.alert`（撤销删除、连接超时重试、保存文件）
struct PromptHost: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content.alert(app.prompt?.title ?? "",
                      isPresented: Binding(get: { app.prompt != nil },
                                           set: { if !$0 { app.prompt = nil } }),
                      presenting: app.prompt) { p in
            Button(p.primary) {
                let run = p.run
                app.prompt = nil
                run()
            }
            if let s = p.secondary {
                Button(s, role: .cancel) { app.prompt = nil }
            }
        } message: { p in
            if let m = p.message { Text(m) }
        }
    }
}

extension View {
    func toasts(_ app: AppModel) -> some View { modifier(ToastHost(app: app)) }
    func prompts(_ app: AppModel) -> some View { modifier(PromptHost(app: app)) }
}

/// 相对时间（“3 分钟前”）
func relativeTime(_ t: Double) -> String {
    guard t > 0 else { return "" }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    return f.localizedString(for: Date(timeIntervalSince1970: t), relativeTo: Date())
}

// ─────────────────────── 首页视觉规格（对齐桌面端） ───────────────────────

/// 首页（“远程”页 / 设备列表）的视觉规格，逐项对应桌面端 `client/src/styles.css` 的新建连接页：
/// `.newtab` 的底色与光晕、`.nt-card` 的实色卡片 + 细描边、`.code-box` 的输入格、
/// `.primary-btn` 的中性白金属主按钮、`.device-item` 的设备行、`.section-title` 的段标题。
///
/// 首页正文只用这一套中性灰白，品牌金渐变只留在应用标志这类装饰处；
/// 设置、共享本机等其它页面仍走 `Theme.*`，不受这套改动影响。
enum Home {
    // 底色：定稿截图取的纯色 #1C1C1C（不带渐变、不带光晕，三端统一）
    static let bg = Color.adaptive(dark: 0x1C1C1C, light: .systemBackground)

    // 卡面：和设备行**同一套**——white 5.5%→2% 的斜向渐变叠在 #1C1C1C 上，再配 1px 白 6% 描边。
    // 以前登录卡/控制码卡是实色 #252A36（偏蓝的独立色板），和设备行摆在一起像两块不同产品的卡。
    // 现在只有 `item` 一个来源：设备行、登录卡、控制码卡、设置卡、空态卡全都用它。
    static let item = LinearGradient(colors: [Color.white.opacity(0.055), Color.white.opacity(0.02)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    /// 卡片填充（`Card(fill:)` 直接传这个）
    static var cardFill: AnyShapeStyle { AnyShapeStyle(item) }
    static let cardLine = Color.adaptiveStroke(normal: 0.06, high: 0.20)

    // 输入槽 / 分隔线（--well / --edge / --edge-2）
    static let well = Color.black.opacity(0.42)
    static let edge2 = Color.adaptiveStroke(normal: 0.11, high: 0.26)
    static let soft = Color.white.opacity(0.05)

    // 文字层级（--text / --text-2 / --text-3）
    static let text = Color.adaptive(dark: 0xF1F0ED, light: .label)
    static let text2 = Color.adaptive(dark: 0xA2A19C, light: .secondaryLabel)
    /// 与 `Theme.faint` 同一档：原 #6B6A65 在深色面上只有 3.1:1 左右，提到 #919190 后 ≥ 4.55:1（C2）
    static let text3 = Color.adaptive(dark: 0x919190, highContrast: 0xA9A8A5, light: .tertiaryLabel)

    // 品牌色：直接取自 App 图标（深橙 #F79046 → 主橙 #F7A855 → 浅橙高光 #FFDB9E）。
    // 只用在「当前这一步操作」的地方（控制码焦点格、dock 选中项），正文仍是中性灰白
    static let brand1 = Color(hex: 0xF79046)
    static let brand2 = Color(hex: 0xF7A855)
    static let brand3 = Color(hex: 0xFFDB9E)
    /// 控制码焦点格的描边：左上深橙到右下浅橙，和图标同一道渐变
    static let focusLine = LinearGradient(colors: [brand1, brand2, brand3], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// 焦点格的底色（叠在 well 上）：很淡的品牌色，框亮但字仍压得住
    static let focusWell = LinearGradient(colors: [brand1.opacity(0.30), brand2.opacity(0.16), brand3.opacity(0.10)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing)
    /// 焦点格的柔光（描边外一圈同色扩散）
    static let focusGlow = Color(hex: 0xFBA968)

    // 状态色
    static let good = Color(hex: 0x4FB98A)
    /// 「附近」图标的绿：对齐桌面端 / 安卓端 / 网页端同一颗绿色圆底放大镜
    static let nearGreen = Color(hex: 0x34C759)
    /// 与 `Theme.warn` 同一档琥珀：品牌橙之外的状态色，不和 accent 抢（同为橙会混成一片）
    static let warn = Color(hex: 0xEFC24B)
    static let bad = Color(hex: 0xF26574)
    static let errorText = Color(hex: 0xFFA3AC)

    // 主按钮：中性白金属渐变（--brand）+ 黑字
    static let brandTop = Color(hex: 0xFAF9F6)
    static let brandBottom = Color(hex: 0xDEDCD6)
    static let brand = LinearGradient(colors: [brandTop, brandBottom], startPoint: .top, endPoint: .bottom)
    static let brandText = Color(hex: 0x0B0B0C)

    // 图标底座（.avatar：rgba(0,0,0,0.28)）
    // 原来这里还有一个灰蓝渐变 `hero`（#2C3140 → #202431）给「进行中的会话卡」用，
    // 卡面统一到 `item` 之后它已无人引用，直接删掉，不再留一块偏蓝的色板。
    static let avatarFill = Color.black.opacity(0.28)

}

// ───────────────────────────── 「附近」图标 ─────────────────────────────

/// 「附近」的统一形态：绿色圆底 + 白色左右对称无线电波（对齐安卓 / 桌面 / 网页三端同一颗图标）。
///
/// 符号是 `dot.radiowaves.left.and.right`：中间一个点、向左右各散弧，左右对称——不是 Wi-Fi
/// 那种只有一侧向上的扇形。圆底沿用各家列表图标那一档直径，放进标签栏也不抢文字。
struct NearbyGlyph: View {
    var size: CGFloat = 20

    var body: some View {
        // 左右对称的无线电波（`dot.radiowaves.left.and.right`）：中间一个点，向左右各散两道弧，
        // 不是 Wi-Fi 那种只有一侧向上的扇形
        Image(systemName: "dot.radiowaves.left.and.right")
            .scaledFont(size: size * 0.58, weight: .semibold)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Home.nearGreen))
            .accessibilityHidden(true)
    }
}

// ───────────────────────────── Dynamic Type ─────────────────────────────

/// 字号跟随系统「更大字体」缩放。
///
/// 项目里所有字号原先都写死成 `.font(.system(size: X))` 的绝对值，系统设置里调大字号对界面
/// 完全无效（HIG — Typography：文本必须使用 Dynamic Type 语义样式）。这里用
/// `@ScaledMetric(relativeTo:)` 把 pt 换算成随档位增长的尺寸：**默认档位下与原值逐点一致**
/// （视觉零变化），只有用户真的调大字号时才按比例放大。
///
/// 为什么不用 `.font(.body)` 这类语义样式直接替换：`<Capsule>` 里的品牌字、药丸数字、
/// 自绘标签栏的 10pt 小标都需要「原来的那个字号」，换成语义样式等于重排整套视觉。
/// `@ScaledMetric` 保留原尺寸与全部字重 / design / 等宽数字属性，只把「不随字号变化」补上。
private struct ScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design
    private let monoDigits: Bool

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, monoDigits: Bool,
         relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
        self.monoDigits = monoDigits
    }

    func body(content: Content) -> some View {
        content.font(Self.font(size: size, weight: weight, design: design, monoDigits: monoDigits))
    }

    /// 同一套字体工厂也给 UIKit 侧（浮球药丸的富文本）用，两边量宽度才能一致
    static func font(size: CGFloat, weight: Font.Weight, design: Font.Design, monoDigits: Bool) -> Font {
        let f = Font.system(size: size, weight: weight, design: design)
        return monoDigits ? f.monospacedDigit() : f
    }
}

extension View {
    /// `.font(.system(size:weight:design:))` 的可缩放版；默认档位下与原来逐点一致
    func scaledFont(size: CGFloat,
                    weight: Font.Weight = .regular,
                    design: Font.Design = .default,
                    monospacedDigit: Bool = false,
                    relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design,
                                  monoDigits: monospacedDigit, relativeTo: style))
    }
}

// ───────────────────────────── 滚动边缘（系统原生） ─────────────────────────────

extension View {
    /// 顶边滚动效果：iOS 26 起用系统的 `scrollEdgeEffectStyle(.soft, for: .top)`，
    /// 内容滚到导航栏底下时由系统自己做柔化边缘（照片 App 同款），不再手写渐变遮罩。
    /// iOS 26 之前的系统没有这个 API，退回原样（`ScrollView` 仍会做默认的安全区裁剪），
    /// 保证 iOS 17 目标下不会报 availability 错误。
    @ViewBuilder
    func nativeTopScrollEdge() -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }
}
