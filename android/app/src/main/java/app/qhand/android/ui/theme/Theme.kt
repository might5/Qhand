package app.qhand.android.ui.theme

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 品牌色：取自 App 图标（浅米色底板 + 金色圆环），三端共用同一道金色渐变 */
object Brand {
    /** 深金（琥珀）→ 主金 → 浅金高光，与 `assets/icon.png` 的金环同一族 */
    val c1 = Color(0xFFD99A2B)
    val c2 = Color(0xFFF2C63A)
    val c3 = Color(0xFFFBE89F)
    /** 强调色：深色面上正文级对比 9.15:1（bg）/ 8.44:1（card），比主金稳一档 */
    val accent = Color(0xFFE5B845)
    val good = Color(0xFF35D49A)
    /** 状态色提橙：品牌色转金之后，warn 必须与 accent 拉开距离，否则"忙碌/提醒"和"强调"混成一片 */
    val warn = Color(0xFFF0923C)
    val bad = Color(0xFFFF5D6C)
    val gradient = Brush.linearGradient(listOf(c1, c2, c3))
}

/**
 * 首页（远程）跟桌面端控制台（`client/src/components/ConnectView.tsx` + `styles.css` 的 `.newtab` /
 * `.nt-card` / `.code-box` / `.primary-btn` / `.device-item`）一致的中性配色：
 * 深蓝灰底、实色卡片 + 1px 细描边、配色收敛为中性灰白（品牌金只留在应用标志这类装饰处）、中性白金属主按钮。
 */
object Home {
    /** 定稿截图取的纯色底 #1C1C1C（不带渐变、不带光晕，三端统一）。全 App 唯一的地色 */
    val bg = Color(0xFF1C1C1C)
    /** 卡片实底：中性灰，比 bg 亮一档（原来是偏蓝的 #252A36，和首页底色摆在一起是两块色板） */
    val card = Color(0xFF232323)
    /** 弹层实底：再亮一档，盖在卡片上也分得出层次 */
    val pop = Color(0xFF262626)
    /** .hero-icon 的灰白光渐变（原来是灰蓝 #2C3140→#202431） */
    val heroTop = Color(0xFF2E2E2E)
    val heroBottom = Color(0xFF202020)
    val text = Color(0xFFF1F0ED)
    val text2 = Color(0xFFA2A19C)
    val text3 = Color(0xFF6B6A65)
    /** 细描边：rgba(255,255,255,0.07) / 0.11 / 0.18 */
    val edge = Color(0x12FFFFFF)
    val edge2 = Color(0x1CFFFFFF)
    val edge3 = Color(0x2EFFFFFF)
    /** 浅玻璃：--glass-2 / --glass-3 */
    val soft = Color(0x0DFFFFFF)
    val softer = Color(0x08FFFFFF)
    /** 输入槽 --well */
    val well = Color(0x6B000000)
    /** 唯一保留的彩色：金色描边 --accent（与品牌金环同一族），以及状态色 */
    val accent = Color(0xFFE5B845)
    val good = Color(0xFF4FB98A)
    /** 「附近」图标专用的绿：三端统一（iOS `Home.nearGreen`、桌面端 `--near-green` 同一值） */
    val nearGreen = Color(0xFF34C759)
    /** 与 `Brand.warn` 同一档橙：品牌金之外的状态色，不和 accent 抢 */
    val warn = Color(0xFFF0923C)
    val bad = Color(0xFFF26574)
    val errorText = Color(0xFFFFA3AC)
    /** 主按钮的中性白金属（--brand-1 → --brand-2）与按钮上的深色文字 */
    val brand1 = Color(0xFFFAF9F6)
    val brand2 = Color(0xFFDEDCD6)
    val brandText = Color(0xFF0B0B0C)
    /** .hero-icon 的灰蓝渐变 */
    val heroBrush = Brush.linearGradient(listOf(heroTop, heroBottom))
    val brandBrush = Brush.linearGradient(listOf(brand1, brand2))
    /** .device-item / .nt-card 的浅玻璃底：左上到右下的白光（5.5% → 2% 叠在 bg 上） */
    val itemBrush = Brush.linearGradient(listOf(Color(0x0EFFFFFF), Color(0x05FFFFFF)))
    /** 卡片统一用这一套底面（登录卡、控制码卡、设备行、进行中会话卡都是它） */
    val cardBrush = itemBrush
    /** 顶部那道极淡的中性白光（桌面端 .newtab 的径向光，这里用纵向渐近似） */
    val topGlow = Brush.verticalGradient(listOf(Color(0x0BFFFFFF), Color(0x00FFFFFF)))

