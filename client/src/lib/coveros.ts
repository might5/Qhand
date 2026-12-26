// 设备卡封面按「对方的系统 + 版本」选图，这里只放判定逻辑、不放图片，方便单测（见 tests/coveros.test.ts）。
// 被控端报上来的 os 是一整串，形如：
//   "macOS 15.3.1"（client/src-tauri/src/sysinfo.rs）、"Windows 11 Pro"、"Ubuntu 24.04.1 LTS"、
//   "Android 14"（安卓端 ControllerClient.osName 拼的 "Android ${Build.VERSION.RELEASE}"）。
export type OsFamily = "mac" | "win" | "linux" | "ios" | "android" | "unknown";

export function osFamily(os: string): OsFamily {
  const s = (os || "").toLowerCase();
  if (/ios|ipad|iphone/.test(s)) return "ios";
  if (/android/.test(s)) return "android";
  if (/mac|darwin|os ?x|apple/.test(s)) return "mac";
  if (/win/.test(s)) return "win";
  if (/linux|ubuntu|debian|fedora|centos|arch|unix|bsd|chrome ?os/.test(s)) return "linux";
  return "unknown";
}

/** "Android 14" / "Android 14.0" / "Android 14 (API 34)" / "android-14" → 14；认不出大版本就是 null */
export function androidVersion(os: string): number | null {
  const m = /android[\s_-]*v?(\d+)/i.exec(os || "");
  if (!m) return null;
  const n = Number(m[1]);
  return Number.isFinite(n) && n > 0 ? n : null;
}

/**
 * 安卓封面图只有 12 / 13 / 14 / 15 四档：报上来 15 及以后的都归到 15（新版本沿用最近一档），
 * 12 以前（Android 11 及更老）和认不出版本的返回 null —— 那两种走 CSS 渐变兜底。
 */
export function androidPaperVersion(os: string): 12 | 13 | 14 | 15 | null {
  if (osFamily(os) !== "android") return null;
  const ver = androidVersion(os);
  if (ver === null || ver < 12) return null;
  return (ver >= 15 ? 15 : ver) as 12 | 13 | 14 | 15;
}
