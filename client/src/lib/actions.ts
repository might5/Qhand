// 跨组件的操作：连接、我的设备、重新打开关闭的会话、关闭控制台 / 切换为被控端（先确认）、全屏。
import { api, toProblem, type Problem, type QualitySettings, type SavedDevice } from "./api";
import * as devices from "./devices";
import { OS } from "./platform";
import { RemoteSession } from "./session";
import { emptyDraft, store, type HomeAlert } from "./store";

export { fmtCode } from "./devices";

/** 新建连接标签里正在连的会话（关掉这个标签就放弃） */
let pending: RemoteSession | null = null;

/**
 * 第几次点开设备（见 openSession 的 finally）：只有最后一次尝试收尾时才把新建连接标签上的
 * "正在连"收掉，免得把后来者正在跑的那一次也当成结束了（那会让之后的点击重叠着连）
 */
let opening = 0;

/**
 * 这几类失败是"要配对码"：第一次连这台、被控端把这台从配对里移除过（pairingRequired）、
 * 配对码输错了（pairingFailed）、对方暂时不收配对（pairingUnavailable）、对方身份变了
 * （hostKeyChanged，八成是重装了）。它们要的不是一句错误，而是让用户能当场输入配对码
 */
const NEEDS_PAIRING = new Set<Problem["kind"]>([
  "pairingRequired",
  "pairingFailed",
  "pairingUnavailable",
  "hostKeyChanged",
]);

/**
 * 在首页说一句：设备面板下面那条错误条 + 浮一下的提示。
 * 以前这些原因只写进 Draft.error，而它只有「添加设备」弹窗里看得到，首页点了等于没反应
 */
function sayHome(alert: HomeAlert) {
  store.setHomeAlert(alert);
  store.setHomeToast(alert);
}

/**
 * 怎么连：配对码（对方要求配对时；对方的身份变了、用户确认是重装之后也是重新配对，
 * 配对码认的就是对方，记着的旧公钥不作数，见 qhand_proto::handshake 的"身份"）
 */
export interface OpenOptions {
  pairing?: string | null;
  /** 局域网直连：填了就不走服务器，直接连这个地址（见 lib/api 的 ConnectOptions.lan 与 Rust 的 connect_lan） */
  lan?: LanTarget | null;
  /**
   * 这次点击的结局由谁来说：默认 `"home"`（首页设备面板下面那条错误条 + 浮一下的提示）。
   * 「附近」栏自己栏底就有一句（见 ConnectView 的 LanPanel），那边传 `"panel"`：
   * 这里只把结局返回出去，不再往首页写——否则同一件事同时出现在栏底、首页错误条和浮字上，报三次
   */
  report?: "home" | "panel";
}

/** 局域网里点中的一台设备：地址（`ip:port`，已由 `lan_resolve` 解出来）与它的名字、系统 */
export interface LanTarget {
  /** 能连的地址，`ip:port`（IPv6 带方括号） */
  addr: string;
  /** 对方的设备名（连上之前也有，标签上先用它顶着） */
  name: string;
  /** 对方的系统（缩略图按它画） */
  os: string;
}

/**
 * 一次点击（`openSession`）最后落在哪儿：调用方据此给可见反馈。
 * 以前这里什么都不回，点了之后界面不动时外面没法知道自己该不该说一句
 * （「附近」栏就是这么静着的，见 ConnectView 的 useLanDiscovery）
 */
export type OpenOutcome =
  /** 连上了，已经变成会话标签 */
  | { kind: "connected" }
  /** 连不上：原因已经写进首页那条错误条（见 sayHome） */
  | { kind: "failed"; problem: Problem }
  /** 要配对码：变成了会话标签，会话页上有配对码输入（见 SessionView 的 needsPairing） */
  | { kind: "pairing"; problem: Problem }
  /** 上一次连接还没结束，这次点击没开始（已经 sayHome 过一句） */
  | { kind: "busy" }
  /** 这台电脑的标签已经断开到头了，重连不会再试（已经 sayHome 过一句） */
  | { kind: "gone" }
  /** 已经有这台电脑的标签：切过去了，页面显示的就是它的现状 */
  | { kind: "tab" }
  /** 等的过程中把新建连接标签关掉了：这次点击被放弃，不用再说 */
  | { kind: "abandoned" };