    // ── 品牌三色：#D99A2B → #F2C63A → #FBE89F，与 iOS / 桌面端 / 网页登录页共用同一道金色渐变 ──
    val brandGold1 = Color(0xFFD99A2B)
    val brandGold2 = Color(0xFFF2C63A)
    val brandGold3 = Color(0xFFFBE89F)
    /** 控制码焦点格的描边（左上深金 → 右中主金 → 右下浅金） */
    val focusLine = Brush.linearGradient(listOf(brandGold1, brandGold2, brandGold3))
    /** 焦点格的淡渐变底（叠在 well 上，框亮但字仍压得住） */
    val focusWell = Brush.linearGradient(
        listOf(brandGold1.copy(alpha = 0.30f), brandGold2.copy(alpha = 0.16f), brandGold3.copy(alpha = 0.10f)),
    )

    // ── 设备缩略图的「屏幕上那张壁纸」：每个系统挑最眼熟的一张 ──
    /** macOS：紫罗兰 → 品红 */
    val wallpaperMac = Brush.linearGradient(listOf(Color(0xFF2B1D5E), Color(0xFF6C4BD8), Color(0xFFC387FF)))
    /** Windows 11：深蓝底 + 中央蓝色 bloom */
    val wallpaperWindows = Brush.linearGradient(listOf(Color(0xFF0A2148), Color(0xFF1467D8), Color(0xFF51B4FF)))
    /** Linux（Ubuntu）：茄紫 → 橙 */
    val wallpaperLinux = Brush.linearGradient(listOf(Color(0xFF2A0A16), Color(0xFFA6361F), Color(0xFFF0863A)))
    /** iOS：紫 → 蓝青 */
    val wallpaperIOS = Brush.linearGradient(listOf(Color(0xFF2A1B5C), Color(0xFF8B5CF6), Color(0xFF5AC8FA)))
    /** Android：Material You 的青绿 */
    val wallpaperAndroid = Brush.linearGradient(listOf(Color(0xFF0E2A2A), Color(0xFF2C8C7A), Color(0xFFA7E8C8)))
    /** 系统不明：中性灰蓝，不假装是某个系统 */
    val wallpaperGeneric = Brush.linearGradient(listOf(Color(0xFF2C3140), Color(0xFF555F75)))
    /** 机身中框（手机 / 笔记本盖 / 显示器盖） */
    val bezelPhoneIOS = Color(0xFF101218)
    val bezelPhoneAndroid = Color(0xFF14161C)
    val bezelLaptop = Color(0xFF191C23)
    val bezelMonitor = Color(0xFF16191F)
    val laptopBase = Brush.verticalGradient(listOf(Color(0xFF515A6B), Color(0xFF2B303B)))
}

/* 深色配色：整套面全部收成中性灰（同一套 #1C1C1C 底 + 白光/明暗分层）。
 * 原来这一串是 #0B0D14 / #151925 / #1B1F2D / #232838 的偏蓝色板，
 * 菜单、对话框、二级页各自发蓝，和首页对不上。文字色也从冷白换成暖白。 */
private val Dark = darkColorScheme(
    primary = Brand.accent,
    onPrimary = Color(0xFF0B0B0C),
    primaryContainer = Color(0xFF2A2A2A),
    onPrimaryContainer = Color(0xFFF1F0ED),
    secondary = Brand.c3,
    onSecondary = Color(0xFF231A05),
    secondaryContainer = Color(0xFF2E2A22),
    onSecondaryContainer = Color(0xFFE8DCC4),
    background = Color(0xFF1C1C1C),
    onBackground = Color(0xFFF1F0ED),
    surface = Color(0xFF1C1C1C),
    onSurface = Color(0xFFF1F0ED),
    surfaceVariant = Color(0xFF232323),
    onSurfaceVariant = Color(0xFFA2A19C),
    surfaceContainerLowest = Color(0xFF141414),
    surfaceContainerLow = Color(0xFF1C1C1C),
    surfaceContainer = Color(0xFF202020),
    surfaceContainerHigh = Color(0xFF262626),
    surfaceContainerHighest = Color(0xFF2C2C2C),
    outline = Color(0xFF3A3A3A),
    outlineVariant = Color(0xFF262626),
    error = Brand.bad,
    onError = Color.White,
    errorContainer = Color(0xFF4A1A22),
    onErrorContainer = Color(0xFFFFDADC),
)

/* 浅色配色：跟随新品牌金改为暖白 + 深金强调（原来是蓝白 + 蓝紫 primary）。
 * 深色才是本产品的品牌外观（首页与各页都锁深色），浅色只做系统跟随时的兜底，
 * 但既然是兜底就得同样属于金色这一族，不能留一套蓝白色板。 */
