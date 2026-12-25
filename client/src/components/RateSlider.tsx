import { useRef, useState, type CSSProperties, type PointerEvent as ReactPointerEvent } from "react";
import { useT } from "../lib/i18n";
import { PRESETS, RATE_MAX_KBPS, RATE_MIN_KBPS } from "../lib/presets";

/**
 * 码率滑轨：长得和「编码格式」那排分段按钮一模一样，但里面只有一颗能拖的大按钮。
 *
 * 观感：容器沿用 .segmented 的那块槽（同样的高度、同样的 11px 大圆角、--well 底、3px 内边距），
 * 槽里只画一颗高亮圆角按钮（大圆角矩形、高度吃满内高），按钮里写着当前选中的档位名；
 * 其余档位名字仍按各自的位置排在槽里、用 --text-3，被按钮盖住的那一档就藏起来免得起重影。
 * 不再有「拖过的一段填满」的实心条，也没有细轨 + 小圆点——那两种一眼都读成进度条而不是滑块。
 *
 * 交互：
 * * 点——点哪一段就落到哪一档（分界取相邻两档码率的中点，见下面 ZONES），按钮滑过去并生效。
 *   不能靠「离档位 150 kbps 以内吸附」来实现点选：150 kbps 在屏上不到 2px，手根本点不准；
 * * 拖——按住按钮横向挪过 3px 就换成跟手，按钮跟着手指平移、值随之连续变化（step 100 kbps）；
 *   松手时离哪一档不到 9px 就落回那一档（见 SNAP_PX），再交给 presets 的 rateToSettings / snapPreset
 *   把分辨率上限一起换掉，没落档就停在自由值上、只改码率。
 *
 * 原生 range 只留键盘与无障碍（整条透明、不接指针），指针全交给外层的 onPointerDown / Move / Up。
 * 按钮宽度 54px（.rate-slider 的 --pill-w）：位置按「左右各让半颗按钮」换算，档位名字、按钮共用这一套，
 * 所以名字的中心永远等于按钮的中心；换算用的宽度/内边距是运行时从 DOM 上读的（见 ratioAt），
 * 真在 CSS 里改了 --pill-w / --pad 也不会错位。
 *
 * 画质面板里那条、设置里「连接默认 → 画质」那条，用的都是这一个：三端同一套行为。
 */

/** 按下后横向挪过这么多像素就算「拖」，否则算「点」 */
const DRAG_SLOP = 3;
/** 松手时离某档不到这么远（屏幕上）就落回那一档：比 1/6 颗按钮略窄，手指停偏一点也能落档 */
const SNAP_PX = 9;

const clamp01 = (v: number) => Math.min(Math.max(v, 0), 1);
/** 码率 → 槽里的位置（0–1） */
const ratioOf = (kbps: number) => clamp01((kbps - RATE_MIN_KBPS) / (RATE_MAX_KBPS - RATE_MIN_KBPS));
/** 槽里的位置（0–1）→ 码率 */
const kbpsOf = (ratio: number) => RATE_MIN_KBPS + ratio * (RATE_MAX_KBPS - RATE_MIN_KBPS);

/**
 * 每一档管的那一段：分界取相邻两档码率的中点，首尾就是槽的两端。
 * 所以「点这一段」= 选这一档，和名字写在段里、按钮盖住这一段的观感是一致的。
 */
const ZONES = PRESETS.map((preset, i) => {
  const kbps = preset.settings.bitrateKbps;
  const prev = PRESETS[i - 1]?.settings.bitrateKbps;
  const next = PRESETS[i + 1]?.settings.bitrateKbps;
  return {
    preset,
    lo: prev === undefined ? RATE_MIN_KBPS : (prev + kbps) / 2,
    hi: next === undefined ? RATE_MAX_KBPS : (kbps + next) / 2,
  };
});

/** 这个码率落在哪一段（最后一段兜底：位置算出 30 Mbps 或以上时也不会找不到） */
const zoneAt = (kbps: number) => ZONES.find((z) => kbps < z.hi) ?? ZONES[ZONES.length - 1];