/**
 * 连接控制码为 `code` 的电脑，在新建连接标签里显示进度和错误，连上后这个标签变成会话标签。
 * 已经有这台电脑的标签：切过去（断开了就重新连接）。
 *
 * 局域网直连时 `code` 只是这个标签认哪台电脑的名字（配过对的用它的控制码，没配过用设备的 id）：
 * 局域网不过服务器，控制码、重连凭证都用不上（见 Rust 的 `ControllerService::connect_lan`）
 */
export async function openSession(
  code: string,
  settings: QualitySettings,
  opts: OpenOptions = {},
): Promise<OpenOutcome> {
  const st = store.get();
  // 结局由谁来说（见 OpenOptions.report）：「附近」栏自己有栏底那一句，别再往首页写一遍
  const quiet = opts.report === "panel";
  /** 首页那句（错误条 + 浮一下）：quiet 时什么也不做 */
  const tell = (alert: HomeAlert) => {
    if (!quiet) sayHome(alert);
  };
  // 同一台电脑：看控制码
  const dup = st.sessions.find((s) => s.code === code);
  if (dup) {
    if (st.view === "new") store.closeDraft();
    store.setView(dup.id);
    if (dup.state === "closed") {
      const retried = opts.pairing ? dup.pairWith(opts.pairing) : dup.reconnect();
      // reconnect 早退（上一次尝试还在跑 / 已经 dispose 到底）：界面停在原样，这里必须说一句
      if (retried === "busy") {
        tell({ kind: "busy" });
        return { kind: "busy" };
      }
      if (retried === "gone") {
        tell({ kind: "gone" });
        return { kind: "gone" };
      }
    }
    return { kind: "tab" };
  }
  if (!st.draft) store.newTab();
  if (store.get().draft?.busy) {
    // 上一个连接还在跑（在等对方上线时会等好一会儿）：把它摆到眼前，并且明说一句。
    // 只 setView 是不够的——用户本来就在新建连接标签上时，界面一点变化都没有，看着就是点了不动
    store.setView("new");
    tell({ kind: "busy" });
    return { kind: "busy" };
  }
  // 上一次的失败原因收掉：这次点击要有自己的结果，别让旧的错误条压在新连接上面
  store.setHomeAlert(null);
  store.patchDraft({ digits: code.split(""), busy: true, error: null });
  const attempt = ++opening;
  // 我的设备里有：带着上次的重连凭证连（对方不在线时等它上线，而不是报错），连上之前就显示它的名字；
  // 只认记着的对方公钥（带着配对码时认配对码，连上之后记下对方现在的公钥）
  const saved = devices.findDevice(st.devices, code);
  // 局域网里没配过对的那台：标签上先写它的名字和系统（连上之后由 hello 换成对方自己报的）。
  // 局域网没有重连凭证、也没记过对方的公钥，那几个字段都空着
  const known =
    saved ??
    (opts.lan
      ? { name: opts.lan.name, os: opts.lan.os, resume: null, hostKey: null, mouse: null, swapCtrlCommand: false }
      : undefined);
  const s = new RemoteSession(code, settings, known, opts.pairing, opts.lan?.addr ?? null);
  pending = s;
  // 这一下的结局（默认：等的过程中被放弃了）
  let outcome: OpenOutcome = { kind: "abandoned" };
  try {
    await s.open();
    if (pending !== s) {
      // 等待期间关掉了新建连接标签
      s.dispose();
      return outcome;
    }
    store.add(s);
    // 连上了：首页那条"上一个连接还没结束 / 上次没连上"就不用再挂着了
    store.setHomeAlert(null);
    outcome = { kind: "connected" };
    // 连上了就记进我的设备（在等对方上线的，等连上时再记）；之后每次重连、改画质也更新。
    // 局域网连接不记：它没有控制码（没配过对时拿设备 id 顶的）也没有重连凭证，记下一条反而看着奇怪
    if (!opts.lan) {
      if (s.sid !== null) rememberSession(s);
      s.onConnected = rememberSession;
      s.onSettingsChange = rememberQuality;
      s.onInputSettingsChange = rememberInputSettings;
    }
  } catch (e) {
    const p = toProblem(e);
    // 对方要配对码之类的：这不算"连不上"，是"得先配一下对"。Draft.error 首页看不到，
    // 就把这次连接直接变成一个会话标签——会话页本来就有配对码输入（见 SessionView 的 needsPairing），
    // 用户点一下设备卡就能看到为什么、并且当场把码输进去
    if (pending === s && NEEDS_PAIRING.has(p.kind)) {
      pending = null;
      s.markNeedsPairing(p);
      if (!opts.lan) {
        s.onConnected = rememberSession;
        s.onSettingsChange = rememberQuality;
        s.onInputSettingsChange = rememberInputSettings;
      }
      store.add(s);
      outcome = { kind: "pairing", problem: p };
      return outcome;
    }
    s.dispose();
    if (pending === s) {
      pending = null;
      // 首页设备面板下面显示这条原因（Draft.error 只有「添加设备」弹窗里看得到），再浮一下免得错过。
      // 「附近」栏那边的失败由栏底那一句说（quiet），这里不重复
      tell({ kind: "problem", problem: p });
      if (!quiet) store.patchDraft({ error: p });
      outcome = { kind: "failed", problem: p };
    }
  } finally {
    if (pending === s) pending = null;
    // 这次连接收尾了：新建连接标签上的"正在连"必须收掉，否则标签一直转，之后的每次点击都被当成
    // "上一个连接还没结束"（见上面 busy 那一段）。只有最后一次尝试才收——后来者还在连就别动它的转圈
    if (attempt === opening) store.patchDraft({ busy: false });
  }
  return outcome;
}

