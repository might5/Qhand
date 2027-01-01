import type { Codec, QualitySettings } from "./api";
import { t } from "./i18n";

export type PresetId = "saver" | "balanced" | "smooth" | "hd" | "native" | "unlimited";

export interface Preset {
  id: PresetId;
  settings: Omit<QualitySettings, "codec" | "fps">;
}

/**
 * 帧率档位：只有 60 / 90 / 120 三档，和虚拟显示器的刷新率一一对应（见「连接默认」里的帧率行）。
 * 控制端提的这个值同时决定被控端采集的节拍与虚拟屏的刷新率 —— 三处必须是同一套档位。
 */
export const FPS_LEVELS = [30, 60, 90, 120] as const;

/** 默认帧率：取最高档，屏幕带不动时由被控端吸附到它能跑的那一档 */
export const FPS = 120;

/**
 * 码率滑块（画质面板与「连接默认」共用，三端同一套行为）：
 * 量程 0.5–30 Mbps 连续可调，最右端（30）再往上就是「无限制」；六档是滑轨上的六个档位，
 * 拖到档位附近（±0.15 Mbps）就吸过去，吸到哪档就跟着用哪档的分辨率上限，自由值只改码率不动分辨率。
 */
export const RATE_MIN_KBPS = 500;
/** 滑块最右端：到这就是「无限制」 */
export const RATE_MAX_KBPS = 30000;
/** 「无限制」真正发给被控端的码率：协议 clamp 的上限（100 Mbps），编码器按网络能跑多高就跑多高 */
export const RATE_UNLIMITED_KBPS = 100_000;
/** 吸附容忍（kbps）：离档位 0.15 Mbps 以内就当选中了这一档 */
export const RATE_SNAP_TOLERANCE_KBPS = 150;

/**
 * 预设：从省流到无限制。码率是上限，画面静止时几乎不占带宽。名称与说明见 i18n.ts 的 preset.*
 *
 * 最后两档都是原始分辨率（maxShort 0），区别只在码率封不封顶：
 * 「原画」封在 24 Mbps（局域网里也够稳，不会把对端上行打满），「无限制」把封顶交给编码器自己。
 * 两档都排在滑轨末端，所以「无限制」永远是最后一档（见下面 isUnlimitedRate / snapPreset 的「最后一档」写法）。
 */
export const PRESETS: Preset[] = [
  { id: "saver", settings: { bitrateKbps: 1200, maxShort: 720, adaptive: true } },
  { id: "balanced", settings: { bitrateKbps: 4000, maxShort: 1080, adaptive: true } },
  { id: "smooth", settings: { bitrateKbps: 8000, maxShort: 1080, adaptive: true } },
  { id: "hd", settings: { bitrateKbps: 16000, maxShort: 1440, adaptive: true } },
  { id: "native", settings: { bitrateKbps: 24000, maxShort: 0, adaptive: true } },
  { id: "unlimited", settings: { bitrateKbps: RATE_MAX_KBPS, maxShort: 0, adaptive: true } },
];

export const DEFAULT_PRESET: PresetId = "balanced";

/** 滑轨上的六个档位：六档的码率，最后一个（30 Mbps）就是「无限制」 */
export const RATE_SNAPS: readonly number[] = PRESETS.map((p) => p.settings.bitrateKbps);

/** 无限制：滑到最右端，或者当前值已经是发出去的无上限码率 */
export const isUnlimitedRate = (kbps: number) => kbps >= RATE_MAX_KBPS;

const clampRate = (v: number) => Math.min(Math.max(v, RATE_MIN_KBPS), RATE_MAX_KBPS);

/** 滑块位置 → 码率（按 100 kbps 取整；到顶给无上限那个值） */
export function sliderToKbps(v: number): number {
  const c = clampRate(Number.isFinite(v) ? v : RATE_MIN_KBPS);
  return c >= RATE_MAX_KBPS ? RATE_UNLIMITED_KBPS : Math.round(c / 100) * 100;
}

