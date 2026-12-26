// 设备卡的封面：真壁纸 → 画面（正在连的会话抓的一帧）→ 渐变（按系统配色）。
//
// 最优先是那台电脑自己的壁纸（被控端报上来的缩略图，见 lib/wallpaper）；取不到才用下面这几张：
// macOS / Windows / Linux 各有一张「对应系统的壁纸」放在 assets/wallpapers 下：
// * macOS 那张是从 /System/Library/Desktop Pictures/Sonoma.heic 转出来的（本机真壁纸）；
// * Windows / Linux 两张是按各自系统的标志性壁纸（Bloom / Noble Numbat 的山峦）重绘的矢量图：
//   原图不能随包分发，等被控端能把自己的壁纸缩略图报上来之后，这三张都由那边的真图顶替（接口不用改）。
// * 安卓按对方报上来的大版本各有一张（Android 12 / 13 / 14 / 15，见 ANDROID_PAPER）：同样是自绘矢量图，
//   谁都不复刻官方原图。安卓被控端报的 os 形如 "Android 14"（见安卓端 ControllerClient.osName），
//   15 之后的版本沿用 15 那张；12 之前（或看不出大版本）仍走渐变。
//
// 选哪一档记在本机偏好里（见 lib/home）：和「这台电脑上怎么摆首页」是一类东西，不跟着对方走。
import android12Paper from "../assets/wallpapers/android12.svg";
import android13Paper from "../assets/wallpapers/android13.svg";
import android14Paper from "../assets/wallpapers/android14.svg";
import android15Paper from "../assets/wallpapers/android15.svg";
import linuxPaper from "../assets/wallpapers/linux.svg";
import macPaper from "../assets/wallpapers/mac.jpg";
import winPaper from "../assets/wallpapers/win.svg";
import { readPref, writePref } from "../lib/prefs";
import { useWallpaper } from "../lib/wallpaper";
import { androidPaperVersion, osFamily, type OsFamily } from "../lib/coveros";

/** auto = 自动（真壁纸取不到才用画面）；frame = 优先用会话画面；gradient = 只用渐变 */
export type CoverKind = "auto" | "frame" | "gradient";

/** 三点菜单里点一下换下一档的顺序 */
const CYCLE: CoverKind[] = ["auto", "frame", "gradient"];

const coverKey = (code: string) => `cover.${code}`;

export function readCover(code: string): CoverKind {
  const v = readPref(coverKey(code));
  return v === "frame" || v === "gradient" ? v : "auto";
}

export function writeCover(code: string, kind: CoverKind) {
  // auto 是默认档，不占一个键（清掉就等于回到默认）
  writePref(coverKey(code), kind === "auto" ? null : kind);
}

export function nextCover(kind: CoverKind): CoverKind {
  return CYCLE[(CYCLE.indexOf(kind) + 1) % CYCLE.length];
}

export function coverLabelKey(kind: CoverKind): "home.coverAuto" | "home.coverFrame" | "home.coverGradient" {
  return kind === "frame" ? "home.coverFrame" : kind === "gradient" ? "home.coverGradient" : "home.coverAuto";
}

type Family = OsFamily;

/** 各系统的壁纸：没有的就走渐变 */
const PAPER: Partial<Record<Family, string>> = {
  mac: macPaper,
  win: winPaper,
  linux: linuxPaper,
};

/**
 * 安卓各路大版本各一张（12 / 13 / 14 / 15），谁都不复刻官方原图，是按各版本的系统色重绘的矢量图。
 * 版本落在哪一档见 lib/coveros 的 androidPaperVersion：15 及以后归 15，12 以前走渐变。
 */
const ANDROID_PAPER: Record<12 | 13 | 14 | 15, string> = {
  12: android12Paper,
  13: android13Paper,
  14: android14Paper,
  15: android15Paper,
};

/** 这台电脑用哪张壁纸：安卓再看一眼大版本，其余系统只看家族；返回 undefined —— 该走渐变 */
export function paperFor(os: string): string | undefined {
  const fam = osFamily(os);
  if (fam !== "android") return PAPER[fam];
  const ver = androidPaperVersion(os);
  return ver === null ? undefined : ANDROID_PAPER[ver];
}

/**
 * 卡片封面。`frame` 是会话抓下来的那一帧（dataURL），没有就退回壁纸 / 渐变——
 * 一张还没连上的卡不该留一块空底。
 */
export function Cover({
  code,
  os,
  kind,
  frame,
}: {
  /** 这台电脑的控制码：真壁纸按它取（见 lib/wallpaper） */
  code: string;
  os: string;
  kind: CoverKind;
  frame?: string | null;
}) {
  const fam = osFamily(os);
  const paper = paperFor(os);
  // 真壁纸：被控端会话开始时发过来的那张缩略图（桌面版存在本用户目录下，开控制台时读回来；
  // 见 lib/wallpaper 的 loadWallpapers）。没连过、或者对方取不到时是 null，卡片落到下一档
  const real = useWallpaper(code);
  // 优先级按拍板：真壁纸 → 画面 → 开源壁纸 → 渐变
  // auto（默认）真壁纸最优先；frame 是「我想看画面」，把画面提到最前；
  // gradient 谁都不要。某一档取不到就落到下一档，卡片永远不留空底
  const image =
    kind === "gradient"
      ? null
      : kind === "frame"
        ? (frame ?? real ?? paper ?? null)
        : (real ?? frame ?? paper ?? null);
  if (image) return <span className="hc-cover-img" style={{ backgroundImage: `url("${image}")` }} />;
  return <span className={`hc-cover-img hc-cover-grad f-${fam}`} />;
}