/** 关闭新建连接标签（正在连接就放弃） */
export function closeDraft() {
  const st = store.get();
  if (!st.draft) return;
  pending = null;
  // 没有会话时新建连接标签是唯一的标签，关不掉——那至少要把"正在连"收掉：
  // 否则那次点击既算放弃（pending 已经清掉，就算连上了也不会进标签），标签上的转圈还一直留着，
  // 之后的每次点击都被当成"上一个连接还没结束"（见 openSession 开头）
  if (st.sessions.length === 0) store.patchDraft({ busy: false, error: null });
  else store.closeDraft();
}

/** 关闭标签：会话标签 = 断开连接，新建连接标签 = 放弃输入 */
export function closeTab(view: string) {
  if (view === "new") closeDraft();
  else if (view !== "grid") store.remove(view);
}

/** 重新打开最近关闭的会话（Ctrl+Shift+T） */
export function reopenLast() {
  const r = store.get().recent[0];
  if (!r) return;
  store.newTab();
  void openSession(r.code, r.settings);
}

// ── 我的设备 ──

/** 读出保存的设备（打开控制台时） */
export async function loadDevices() {
  const list = await api.loadDevices().catch((e) => {
    console.warn("can't load the saved devices", e);
    return null;
  });
  // 读的时候控制台里可能已经记下了新连上的（很少见）：合在一起
  const now = store.get().devices;
  const merged = list
    ? devices.sortDevices([...now, ...list.filter((d) => !now.some((x) => devices.isDevice(x, d.code)))])
    : now;
  store.setDevices(merged.slice(0, devices.MAX_DEVICES), list !== null);
  if (list && now.length > 0) saveDevices();
}

/** 保存：一次只存一份，存的时候取最新的列表（连续几次变化只存最后一次，也不会旧的盖掉新的） */
let saving: Promise<void> = Promise.resolve();
let dirty = false;
/** 还没存完的次数 */
let unsaved = 0;

function saveDevices() {
  if (!store.get().devicesSaved) return;
  dirty = true;
  unsaved++;
  saving = saving.then(async () => {
    try {
      if (!dirty) return;
      dirty = false;
      await api.saveDevices(store.get().devices).catch((e) => console.warn("can't save the devices", e));
    } finally {
      unsaved--;
    }
  });
}

function setDevices(list: SavedDevice[]) {
  if (list === store.get().devices) return;
  store.setDevices(list);
  saveDevices();
}

/** 这台会话在「我的设备」里怎么认：按控制码 */
const sessionRef = (s: RemoteSession): devices.DeviceRef => s.code;

/** 连上了：记下这台电脑（名字、系统、重连凭证、画质、鼠标模式、时间） */
export function rememberSession(s: RemoteSession) {
  const seen = {
    code: s.code,
    name: s.hostName,
    os: s.hostOs,
    resume: s.resumeToken,
    quality: s.settings,
    hostKey: s.hostKey,
    mouse: s.mouseMode,
    swapCtrlCommand: s.swapCtrlCommand,
    // 用户亲手输的配对码（配上之后才有）：记下来在设备卡的三点菜单里能看、能复制
    pairing: s.pairedCode,
  };
  setDevices(devices.remember(store.get().devices, seen, Date.now()));
}

