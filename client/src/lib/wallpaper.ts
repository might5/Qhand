// 被控端报上来的桌面壁纸：那台电脑真实的那张桌面背景，设备卡的封面用它（见 components/Cover）。
//
// 壁纸跟着会话走：连上之后被控端发一次缩略图（SessionEvent 的 wallpaper，base64 的 JPEG，最长边 640），
// 记在这里，卡片按"这台电脑是谁"取（见 [`paperKey`]）。
//
// # 为什么要落盘
//
// 只放内存里的话，控制台窗口一关就没了：设备列表还在（config.toml 里的 [[devices]]），卡片却退回
// 系统底图，看起来就是"壁纸没存住"。桌面版把收下来的图交给 Rust 写一份到本用户目录下的 `papers/`
// （见 src-tauri/src/papers.rs）：一台一张 JPEG，下次开控制台先读回来（见 [`loadWallpapers`]）。
// 不写进 prefs.json：一张几十 KB、最多 16 张，塞进去会让那份文件胖到几百 KB，而它每改一个开关都要整份重写。
//
// 网页版没有这条通道（`api.papers` 是 undefined），壁纸还是只活这一次：localStorage 有 5MB 的配额，
// 几张几十 KB 的图就把别的东西挤掉了，不划算。
import { useSyncExternalStore } from "react";
import { api, type SavedPaper } from "./api";

/** 键 → `image/jpeg;base64,...`。Map 的插入顺序就是 LRU 的先后 */
const papers = new Map<string, string>();

/** 盘上读回来、或者刚存了一张：让用到壁纸的组件重新渲染（见 [`useWallpaper`]） */
const listeners = new Set<() => void>();

function subscribe(fn: () => void) {
  listeners.add(fn);
  return () => void listeners.delete(fn);
}

function notify() {
  for (const fn of listeners) fn();
}

const dataUrl = (image: string) => `data:image/jpeg;base64,${image}`;

/** 交给后端存盘（网页版没有这条通道；写不进去也就算了，下次连上又有——见 lib/prefs 的同一个口径） */
function savePaper(key: string, image: string) {
  const store = api.papers;
  if (store) void store.save(key, image).catch(() => {});
}

function forgetPaper(key: string) {
  const store = api.papers;
  if (store) void store.forget(key).catch(() => {});
}

/** 按"这台电脑是谁"给壁纸记账用的键：认得出对方的公钥（hex）就用它的前 16 位——`LanDevice.id`
 *  和「我的设备」里的 `hostKey` 前 16 位就是这个，局域网直连和经中转都能对上；认出对方才退回控制码 */
export function paperKey(code: string, hostKey: string | null | undefined): string {
  return hostKey ? hostKey.slice(0, 16).toLowerCase() : code;
}

/** 最多记几台：连着连很多台时别一直往上涨（盘上也只留这么多张，见 papers.rs 的 `MAX`） */
const MAX = 16;

/** 记下某台电脑的壁纸（`image` 是 base64 的 JPEG）。
 *
 *  `hostKey` 是认出来的对方公钥（还没认出来的时候传 null，那就先按 `code` 记）：
 *  壁纸事件常常比「握住对方公钥」早到几十毫秒，所以同一张会用两把键先后记两次，
 *  认出对方之后把按 `code` 记的那份删掉，别让同一台电脑在卡片上留下两张不同的底图。 */
export function rememberWallpaper(code: string, hostKey: string | null | undefined, image: string) {
  if (!image) return;
  const key = paperKey(code, hostKey);
  if (key !== code) {
    papers.delete(code);
    forgetPaper(code);
  }
  // 先删再塞：刚连过的排到最后，被挤掉的是最久没连的那台
  papers.delete(key);
  papers.set(key, dataUrl(image));
  // 顺便存盘：写的就是收下来那份 JPEG，不解码、不重压
  savePaper(key, image);
  while (papers.size > MAX) {
    const oldest = papers.keys().next().value;
    if (oldest === undefined) break;
    papers.delete(oldest);
    forgetPaper(oldest);
  }
  notify();
}

/** 某台电脑的壁纸（dataURL）；没连过、或者对方取不到壁纸时是 null */
export function wallpaperOf(code: string): string | null {
  return papers.get(code) ?? null;
}

/** 组件里使用：某台电脑的壁纸（盘上读回来、或者刚记了一张时一起重渲染） */
export function useWallpaper(code: string): string | null {
  return useSyncExternalStore(subscribe, () => papers.get(code) ?? null);
}

/** 开控制台时读回上次存的那些壁纸（桌面版）：读回来之前卡片是自带的系统底图，读完顶上一层真壁纸 */
export async function loadWallpapers() {
  const store = api.papers;
  if (!store) return;
  let list: SavedPaper[];
  try {
    list = await store.load();
  } catch {
    // 读不出来（目录没有、磁盘出错）：这次就当没存过，下次连上又有
    return;
  }
  if (!list.length) return;
  for (const paper of list) {
    // 盘上的顺序就是"最久没连 → 刚连过"，照着排，LRU 的先后和内存里一致
    papers.delete(paper.key);
    papers.set(paper.key, dataUrl(paper.image));
  }
  while (papers.size > MAX) {
    const oldest = papers.keys().next().value;
    if (oldest === undefined) break;
    papers.delete(oldest);
    forgetPaper(oldest);
  }
  notify();
}
