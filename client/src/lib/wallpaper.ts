// 被控端报上来的桌面壁纸：那台电脑真实的那张桌面背景，设备卡的封面用它（见 components/Cover）。
//
// 壁纸跟着会话走：连上之后被控端发一次缩略图（SessionEvent 的 wallpaper，base64 的 JPEG，最长边 640），
// 记在这里，卡片按"这台电脑是谁"取（见 [`paperKey`]）。为什么不写进本机偏好（lib/prefs）：一张图几十 KB，
// prefs.json 会跟着胖起来，而壁纸丢了也没什么——下次连上就有了，卡片退回自带的系统底图。
const papers = new Map<string, string>();

/** 按"这台电脑是谁"给壁纸记账用的键：认得出对方的公钥（hex）就用它的前 16 位——`LanDevice.id`
 *  和「我的设备」里的 `hostKey` 前 16 位就是这个，局域网直连和经中转都能对上；认出对方才退回控制码 */
export function paperKey(code: string, hostKey: string | null | undefined): string {
  return hostKey ? hostKey.slice(0, 16).toLowerCase() : code;
}

/** 最多记几台：连着连很多台时别一直往上涨 */
const MAX = 16;

/** 记下某台电脑的壁纸（`image` 是 base64 的 JPEG）。
 *
 *  `hostKey` 是认出来的对方公钥（还没认出来的时候传 null，那就先按 `code` 记）：
 *  壁纸事件常常比「握住对方公钥」早到几十毫秒，所以同一张会用两把键先后记两次，
 *  认出对方之后把按 `code` 记的那份删掉，别让同一台电脑在卡片上留下两张不同的底图。 */
export function rememberWallpaper(code: string, hostKey: string | null | undefined, image: string) {
  if (!image) return;
  const key = paperKey(code, hostKey);
  if (key !== code) papers.delete(code);
  // 先删再塞：刚连过的排到最后，被挤掉的是最久没连的那台
  papers.delete(key);
  papers.set(key, `data:image/jpeg;base64,${image}`);
  while (papers.size > MAX) {
    const oldest = papers.keys().next().value;
    if (oldest === undefined) break;
    papers.delete(oldest);
  }
}

/** 某台电脑的壁纸（dataURL）；没连过、或者对方取不到壁纸时是 null */
export function wallpaperOf(code: string): string | null {
  return papers.get(code) ?? null;
}