private val Light = lightColorScheme(
    primary = Color(0xFF8A5F00),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFF7E7BC),
    onPrimaryContainer = Color(0xFF2A1D00),
    secondary = Color(0xFF7A5400),
    secondaryContainer = Color(0xFFF5E3B8),
    onSecondaryContainer = Color(0xFF2A1D00),
    background = Color(0xFFF7F6F2),
    onBackground = Color(0xFF1C1A17),
    surface = Color(0xFFF7F6F2),
    onSurface = Color(0xFF1C1A17),
    surfaceVariant = Color(0xFFE9E6DE),
    onSurfaceVariant = Color(0xFF55524B),
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFF2F1EC),
    surfaceContainer = Color(0xFFEDEBE5),
    surfaceContainerHigh = Color(0xFFE7E5DE),
    surfaceContainerHighest = Color(0xFFE1DED7),
    outline = Color(0xFF7A7568),
    outlineVariant = Color(0xFFCFCAC0),
    error = Color(0xFFD32F45),
)

val Mono = FontFamily.Monospace

@Composable
fun QhandTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val base = Typography()
    MaterialTheme(
        colorScheme = if (dark) Dark else Light,
        typography = base.copy(
            headlineMedium = base.headlineMedium.copy(fontWeight = FontWeight.SemiBold),
            titleLarge = base.titleLarge.copy(fontWeight = FontWeight.SemiBold),
        ),
        content = content,
    )
}

/**
 * 首页（远程）专用的配色覆盖：把 M3 的 colorScheme 换成桌面端控制台那一套（底色 #1C1C1C、
 * 卡片 #232323、三级文字、金色强调、中性白主按钮），排版与控件形态一律不动。
 * 全 App 统一这一套中性灰，不再有偏蓝的独立色板。
 *
 * 只在「远程」页包一层，其它页面的配色保持原样。
 */
@Composable
fun HomePalette(content: @Composable () -> Unit) {
    val base = MaterialTheme.colorScheme
    MaterialTheme(
        colorScheme = base.copy(
            primary = Home.accent,
            onPrimary = Home.brandText,
            primaryContainer = Home.card,
            onPrimaryContainer = Home.text,
            background = Home.bg,
            onBackground = Home.text,
            surface = Home.bg,
            onSurface = Home.text,
            surfaceVariant = Home.card,
            onSurfaceVariant = Home.text2,
            surfaceContainerLowest = Home.bg,
            surfaceContainerLow = Home.card,
            surfaceContainer = Home.card,
            // 菜单 / 对话框 / 二级面板再亮一档：同一套灰，靠明暗分层，不用另一块色板
            surfaceContainerHigh = Home.pop,
            surfaceContainerHighest = Home.well,
            outline = Home.edge2,
            outlineVariant = Home.edge,
            error = Home.bad,
            onError = Home.brandText,
            errorContainer = Home.bad.copy(alpha = 0.09f),
            onErrorContainer = Home.errorText,
        ),
        content = content,
    )
}

/** 大号的控制码数字 */
val CodeStyle = TextStyle(fontFamily = Mono, fontWeight = FontWeight.SemiBold, fontSize = 40.sp, letterSpacing = 2.sp)

/**
 * 全平台统一的「附近」图标：绿色圆底 + 白色放大镜。
 * 与 iOS 的 `NearbyGlyph`、桌面端 `.nt-near-glyph` 同一形状同一绿色，
 * 手机端「附近」胶囊、TV 端「附近」页签、附近列表标题都换用它，不再用设备图标凑。
 */
@Composable
fun NearbyGlyph(size: Dp = 18.dp) {
    Box(
        Modifier.size(size).clip(CircleShape).background(Home.nearGreen),
        contentAlignment = Alignment.Center,
    ) {
        // 左右对称的无线电波：中间一个点、向左右各散两道弧（对应 iOS 的
        // `dot.radiowaves.left.and.right`）。自己画，不去押图标库里有没有这颗
        Canvas(Modifier.size(size * 0.72f)) {
            val c = center
            val r = this.size.minDimension / 2f
            drawCircle(Color.White, radius = r * 0.13f, center = c)
            val stroke = Stroke(width = r * 0.17f, cap = StrokeCap.Round)
            listOf(0.45f, 0.82f).forEach { k ->
                val rr = r * k
                drawArc(
                    color = Color.White,
                    startAngle = 128f, sweepAngle = 104f, useCenter = false,
                    topLeft = Offset(c.x - rr, c.y - rr),
                    size = androidx.compose.ui.geometry.Size(rr * 2, rr * 2),
                    style = stroke,
                )
                drawArc(
                    color = Color.White,
                    startAngle = 308f, sweepAngle = 104f, useCenter = false,
                    topLeft = Offset(c.x - rr, c.y - rr),
                    size = androidx.compose.ui.geometry.Size(rr * 2, rr * 2),
                    style = stroke,
                )
            }
        }
    }
}