/** 画质改了：下次用同样的画质连（只更新已经记下的） */
function rememberQuality(s: RemoteSession) {
  setDevices(devices.patchDevice(store.get().devices, sessionRef(s), { quality: s.settings }));
}

/** 输入偏好按设备记住（只更新已经记下的） */
function rememberInputSettings(s: RemoteSession) {
  setDevices(
    devices.patchDevice(store.get().devices, sessionRef(s), {
      mouse: s.mouseMode,
      swapCtrlCommand: s.swapCtrlCommand,
    }),
  );
}

export const renameDevice = (ref: devices.DeviceRef, name: string) =>
  setDevices(devices.renameDevice(store.get().devices, ref, name));
/** 记下（或清掉）这台电脑的配对码：只给人看、复制，连接时不会自动发出去 */
export const setDevicePairing = (ref: devices.DeviceRef, pairing: string | null) =>
  setDevices(devices.setPairing(store.get().devices, ref, pairing));
export const forgetDevice = (ref: devices.DeviceRef) => setDevices(devices.forgetDevice(store.get().devices, ref));
export const restoreDevice = (d: SavedDevice) => setDevices(devices.restoreDevice(store.get().devices, d));

/** 等正在保存的存完（关闭控制台之前） */
const devicesSaved = () => Promise.race([saving, new Promise((r) => setTimeout(r, 1500))]);

/** 键盘回到当前会话的远程画面（关掉主菜单之后等） */
export function focusActive() {
  const st = store.get();
  st.sessions.find((s) => s.id === st.view)?.focus();
}

/** 新建连接标签：清空输入 */
export function resetDraft() {
  store.patchDraft(emptyDraft());
}

// ── 关闭控制台 / 切换为被控端 ──

/** 还连着（或者在等、在重连）的会话数：为 0 时关闭控制台不会丢掉什么，不用问 */
const activeSessions = () => store.get().sessions.filter((s) => s.state !== "closed").length;

/**
 * 窗口要关闭了（标题栏的关闭按钮、任务栏、Alt+F4、macOS 的红灯，见 App 里的 onCloseRequested）：
 * 关闭控制台 = 断开所有会话、回到被控端模式，有会话时先问一下。返回 true 表示直接关
 */
export function allowClose(): boolean {
  const n = activeSessions();
  if (n > 0) {
    store.setConfirm({ kind: "close", sessions: n });
    return false;
  }
  // 我的设备还没存完：存完再关
  if (unsaved > 0) {
    void devicesSaved().then(() => api.frame?.destroy());
    return false;
  }
  return true;
}

/** 切换为被控端（关闭控制台）。有会话时先问一下 */
export function requestToHost() {
  const n = activeSessions();
  if (n === 0) return void quit("toHost");
  store.setConfirm({ kind: "toHost", sessions: n });
}

/** 用户确认之后 */
export async function quit(kind: "close" | "toHost") {
  store.setConfirm(null);
  await devicesSaved();
  if (kind === "toHost" || !api.frame) await api.switchToHost();
  else await api.frame.destroy();
}

// ── 全屏 ──

// Keyboard Lock API：全屏时捕获 Win、Alt+Tab 等系统快捷键并发送给远端
type KeyboardLock = { lock?: (codes?: string[]) => Promise<void>; unlock?: () => void };
const keyboardApi = () => (navigator as Navigator & { keyboard?: KeyboardLock }).keyboard;

// macOS 桌面版只用窗口全屏：WKWebView 不支持键盘锁定，网页全屏没有用处，
// 而且 WebKit 会把网页挪进它自己的全屏窗口，再加上窗口全屏就成了两个全屏空间
const WEB_FULLSCREEN = !(api.frame && OS === "mac");

/** 进入 / 退出全屏（网页全屏 + 键盘锁定 + 窗口全屏）。可以重复调用 */
export async function applyFullscreen(on: boolean) {
  if (WEB_FULLSCREEN && on) {
    // 先进入网页全屏（Keyboard Lock 的前提），再让窗口全屏
    if (!document.fullscreenElement) await document.documentElement.requestFullscreen?.().catch(() => {});
    await keyboardApi()?.lock?.().catch(() => {});
  } else if (WEB_FULLSCREEN) {
    keyboardApi()?.unlock?.();
    if (document.fullscreenElement) await document.exitFullscreen().catch(() => {});
  }
  await api.setWindowFullscreen(on).catch(() => {});
}

export async function toggleFullscreen() {
  const next = !store.get().immersive;
  store.setImmersive(next);
  await applyFullscreen(next);
}

