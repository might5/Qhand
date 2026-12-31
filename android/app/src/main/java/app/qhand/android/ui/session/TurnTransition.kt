package app.qhand.android.ui.session

import android.os.Build
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.ui.unit.dp

/**
 * 转屏 / 换屏过场的参数，三端同一套（手机看着一样，电视换屏、桌面端 resize 也是这个观感）：
 *
 * * iOS：`ios/Qhand/Session/SessionController.swift` 里的 `TurnMotion`
 * * Android：本文件（[PhoneSession]、[TvSession] 共用）
 * * 桌面端：`client/src/styles.css` 里的 `--turn-*`
 *
 * 收场一律不按固定时长：等被控端按新尺寸重建了画面、**新尺寸下的第一帧真的显示出来**、
 * 尺寸再稳住 [TURN_SETTLE_MS] 才算切换完成，然后由模糊转清晰渐隐。
 */

/** 进场：一下糊住，用时短、曲线前段陡 */
internal const val TURN_IN_MS = 260

/** 收场：由模糊转清晰。原来是 520ms，真机上观感是「人都看清了还在糊」，压到 300ms（iOS 同口径） */
internal const val TURN_OUT_MS = 300

/** 过场期间探「新尺寸的帧到了没有」的间隔 */
internal const val TURN_POLL_MS = 60L

/**
 * 新画面「静下来」这么久才算切换完成：这段时间里尺寸没再变、也没有新帧上来。
 *
 * 只看「尺寸不再变」。原来还额外要求这段时间里没有新帧上来——对方画面一直在动（视频、动画、
 * 光标闪）时那个条件永远不成立，过场只能一路吃到兜底才散；而「新尺寸的画面真到了」这条
 * 已经由 `framesShown` 往上涨单独保证了（见 [PhoneSession] 的转屏过场）
 */
internal const val TURN_SETTLE_MS = 200L

/** 超过这么久还没轮到新画面，文案换成「还在适配」 */
internal const val TURN_LINGER_MS = 1600L

/** 连接场景的兜底：这时候底下没画面，等被控端建屏是应该的 */
internal const val TURN_GIVE_UP_MS = 8000L

/**
 * 转屏 / 重建画面的兜底：本机已经把画面按新方向摆好了，被控端那边不重建
 * （自适应分辨率关着、老被控端不认 viewport、对方卡住）时，不该让用户对着模糊干等 8 秒。
 * iOS 见 `SessionController.TurnMotion.turnGiveUp`，两边同一个数
 */
internal const val TURN_TURN_GIVE_UP_MS = 900L

/**
 * 连接放弃的时限：从连上（握手完成）算起，等这么久还没等到第一帧就**停掉这次连接**，
 * 只提示一次并给重试入口（见 `SessionStatus` 的 timedOut）。
 *
 * 三端同一档（iOS 见 `AppModel.connectTimeout`、桌面端见 `CONNECT_GIVE_UP_MS`）。
 * 以前用的是 [TURN_GIVE_UP_MS] 那一档 8 秒，且只是"把盖着的那层撤掉"：撤掉之后底下是黑屏，
 * 既不说明也不停连接，用户只能干等。20 秒比被控端建屏、唤醒显示器、解锁后恢复采集这些
 * 最慢的正常路径都长，不会在"其实快好了"的时候误判
 */
internal const val CONNECT_GIVE_UP_MS = 20_000L

/** 画面糊到什么程度 */
internal val TURN_BLUR = 26.dp

/** 进场的缓动：陡起、柔和收（对应 iOS 的 (0.22, 0.61, 0.36, 1)） */
internal val TURN_IN_CURVE = CubicBezierEasing(0.22f, 0.61f, 0.36f, 1f)

/** 收场的缓动：easeOutQuint，尾巴拖得长，模糊慢慢散开（对应 iOS 的 (0.16, 1, 0.30, 1)） */
internal val TURN_OUT_CURVE = CubicBezierEasing(0.16f, 1f, 0.30f, 1f)

/**
 * 本机能不能做实时模糊：`Modifier.blur` 底下是 RenderEffect，只有 Android 12（API 31）起才有效。
 * 更老的机器上它是个空操作，画面一点都不会糊。
 */
internal fun canBlurLive(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S

/**
 * 过场时压暗的深度。
 *
 * 能实时模糊时只用 [TURN_DIM_BLURRED]：细节交给模糊遮住，画面还留一点层次，看着不闷；
 * 不能模糊时压到 [TURN_DIM_SOLID]：切换没成功之前，旧画面一个像素的细节都不该让人看见，
 * 哪怕代价是整块发黑，也不能拿旧画面凑数。
 */
internal fun turnDimTarget(liveBlur: Boolean): Float = if (liveBlur) TURN_DIM_BLURRED else TURN_DIM_SOLID

/** 有实时模糊时压暗的深度 */
internal const val TURN_DIM_BLURRED = 0.55f

/** 没有实时模糊（API < 31）时压暗的深度：替模糊挡住旧画面 */
internal const val TURN_DIM_SOLID = 0.92f