/** 码率 → 滑块位置（无限制落在最右端） */
export const kbpsToSlider = (kbps: number): number =>
  isUnlimitedRate(kbps) ? RATE_MAX_KBPS : clampRate(kbps);

/** 这个码率贴着哪个档位（含无限制那一档）；自由值返回 null */
export function snapPreset(kbps: number): Preset | null {
  if (isUnlimitedRate(kbps)) return PRESETS[PRESETS.length - 1];
  return PRESETS.find((p) => Math.abs(p.settings.bitrateKbps - kbps) <= RATE_SNAP_TOLERANCE_KBPS) ?? null;
}

/**
 * 拖动滑块 → 新的画质设置：吸到档位就连分辨率上限一起换（一档 = 一套参数），
 * 停在自由值上只改码率，分辨率保持不动。帧率与编码格式一概不动。
 */
export function rateToSettings(v: number, cur: QualitySettings): QualitySettings {
  const p = snapPreset(sliderToKbps(v));
  if (p) {
    // 吸上档位：码率取档位的值（最后一档发无上限），分辨率跟着这一档走
    const last = p === PRESETS[PRESETS.length - 1];
    return { ...cur, bitrateKbps: last ? RATE_UNLIMITED_KBPS : p.settings.bitrateKbps, maxShort: p.settings.maxShort };
  }
  return { ...cur, bitrateKbps: sliderToKbps(v) };
}

/** 某一档对应的码率 kbps（最后一档是无上限） */
export function presetKbps(id: PresetId): number {
  const p = PRESETS.find((p) => p.id === id) ?? PRESETS[1];
  return p === PRESETS[PRESETS.length - 1] ? RATE_UNLIMITED_KBPS : p.settings.bitrateKbps;
}

/** 码率怎么显示：一位小数，无限制就写「无限制」 */
export function rateLabel(kbps: number): string {
  if (isUnlimitedRate(kbps)) return t("quality.unlimited");
  const mbps = kbps / 1000;
  return `${mbps.toFixed(mbps < 10 ? 1 : 0)} Mbps`;
}

export const presetName = (id: PresetId) => t(`preset.${id}`);
export const presetDesc = (id: PresetId) => t(`preset.${id}.desc`);
export const codecHint = (c: Codec) => t(`codec.hint.${c}`);

/**
 * 按预设 + 编码格式 + 帧率拼一份完整设置。
 *
 * 帧率是可选的第三参：不传就按默认档（FPS = 120）。调用方务必把用户选的那一档传进来，
 * 否则切一次预设就把帧率打回默认了（见 QualityPanel / ConnGroup）。
 */
export function presetSettings(id: PresetId, codec: Codec, fps: number = FPS): QualitySettings {
  const p = PRESETS.find((p) => p.id === id) ?? PRESETS[1];
  // 最后一档（原画）的码率不封顶：协议那边按 clamp 上限（100 Mbps）走，编码器能跑多高就跑多高
  const bitrateKbps = p === PRESETS[PRESETS.length - 1] ? RATE_UNLIMITED_KBPS : p.settings.bitrateKbps;
  return { ...p.settings, bitrateKbps, fps, codec };
}

/** 判断当前设置是否与某个预设一致（帧率是独立维度，不参与判断；「无限制」算作最后一档） */
export function matchPreset(s: QualitySettings): PresetId | null {
  const kbps = isUnlimitedRate(s.bitrateKbps)
    ? PRESETS[PRESETS.length - 1].settings.bitrateKbps
    : s.bitrateKbps;
  const p = PRESETS.find((p) => p.settings.bitrateKbps === kbps && p.settings.maxShort === s.maxShort);
  return p?.id ?? null;
}

export const CODEC_LABEL: Record<Codec, string> = {
  h264: "H264",
  h265: "H265",
  av1: "AV1",
};

/** 信息栏编码标签的软硬标识：硬解 `H/W`（橙色高亮），软解 `S/W`（次要色）。 */
export function codecMark(hardware: boolean): string {
  return hardware ? "H/W" : "S/W";
}