export function RateSlider({
  value,
  onChange,
  ariaLabel,
  title,
}: {
  /** 槽里的位置（kbps，见 kbpsToSlider）：0.5–30 Mbps，30 Mbps 就是最右端的「无限制」 */
  value: number;
  /** 点选给的是那一档的码率，拖动给的是槽里的连续位置（都还没换算成发出去的码率） */
  onChange: (slider: number) => void;
  ariaLabel: string;
  title?: string;
}) {
  const t = useT();
  const track = useRef<HTMLDivElement>(null);
  const pill = useRef<HTMLSpanElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const drag = useRef<{ id: number; x: number; moved: boolean } | null>(null);
  // 跟手拖动时关掉按钮的过渡，否则按钮会慢半拍地追手指
  const [following, setFollowing] = useState(false);
  // 按钮里写着「当前这一段是哪一档」：拖动途中的连续值也落在一档里，名字才一直有得写
  const zone = zoneAt(value);

  /**
   * 指针的横坐标 → 槽里的位置（0–1）。
   * 按钮左右各让出半个身位（贴住槽的内沿），所以行程 = 槽宽 − 两边内边距 − 一颗按钮宽；
   * 内边距与按钮宽都从 DOM 上现读，CSS 里改了尺寸这里自动跟上，不用两处对数字。
   */
  const ratioAt = (clientX: number) => {
    const el = track.current;
    if (!el) return 0;
    const cs = getComputedStyle(el);
    const pad = parseFloat(cs.paddingLeft) || 0;
    // 绝对定位的按钮是相对 padding box 摆的（它的 100% 就是 padding box 宽），
    // 所以这里也拿 clientWidth（含内边距、不含描边），再补回描边宽度换算成屏幕坐标
    const border = parseFloat(cs.borderLeftWidth) || 0;
    const pillW = pill.current?.getBoundingClientRect().width ?? 0;
    const travel = Math.max(el.clientWidth - pad * 2 - pillW, 1);
    return clamp01((clientX - el.getBoundingClientRect().left - border - pad - pillW / 2) / travel);
  };

  const onDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (e.pointerType === "mouse" && e.button !== 0) return;
    drag.current = { id: e.pointerId, x: e.clientX, moved: false };
    try {
      e.currentTarget.setPointerCapture(e.pointerId);
    } catch {
      // 指针已经抬起（极快的点击）：照旧落到档位上，别因为捕获失败把这一下吞掉
    }
    // range 不接指针了，焦点得手动给它，键盘（方向键 / Home / End）才还能调
    input.current?.focus();
    onChange(zoneAt(kbpsOf(ratioAt(e.clientX))).preset.settings.bitrateKbps);
  };

  const onMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    if (!d.moved && Math.abs(e.clientX - d.x) < DRAG_SLOP) return;
    if (!d.moved) {
      d.moved = true;
      setFollowing(true);
    }
    onChange(kbpsOf(ratioAt(e.clientX)));
  };

  const onUp = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    drag.current = null;
    // 松手时看一眼离哪一档最近：屏幕上差不到一颗按钮的 1/6 就落回那一档（点与拖最后都落到档上）
    if (d.moved) {
      const el = track.current;
      if (el) {
        const cs = getComputedStyle(el);
        const pad = parseFloat(cs.paddingLeft) || 0;
        const pillW = pill.current?.getBoundingClientRect().width ?? 0;
        const travel = Math.max(el.clientWidth - pad * 2 - pillW, 1);
        const ratio = ratioAt(e.clientX);
        let best: { kbps: number; d: number } | null = null;
        for (const p of PRESETS) {
          const kbps = p.settings.bitrateKbps;
          const dist = Math.abs(ratioOf(kbps) - ratio) * travel;
          if (dist <= SNAP_PX && (best === null || dist < best.d)) best = { kbps, d: dist };
        }
        if (best) onChange(best.kbps);
      }
    }
    setFollowing(false);
    if (e.currentTarget.hasPointerCapture(e.pointerId)) e.currentTarget.releasePointerCapture(e.pointerId);
  };

  return (
    <div
      className={`rate-slider${following ? " following" : ""}`}
      ref={track}
      title={title}
      onPointerDown={onDown}
      onPointerMove={onMove}
      onPointerUp={onUp}
      onPointerCancel={onUp}
    >
      {/* 唯一的那颗大按钮：圆角矩形、吃满内高，写着当前这一档的名字，位置跟着值走 */}
      <span
        className="rate-slider-pill"
        ref={pill}
        style={{ "--p": ratioOf(value) } as CSSProperties}
        aria-hidden="true"
      >
        {t(`preset.${zone.preset.id}`)}
      </span>
      {/* 其余档位名字：按各自的位置排在槽里，被按钮盖住的那一档藏起来（名字已经在按钮里了） */}
      {ZONES.map((z) => (
        <span
          key={z.preset.id}
          className={`rate-stop${z.preset.id === zone.preset.id ? " covered" : ""}`}
          style={{ "--p": ratioOf(z.preset.settings.bitrateKbps) } as CSSProperties}
          aria-hidden="true"
        >
          {t(`preset.${z.preset.id}`)}
        </span>
      ))}
      <input
        ref={input}
        type="range"
        min={RATE_MIN_KBPS}
        max={RATE_MAX_KBPS}
        step={100}
        value={value}
        title={title}
        aria-label={ariaLabel}
        aria-valuetext={t(`preset.${zone.preset.id}`)}
        onChange={(e) => onChange(Number(e.target.value))}
      />
    </div>
  );
}
