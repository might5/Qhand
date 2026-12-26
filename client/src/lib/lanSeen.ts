// 「附近」里**连接成功过**的那几台：口径是"只收连成功过的"——光是出现在发现列表里不算，
// 真握上手才记一笔（见 `components/ConnectView` 的 `useLanDiscovery`）。记下来之后卡片不随 Rust
// 发现层的 20 秒过期而消失，只是标成"不在线"；用户自己移除才走 `forgetSeen`。
//
// 和 iOS 的 `LanSeenStore`、Android 的 `LanSeenStore` 是同一份数据口径（字段名也一致），
// 存在本机偏好里（`lib/prefs`：桌面版是 prefs.json，网页版是 localStorage）——这一档纯属这台电脑
// 自己的记忆，和对方无关，所以不进 config.toml 的设备列表。
import { useSyncExternalStore } from "react";
import { readPref, writePref } from "./prefs";

/** 连接成功过的一台 */
export type LanSeen = {
  /** 设备指纹（发现层给的 `fp8`）：同一台电脑重启也不会变 */
  id: string;
  name: string;
  os: string;
  /** 最后一次连上的 `IP:端口` */
  addr: string;
  /** 最后一次连上的时刻（毫秒）：列表按它倒序 */
  lastSeen: number;
};

const KEY = "lan_seen";

function load(): Record<string, LanSeen> {
  const text = readPref(KEY);
  if (!text) return {};
  try {
    const raw = JSON.parse(text) as Record<string, Partial<LanSeen>>;
    const out: Record<string, LanSeen> = {};
    for (const [id, v] of Object.entries(raw ?? {})) {
      const addr = typeof v?.addr === "string" ? v.addr : "";
      if (!id || !addr) continue;
      out[id] = {
        id,
        name: typeof v.name === "string" ? v.name : "",
        os: typeof v.os === "string" ? v.os : "",
        addr,
        lastSeen: typeof v.lastSeen === "number" ? v.lastSeen : 0,
      };
    }
    return out;
  } catch {
    // 存坏了就当没有：这一档只是"最近连过谁"的记忆，重连一次就回来了
    return {};
  }
}

let map: Record<string, LanSeen> = load();
const listeners = new Set<() => void>();
/** 快照要稳定：`useSyncExternalStore` 每次拿到新对象就会重渲染 */
let snapshot: LanSeen[] = sorted();

function sorted(): LanSeen[] {
  return Object.values(map).sort((a, b) => b.lastSeen - a.lastSeen);
}

function emit() {
  snapshot = sorted();
  listeners.forEach((l) => l());
}

function save() {
  writePref(KEY, JSON.stringify(map));
}

/**
 * 连接成功：按设备指纹 upsert（没有指纹就用地址兜底），名字、系统、地址更新成这次握手拿到的。
 * 同一台（指纹相同，或者地址相同）以前留下的旧条目一起并掉，不留重复项
 */
export function seenLan(id: string, name: string, os: string, addr: string) {
  const key = id || addr;
  if (!key) return;
  const old = map[key] ?? Object.values(map).find((s) => s.addr === addr);
  for (const s of Object.values(map)) if (s.id !== key && s.addr === addr) delete map[s.id];
  map[key] = {
    id: key,
    name: name || old?.name || "",
    os: os || old?.os || "",
    addr,
    lastSeen: Date.now(),
  };
  save();
  emit();
}

/** 用户自己移除（发现到它在线时照旧会出现在上面那一档） */
export function forgetSeen(id: string) {
  if (!map[id]) return;
  delete map[id];
  save();
  emit();
}

/** 移除之后后悔了：照原样放回去（栏上的"撤销"用） */
export function restoreSeen(item: LanSeen) {
  map[item.id] = item;
  save();
  emit();
}

/** 最近连过的在前面 */
export function lanSeenItems(): LanSeen[] {
  return snapshot;
}

function subscribe(l: () => void) {
  listeners.add(l);
  return () => listeners.delete(l);
}

/** 「附近」栏直接用它：删掉一台界面立刻跟着变 */
export function useLanSeen(): LanSeen[] {
  return useSyncExternalStore(subscribe, lanSeenItems, lanSeenItems);
}
