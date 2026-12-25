// 设备卡的封面：真壁纸 → 画面（正在连的会话抓的一帧）→ 渐变（按系统配色）。
//
// 最优先是那台电脑自己的壁纸（被控端报上来的缩略图，见 lib/wallpaper）；取不到才用下面这几张：
// macOS / Windows / Linux 各有一张「对应系统的壁纸」放在 assets/wallpapers 下：
// * macOS 那张是从 /System/Library/Desktop Pictures/Sonoma.heic 转出来的（本机真壁纸）；
// * Windows / Linux 两张是按各自系统的标志性壁纸（Bloom / Noble Numbat 的山峦）重绘的矢量图：
//   原图不能随包分发，等被控端能把自己的壁纸缩略图报上来之后，这三张都由那边的真图顶替（接口不用改）。
//
// 选哪一档记在本机偏好里（见 lib/home）：和「这台电脑上怎么摆首页」是一类东西，不跟着对方走。
import linuxPaper from "../assets/wallpapers/linux.svg";
import macPaper from "../assets/wallpapers/mac.jpg";
import winPaper from "../assets/wallpapers/win.svg";
import { readPref, writePref } from "../lib/prefs";
import { wallpaperOf } from "../lib/wallpaper";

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

type Family = "mac" | "win" | "linux" | "ios" | "android" | "unknown";

function family(os: string): Family {
  const s = (os || "").toLowerCase();
  if (/ios|ipad|iphone/.test(s)) return "ios";
  if (/android/.test(s)) return "android";
  if (/mac|darwin|os ?x|apple/.test(s)) return "mac";
  if (/win/.test(s)) return "win";
  if (/linux|ubuntu|debian|fedora|centos|arch|unix|bsd|chrome ?os/.test(s)) return "linux";
  return "unknown";
}

/** 各系统的壁纸：没有的就走渐变 */
const PAPER: Partial<Record<Family, string>> = {
  mac: macPaper,
  win: winPaper,
  linux: linuxPaper,
};

/**
 * 真壁纸：那台电脑自己的那张桌面背景。被控端会话开始时发一次缩略图（SessionEvent 的 wallpaper，
 * 见 lib/wallpaper），按控制码存在内存里，没连过、或者对方取不到时是 null，
 * 卡片就落到下一档（画面 / 自带的系统底图 / 渐变）。
 */
function realPaper(code: string): string | null {
  return wallpaperOf(code);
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
  const fam = family(os);
  const paper = PAPER[fam];
  // 真壁纸：被控端会话开始时发过来的那张缩略图
  const real = realPaper(code);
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
