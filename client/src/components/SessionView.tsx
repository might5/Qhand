import { type ReactNode, type RefObject, useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { applyFullscreen, closeTab, fmtCode } from "../lib/actions";
import { BUFFER_LEVELS } from "../lib/avsync";
import { api, MOUSE_MODES, type MouseMode, type Platform } from "../lib/api";
import { type MsgKey, t, useT } from "../lib/i18n";
import { DismissLevel, useDismiss } from "../lib/dismiss";
import { LocalFiles } from "../lib/files";
import { mod } from "../lib/keys";
import { errorText, noticeText, problemText, sessionStateText } from "../lib/messages";
import type { RemoteSession } from "../lib/session";
import { store, useSession, useSessionTitle, useStore, type TouchMode } from "../lib/store";
import { useTouchable } from "../lib/touchable";
import {
  IconAppleMode,
  IconChevron,
  IconInfo,
  IconClose,
  IconCompact,
  IconExpand,
  IconGamepad,
  IconGrid,
  IconGrip,
  IconKeyboard,
  IconLogout,
  IconMonitor,
  IconMouse,
  IconPointer,
  IconPopIn,
  IconPopOut,
  IconRefresh,
  IconRestart,
  IconRestoreBar,
  IconEye,
  IconEyeSlash,
  IconSparklesTV,
  IconTouch,
  IconTrackpad,
  IconVolume,
  IconVolumeOff,
  IconWarn,
} from "./Icons";
import { SETTINGS_MENU } from "../lib/menu";
import { FloatingBall } from "./FloatingBall";
import { QualityPanel, fmtKbps } from "./QualityPanel";
import { useLiveStats } from "./ServerPanel";
import { UnlockDialog, UnlockStatus } from "./UnlockDialog";

/** 把会话的 canvas 挂到当前位置（同一时刻只会挂在一个地方） */
export function CanvasHost({ s, interactive }: { s: RemoteSession; interactive: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = ref.current!;
    s.attach(el);
    s.setInteractive(interactive);
    if (interactive) s.focus();
    return () => {
      s.setInteractive(false);
      s.detach();
    };
  }, [s, interactive]);
  return <div ref={ref} className={`canvas-host ${interactive && s.scaleMode === "native" ? "native" : ""}`} />;
}

type Combo = { label: MsgKey; keys: string[] };

const WINDOWS_COMBOS: Combo[] = [
  { label: "combo.winStart", keys: ["MetaLeft"] },
  { label: "combo.altTab", keys: ["AltLeft", "Tab"] },
  { label: "combo.winD", keys: ["MetaLeft", "KeyD"] },
  { label: "combo.winE", keys: ["MetaLeft", "KeyE"] },
  { label: "combo.winR", keys: ["MetaLeft", "KeyR"] },
  { label: "combo.taskManager", keys: ["ControlLeft", "ShiftLeft", "Escape"] },
  { label: "combo.altF4", keys: ["AltLeft", "F4"] },
  { label: "combo.printScreen", keys: ["PrintScreen"] },
];

// Linux 桌面（GNOME / KDE 等）的常用快捷键
const LINUX_COMBOS: Combo[] = [
  { label: "combo.super", keys: ["MetaLeft"] },
  { label: "combo.altTab", keys: ["AltLeft", "Tab"] },
  { label: "combo.superD", keys: ["MetaLeft", "KeyD"] },
  { label: "combo.terminal", keys: ["ControlLeft", "AltLeft", "KeyT"] },
  { label: "combo.altF2", keys: ["AltLeft", "F2"] },
  { label: "combo.superL", keys: ["MetaLeft", "KeyL"] },
  { label: "combo.altF4", keys: ["AltLeft", "F4"] },
  { label: "combo.printScreen", keys: ["PrintScreen"] },
];

// macOS 的常用快捷键（Command 键在对方那边就是 MetaLeft）
const MAC_COMBOS: Combo[] = [
  { label: "combo.cmdTab", keys: ["MetaLeft", "Tab"] },
  { label: "combo.spotlight", keys: ["MetaLeft", "Space"] },
  { label: "combo.missionControl", keys: ["ControlLeft", "ArrowUp"] },
  { label: "combo.forceQuit", keys: ["MetaLeft", "AltLeft", "Escape"] },
  { label: "combo.cmdQ", keys: ["MetaLeft", "KeyQ"] },
  { label: "combo.lockMac", keys: ["ControlLeft", "MetaLeft", "KeyQ"] },
  { label: "combo.screenshotMac", keys: ["MetaLeft", "ShiftLeft", "Digit5"] },
];

/** 被控端平台对应的快捷键。hello 之前不知道平台，按系统名称猜（Windows 报告 "Windows 11 ..."，macOS 报告 "macOS 15.3"） */
const combosFor = (platform: Platform | null, os: string) => {
  if (platform === "mac") return MAC_COMBOS;
  if (platform === "linux") return LINUX_COMBOS;
  if (platform === "windows") return WINDOWS_COMBOS;
  return os === "" || /windows/i.test(os) ? WINDOWS_COMBOS : /^macos/i.test(os) ? MAC_COMBOS : LINUX_COMBOS;
};

/** 工具栏上能展开的菜单。画质并进了「声音与画质」（audio），麦克风、光标都在别的菜单里，
 * 这里不留已经没有入口的项：类型里还留着的成员，编译器不会提醒它早就没人打开 */
/** 鼠标模式的图标（工具栏的鼠标按钮显示现在的） */
const MOUSE_ICONS: Record<MouseMode, typeof IconMouse> = { auto: IconMouse, desktop: IconPointer, game: IconGamepad, mac: IconAppleMode };
/** 触摸方式（见 store 的 touchMode）：自动 / 触摸板 / 触屏 */
const TOUCH_MODES: TouchMode[] = ["auto", "trackpad", "touch"];

export function SessionView({ s }: { s: RemoteSession }) {
  // 订阅语言切换（文案直接用导入的 t）
  useT();
  useSession(s);
  const immersive = useStore((st) => st.immersive);
  const multi = useStore((st) => st.sessions.length > 1);
  const title = useSessionTitle(s);
  // 设置面板开着的时候画面不接键鼠：面板里的输入、Esc、Cmd+, 都留在自己这边（见 SettingsHost）
  const settingsPanelOpen = useStore((st) => st.openMenu === SETTINGS_MENU);
  const [toast, setToast] = useState<string | null>(null);
  /** 正在往画面上拖文件 */
  const [dropping, setDropping] = useState(false);
  // 对方要求配对码、或者对方的身份变了（要重新配对）时输入的配对码
  const [pairing, setPairing] = useState("");
  const needsPairing =
    s.state === "closed" &&
    (s.closedReason?.kind === "pairingRequired" ||
      s.closedReason?.kind === "pairingFailed" ||
      s.closedReason?.kind === "pairingUnavailable" ||
      s.closedReason?.kind === "hostKeyChanged");
  /**
   * 对方在「被控行为」里断开了这台控制端：光点「重新连接」不一定回得去——对方可能顺手换了配对码，
   * 也可能一时不再接受连接。所以这张卡片除了「重新连接」还留一个配对码入口：输对方的配对码就能重新配上，
   * 不用先去「我的设备」里删掉再加一遍。
   */
  const kicked = s.state === "closed" && s.closedReason?.kind === "kicked";
  /** 断开那一行点过一次：先亮成确认态，再点一次才真的断开 */
  const [confirmDisconnect, setConfirmDisconnect] = useState(false);
  /** 被控端是桌面系统（mac / Windows / Linux）时才能在菜单里让对方重建一次采集 */
  const canRebuildScreen =
    s.hostPlatform === "mac" || s.hostPlatform === "windows" || s.hostPlatform === "linux";

  // 浮在画面上那条工具栏整条取消了：入口只剩右上角一颗「功能」按钮（窗口模式在标题栏，
  // 全屏 / 专注模式在画面右上），点开是一张和手机端同构的面板：一级一行，带箭头的行进二级，
  // 二级就在这张面板里换内容，不再叠第二个弹窗。这也意味着画面上没有任何东西占高度。
  const [page, setPage] = useState<MenuPage | null>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  /** 面板最近一次被关掉是什么时候：那颗「功能」按钮既开也收，得靠它区分
   *  「这次点击是来关的」还是「pointerdown 已经把面板关了，click 别再开回来」 */
  const closedAt = useRef(0);
  /** 别处开着的那块面板（服务器详情 / 设置，见 lib/menu.ts）：整块应用里同时只留一张卡片 */
  const otherPanel = useStore((st) => st.openMenu);
  /** 打开展示模式前先把别处的面板收掉：两张卡片不许叠着出现（截图里就是叠着的） */
  const openPanel = useCallback(() => {
    if (store.get().openMenu !== null) store.setOpenMenu(null);
    setPage("root");
  }, []);
  // 反过来：别处开了面板（点「在线」胶囊、齿轮、⌘,），这张自己让开
  useEffect(() => {
    if (otherPanel === null) return;
    setPage((cur) => (cur === null ? cur : null));
  }, [otherPanel]);
  // 菜单关掉后键盘回到远程画面（例如按 Esc 关掉面板后接着打字）
  const closeMenu = useCallback(() => {
    closedAt.current = performance.now();
    setPage(null);
    setConfirmDisconnect(false);
    s.focus();
  }, [s]);
  /** 一级 / 二级之间走（面板不关，只换里面那一层） */
  const go = useCallback((p: MenuPage) => {
    setConfirmDisconnect(false);
    setPage(p);
  }, []);
  // Esc / 返回键：二级页先退回一级，再按一次才收起整张面板（统一栈见 lib/dismiss.ts）
  useDismiss("session-tools-menu", page !== null, DismissLevel.popover, () => {
    if (page !== null && page !== "root") {
      setPage("root");
      return true;
    }
    closeMenu();
    return true;
  });
  // 点面板和那颗「功能」按钮以外的地方收起（按钮自己负责开 / 关，否则会开了又关）
  useEffect(() => {
    if (page === null) return;
    const out = (e: PointerEvent) => {
      const el = e.target as Element | null;
      if (menuRef.current && el instanceof Node && menuRef.current.contains(el)) return;
      // 那颗「功能」按钮自己负责开 / 关，别在这儿先把它点掉
      if (el?.closest?.('[data-native-btn="tools"]')) return;
      closeMenu();
    };
    // 推迟一轮：点开菜单的那次点击不算「点外面」
    const timer = window.setTimeout(() => window.addEventListener("pointerdown", out), 0);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("pointerdown", out);
    };
  }, [page, closeMenu]);
  // ⌘M / Ctrl+M：不用鼠标也能叫出这张面板。画面上有远程在跑的时候不拦（键盘归对方；
  // macOS 上这个组合本来也被系统「最小化」占着，所以另给一个 ⌘⇧M，见 src-tauri/src/menu.rs）
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!mod(e) || e.altKey) return;
      if (e.key.toLowerCase() !== "m") return;
      if (s.state === "live") return;
      e.preventDefault();
      if (page === null) openPanel();
      else setPage(null);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [s, page, openPanel]);
  // 菜单栏的「功能菜单…」（⇧⌘M，见 src-tauri/src/menu.rs）：同一张面板，从菜单栏也能进来
  const toolsSignal = useStore((st) => st.toolsSignal);
  const currentView = useStore((st) => st.view);
  // 记下已经处理过的那次信号：组件切走再挂回来时 signal 还是旧值，不能又当成「刚点了一次」
  const toolsSignalSeen = useRef(toolsSignal);
  useEffect(() => {
    if (toolsSignal === toolsSignalSeen.current) return;
    toolsSignalSeen.current = toolsSignal;
    // 每只会话都挂着这个监听（切走的会话也还在），只让当前这只开合菜单
    if (currentView !== s.id) return;
    // 刚被这一次点击关掉了（按钮的 pointerdown 先被外面那套监听当成「点在外面」）：别再开回来，
    // 否则点一下的观感是「闪一下又弹出来」，也就是「再点收不起来」
    if (performance.now() - closedAt.current < 300) return;
    // 同一颗按钮既开也收：标题栏那颗走 store.askTools() 发信号过来，这里按现在的开合状态翻一下
    if (page === null) openPanel();
    else setPage(null);
  }, [toolsSignal, currentView, s.id, page, openPanel]);
  // 专注模式：面板默认收着，点悬浮球才出来（见下面的 FloatingBall）
  const compact = useStore((st) => st.chrome === "compact");
  // ⌘⇧F / Ctrl+Shift+F：不进设置面板也能切换「让对方窗口铺满」（连接默认那一项，见 lib/conn-defaults.ts）。
  // 远程画面有焦点时键盘一律归对方（见 lib/input.ts 的 keydown 里那句 stopPropagation），所以在捕获阶段
  // 先把这个组合接住，不发给对方：它是本机的意思，不是对方的活。切完写回「连接默认」，正连着这台立刻生效
  useEffect(() => {
    const onFillKey = (e: KeyboardEvent) => {
      if (!mod(e) || !e.shiftKey || e.altKey) return;
      if (e.key.toLowerCase() !== "f") return;
      if (currentView !== s.id) return;
      e.preventDefault();
      e.stopPropagation();
      const on = !s.fillWindows;
      s.setFillWindows(on);
      setToast(t(on ? "session.fillWindowsOn" : "session.fillWindowsOff"));
    };
    window.addEventListener("keydown", onFillKey, true);
    return () => window.removeEventListener("keydown", onFillKey, true);
  }, [s, currentView]);
  /** 手指点过屏幕的会话里，菜单里还有触摸方式（见 lib/touchable.ts），手机被控端也要留着这个入口 */
  const touchable = useTouchable();
  // 全屏、专注模式：标题栏没有了，画面上唯一常驻的入口是那颗悬浮球（见下面的 FloatingBall）
  const overlay = immersive || compact;

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 2400);
    return () => clearTimeout(timer);
  }, [toast]);

  // 自动把音画同步恢复回来时弹一条气泡（30 秒没操作、又确实有声音在放）
  useEffect(() => {
    s.onAutoSyncOn = () => setToast(t("session.avSyncAutoOn"));
    return () => { s.onAutoSyncOn = null; };
  }, [s]);

  // 第一次锁定鼠标时（自动模式里被控端隐藏光标、进入游戏模式）提示怎么放开：
  // 全屏时 Esc 发给了对方，指针也碰不到顶端叫出工具栏
  const pointerLocked = s.pointerLocked;
  const lockHinted = useRef(false);
  useEffect(() => {
    if (!pointerLocked || lockHinted.current) return;
    lockHinted.current = true;
    setToast(t("session.mouseLocked"));
  }, [pointerLocked]);

  // 三种显示模式互斥，菜单里三行按「专注 → 窗口 → 全屏」排，点哪个切到哪个，当前那个打勾
  const viewMode: "focus" | "window" | "fullscreen" = immersive ? "fullscreen" : compact ? "focus" : "window";
  const setViewMode = async (mode: "focus" | "window" | "fullscreen") => {
    if (mode === viewMode) return;
    setPage(null);
    // 离开全屏：先把原生窗口全屏退掉，再改标签栏的形态
    if (immersive && mode !== "fullscreen") {
      store.setImmersive(false);
      await applyFullscreen(false);
    }
    if (mode === "focus") {
      store.setChrome("compact");
    } else {
      store.setChrome("full");
      if (mode === "fullscreen") {
        store.setImmersive(true);
        await applyFullscreen(true);
      }
    }
    s.focus();
  };

  const typeClipboard = async () => {
    try {
      const text = await api.localClipboardText();
      if (!text) return setToast(t("session.noClipboard"));
      s.sendText(text);
      setToast(t("session.typed", { n: text.length }));
    } catch (e) {
      setToast(errorText(e));
    }
    s.focus();
  };

  const live = s.state === "live";
  // 过场是不是"还在等画面"：连接中、首帧没到，或者首帧刚上来还没稳住（建屏期间画面区域还会变几回，
  // 见 RemoteSession.firstStable）。这几种都不写尺寸、不摆横竖屏图标，文案只留球里那一句
  const waitingFrame = !live || !s.painted || !s.firstStable;
  // 同时看着好几个显示器（多屏）
  const showingAll = s.allDisplays && s.shown.length > 1;

  return (
    <div className={`session-view ${immersive ? "immersive" : ""}`}>
      {/* 全屏 / 专注模式没有标题栏，画面上唯一的常驻入口是那颗悬浮球（见下面的 FloatingBall）：
          右上角那颗「功能」按钮取消，免得同一张面板有两个入口、还压着画面。面板的关法不变：叉、点外面、Esc。
          专注模式把标题栏也收起来了，窗口上就没有能拖的地方（画面上的按下全发给对方）：拖动抓手挪进面板头一行，
          紧挨着关闭叉（见 ToolsMenu 的 drag），按住它由 Tauri 发起一次原生拖动（见 backend/tauri.ts 的 startDragging） */}
      {page !== null && (
        <ToolsMenu
          menuRef={menuRef}
          s={s}
          page={page}
          title={title}
          overlay={overlay}
          drag={compact && api.frame !== null}
          multi={multi}
          touchable={touchable}
          viewMode={viewMode}
          setViewMode={setViewMode}
          showingAll={showingAll}
          confirmDisconnect={confirmDisconnect}
          setConfirmDisconnect={setConfirmDisconnect}
          canRebuildScreen={canRebuildScreen}
          typeClipboard={typeClipboard}
          onFail={setToast}
          go={go}
          onClose={closeMenu}
        />
      )}


      <div
        // `turning`：换尺寸 / 重建画面时糊掉旧画面；首次连接（含重连）时也从一开始就糊上，
        // 一直盖到第一帧画面真的画上屏（见 RemoteSession.turning）
        className={`stage ${dropping ? "dropping" : ""} ${s.turning ? "turning" : ""}`}
        // 拖到画面上的文件（文件夹也行）：放进对方的剪贴板，在对方那里粘贴（见 files.ts）。桌面版的窗口里拖放由 Tauri 接管
        onDragOver={(e) => {
          if (api.kind !== "web" || !live || !e.dataTransfer.types.includes("Files")) return;
          e.preventDefault();
          e.dataTransfer.dropEffect = "copy";
          if (!dropping) setDropping(true);
        }}
        onDragLeave={(e) => {
          if (e.currentTarget === e.target) setDropping(false);
        }}
        onDrop={(e) => {
          if (api.kind !== "web" || !live) return;
          e.preventDefault();
          setDropping(false);
          const files = LocalFiles.fromDataTransfer(e.dataTransfer);
          if (files && s.offerFiles(files)) setToast(t("session.filesOffered"));
        }}
      >
        {/* 设置面板开着时不把键鼠交给远程画面：面板里的输入、Esc、Cmd+, 都留在自己这边 */}
        <CanvasHost s={s} interactive={s.state === "live" && !settingsPanelOpen} />
        {dropping && <div className="drop-hint">{t("session.dropFiles")}</div>}

        {/* 过场层：连接中（首次连接 / 重连，一直盖到第一帧上屏）、换尺寸、重建画面都用这一套——
            画面整个糊掉 + 一层深色玻璃，正中一颗玻璃球。
            这一层常驻挂载（进出都有过渡，收场时不会突然消失），`.on` 的时候才拦触摸。
            和 iOS 的 TurnOrb、Android 的 TurnOrb 是同一套观感与参数（见 styles.css 的 --turn-*） */}
        <div className={`turn-layer ${s.turning ? "on" : ""}`} aria-hidden={!s.turning}>
          <div className="turn-veil" />
          <div
            className="turn-orb"
            role="status"
            aria-live="polite"
            title={t("session.resizingHint")}
          >
            <div className="turn-rings">
              <span className="turn-ring outer" />
              <span className="turn-ring inner" />
              {/* 连接中还没有"要转去哪个方向"：不摆那张横竖屏图标，只留两颗轨道 */}
              {!waitingFrame && (
                <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8"
                     strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                  {s.resizingLandscape
                    ? <rect x="2.5" y="6.5" width="19" height="11" rx="2.6" />
                    : <rect x="6.5" y="2.5" width="11" height="19" rx="2.6" />}
                </svg>
              )}
            </div>
            {s.resizeSize && !waitingFrame && <div className="turn-size">{s.resizeSize}</div>}
            <div className="turn-label">
              {s.state !== "live"
                ? (s.state === "reconnecting" ? t("session.reconnecting") : t("session.connecting"))
                : waitingFrame
                  ? t("session.turnFirstFrame")
                  : s.rebuilding
                    ? t("session.rebuildFitting")
                    : t("session.turnFitting")}
            </div>
          </div>
          {/* 球下面原来还挂过两条小字（上次断开的原因、第几次重试）：等待期间把失败结论和
              重试计数挤到动画上，和球里那句"正在连接/等待画面"说的是同一件事，还会越叠越多。
              现在连接中只留球里那一句；原因只在真放弃时由下面的卡片说一次（见 connectTimeout） */}
        </div>

        {/* 连接中（connecting / reconnecting）不摆这张卡片：交给上面的过场层，一直盖到第一帧上屏 */}
        {(s.state === "closed" || s.state === "waiting") && (
          <div className="stage-overlay">
            {s.state === "closed" ? (
              <div className="overlay-card">
                <IconWarn size={28} />
                <div className="overlay-title">
                  {kicked ? t("session.kicked") : s.retries > 0 ? t("session.reconnectFailed") : t("session.lost")}
                </div>
                {kicked ? (
                  <div className="muted small">{t("session.kickedPairHint")}</div>
                ) : (
                  <div className="muted">{s.closedReason ? problemText(s.closedReason) : t("session.ended")}</div>
                )}
                {(needsPairing || kicked) && (
                  <input
                    className="pairing-input"
                    value={pairing}
                    inputMode="numeric"
                    autoComplete="off"
                    placeholder="000 000"
                    aria-label={t("connect.pairing")}
                    autoFocus={needsPairing}
                    onChange={(e) => setPairing(e.target.value.replace(/\D/g, "").slice(0, 6))}
                    onKeyDown={(e) => {
                      if (e.key === "Enter" && pairing.length === 6) s.pairWith(pairing);
                    }}
                  />
                )}
                <div className="overlay-actions">
                  {needsPairing ? (
                    <button className="primary-btn small" disabled={pairing.length !== 6} onClick={() => s.pairWith(pairing)}>
                      <IconRefresh size={16} />
                      {t("session.pairAndReconnect")}
                    </button>
                  ) : (
                    <button className="primary-btn small" onClick={() => s.reconnect()}>
                      <IconRefresh size={16} />
                      {t("session.reconnect")}
                    </button>
                  )}
                  {/* 被断开之后：配对码可能也被对方换过，直接重连会一直失败，这里留一条配对码的路 */}
                  {kicked && (
                    <button
                      className="ghost-btn"
                      disabled={pairing.length !== 6}
                      onClick={() => s.pairWith(pairing)}
                    >
                      {t("session.pairAndReconnect")}
                    </button>
                  )}
                  <button className="ghost-btn" onClick={() => closeTab(s.id)}>
                    {t("session.close")}
                  </button>
                </div>
              </div>
            ) : s.state === "waiting" ? (
              <div className="overlay-card">
                <span className="spinner large" />
                <div className="overlay-title">{t("session.waiting")}</div>
                <div className="muted small">{t("session.waitingHint")}</div>
                <div className="overlay-actions">
                  <button className="ghost-btn" onClick={() => closeTab(s.id)}>
                    {t("session.close")}
                  </button>
                </div>
              </div>
            ) : null}
          </div>
        )}

        {/* 画面顶部那一列提示：解锁摆在最上面（要用户动手的那两种带按钮），其余通知排在下面。
            画面还没出来（过场球还盖着）时整列都不摆：解锁失败、被控端采集的牢骚会直接压到
            球和那句"正在连接"上，同一件事被说三遍。等第一帧上屏、过场散了再摆，
            这时候的提示才是用户能动手处理的 */}
        {!waitingFrame && (
          <div className="top-stack">
            <UnlockStatus
              s={s}
              onAsk={(reason) => s.askUnlock(reason)}
              onRetry={(reason) => void s.retryUnlock(reason)}
            />
            {s.notice && (
              <div className="notice" onClick={() => s.dismissNotice()}>
                <IconWarn size={16} />
                <span>{noticeText(s.notice)}</span>
              </div>
            )}
          </div>
        )}
        {live && s.gamePaused && <div className="lock-hint">{t("session.clickToLock")}</div>}
        {s.remoteFiles && (
          <div className="files-bar">
            <span className="files-bar-text">
              {s.download
                ? t("session.downloading", {
                    pct: s.download.total > 0 ? Math.floor((s.download.done * 100) / s.download.total) : 0,
                  })
                : t("session.remoteFiles", {
                    n: s.remoteFiles.items.length,
                    names: s.remoteFiles.items
                      .slice(0, 3)
                      .map((i) => i.path[0])
                      .join("、")
                      .concat(s.remoteFiles.items.length > 3 ? "…" : ""),
                  })}
            </span>
            <button className="primary-btn small" disabled={s.download !== null} onClick={() => void s.downloadRemoteFiles()}>
              {t("session.download")}
            </button>
            <button className="ghost-btn small" disabled={s.download !== null} onClick={() => s.dismissRemoteFiles()}>
              ✕
            </button>
          </div>
        )}
        {toast && <div className="toast">{toast}</div>}
      </div>

      <UnlockDialog s={s} />

      {/* 全屏、专注模式：画面上只留这一个球，点开就是那张功能面板（和右上角那颗按钮同一张），再点收起。
          可以拖，位置记在本机。原先全屏是靠鼠标碰屏幕顶端把工具条唤出来的（.hot-edge + useToolbarReveal），
          现在统一走这颗球：入口一直看得见，也不用为刘海屏、系统菜单栏盖住顶端这些情况打补丁 */}
      {overlay && (
        <FloatingBall
          open={page !== null}
          title={page !== null ? t("session.collapseBar") : t("session.showBar")}
          onToggle={() => {
            if (page === null) openPanel();
            else setPage(null);
            s.focus();
          }}
        />
      )}
    </div>
  );
}

/**
 * 鼠标菜单：三种模式（点了马上生效，游戏模式马上锁定指针）、画面里有光标时显不显示本机光标、怎么放开鼠标；
 * 手指点过屏幕的会话里还有触摸方式（触屏 / 触摸板 / 自动，见 touch.ts）。
 * 被控端是手机时没有鼠标模式，这里只剩触摸方式。
 */
/** 鼠标模式 / 本机光标 / 触摸方式（原来是一个独立的「鼠标」菜单，现在内嵌进「输入」菜单） */
function MouseItems({ s, onClose }: { s: RemoteSession; onClose: () => void }) {
  const localCursor = useStore((st) => st.localCursor);
  const touchable = useTouchable();
  const touchMode = useStore((st) => st.touchMode);
  // 手机是被点的那一头：没有鼠标模式，也没有本机光标可放
  const hasMouse = s.hostPlatform !== "android" && s.hostPlatform !== "ios";
  const game = s.mouseMode === "game";
  return (
    <>
      {hasMouse && (
        <>
          {MOUSE_MODES.map((m) => {
            const Icon = MOUSE_ICONS[m];
            return (
              <button
                key={m}
                className={`dd-item mode ${s.mouseMode === m ? "active" : ""}`}
                onClick={() => {
                  // 在点击里换：游戏模式要马上锁定指针，浏览器只在用户操作里让锁定
                  s.setMouseMode(m);
                  onClose();
                }}
              >
                <Icon size={18} />
                <span>
                  {t(`mouse.${m}`)}
                  <span className="muted small block">{t(`mouse.${m}.hint`)}</span>
                </span>
              </button>
            );
          })}
          <div className="dd-sep" />
          <label className={`dd-item toggle ${game ? "disabled" : ""}`}>
            <span>
              {t("mouse.localCursor")}
              <span className="muted small block">{t(game ? "mouse.localCursor.game" : "mouse.localCursor.hint")}</span>
            </span>
            <input
              type="checkbox"
              className="switch"
              checked={localCursor}
              disabled={game}
              onChange={(e) => store.setLocalCursor(e.target.checked)}
            />
          </label>
        </>
      )}
      {touchable && (
        <>
          <div className="dd-sep" />
          <div className="dd-title pop-title">{t("touch.menu")}</div>
          {TOUCH_MODES.map((m) => (
            <button
              key={m}
              className={`dd-item mode ${touchMode === m ? "active" : ""}`}
              onClick={() => {
                // 换方式：正在按着的手势作废，本机画的指针先收起来（见 touch.ts）
                store.setTouchMode(m);
                onClose();
              }}
            >
              {m === "touch" ? <IconTouch size={18} /> : <IconTrackpad size={18} />}
              <span>
                {t(`touch.${m}`)}
                <span className="muted small block">{t(`touch.${m}.hint`)}</span>
              </span>
            </button>
          ))}
        </>
      )}
      {hasMouse && (
        <>
          <div className="dd-sep" />
          <div className="dd-foot muted small">{t("mouse.footer")}</div>
        </>
      )}
    </>
  );
}

/**
 * 菜单行里的说明入口：说明与常态信息收进标题后的 ⓘ（桌面端就是鼠标悬停看 title），
 * 菜单里只留一行标题 —— 和画质面板的 `Label` 同一套做法。
 * `warn` 为真时（声音采集失败、麦克风没准备好、同步还没测到偏移）那行提示照样显示：
 * 出了问题不能只藏在悬停里。
 */
function Hint({ text, hint, warn }: { text: string; hint?: string; warn?: boolean }) {
  return (
    <span className="dd-hint">
      <span className="dd-hint-line" title={hint ?? text}>
        <span className="ellipsis">{text}</span>
        {hint && <IconInfo size={12} />}
      </span>
      {warn && hint && <span className="muted small block">{hint}</span>}
    </span>
  );
}

function audioHint(s: RemoteSession): string {
  if (!s.audioEnabled) return t("audio.muted");
  // 被控端"无法采集声音"的提示全平台去掉了（见 session.ts 的 audioFailed）：菜单里只说声音状态和抖动缓冲
  const st = s.audio.stats;
  return st ? t("audio.jitter", { ms: Math.round(st.targetMs) }) : t("audio.remote");
}

/** 麦克风打开了、但声音没发过去（本机采集不了，或者对方现在接不了） */
function micProblem(s: RemoteSession): boolean {
  return s.micError !== null || (s.micEnabled && s.micState !== "ready");
}

function micHint(s: RemoteSession): string {
  if (s.micError !== null) return t(`mic.local.${s.micError}` as const);
  const device = s.hostPlatform === "windows" ? "Steam Streaming Microphone" : "Qhand Microphone";
  switch (s.micState) {
    case "noDevice":
      return t("mic.noDevice");
    case "steamMissing":
      return t("mic.steamMissing");
    case "preparing":
      return s.hostPlatform === "windows" ? t("mic.preparingSteam") : t("mic.preparing");
    case "setupFailed":
      return t("mic.setupFailed", { detail: s.micDetail ?? "—" });
    case "busy":
      return t("mic.busy");
    case "failed":
      return t("mic.failed", { device, detail: s.micDetail ?? "—" });
    default: {
      const hint = t(s.micLive ? "mic.live" : "mic.ready", { device });
      return s.hostPlatform === "mac" ? `${hint} ${t("mic.macPermission")}` : hint;
    }
  }
}

/** 防窥模式开着或者正在打开 */
function privacyActive(s: RemoteSession): boolean {
  return s.privacyState === "on" || s.privacyState === "starting";
}

/** 对方能开防窥模式（Windows 装了虚拟显示器驱动、Mac 允许了辅助功能，设置也允许） */
function privacyUsable(s: RemoteSession): boolean {
  return s.privacyState !== "unavailable" && s.privacyState !== "notAllowed";
}

/** 防窥模式现在怎么样。对方是 Mac 时不换虚拟显示器，开不了的原因也不一样 */
function privacyHint(s: RemoteSession): string {
  const mac = s.hostPlatform === "mac";
  switch (s.privacyState) {
    case "unavailable":
      return t(mac ? "privacy.unavailableMac" : "privacy.unavailable");
    case "notAllowed":
      return t("privacy.notAllowed");
    case "starting":
      return t(mac ? "privacy.startingMac" : "privacy.starting");
    case "on":
      return t("privacy.on");
    case "failed":
      return t("privacy.failed", { detail: s.privacyDetail ?? "—" });
    default:
      return t(mac ? "privacy.offMac" : "privacy.off");
  }
}

function syncHint(s: RemoteSession): string {
  if (!s.audioEnabled) return t("sync.needSound");
  const { skewMs, videoDelayMs, extraMs } = s.syncStats;
  if (skewMs === null) return t("sync.waiting");
  const skew = Math.round(skewMs);
  if (!s.avSync) return skew >= 0 ? t("sync.audioLate", { ms: skew }) : t("sync.videoLate", { ms: -skew });
  const before = skew >= 0 ? t("sync.wasAudioLate", { ms: skew }) : t("sync.wasVideoLate", { ms: -skew });
  // 缓冲档位会让声音一直多等它：说成「缓冲」而不是「在等画面」（多出来的正是吸收网络抖动的余量）
  if (extraMs > 0)
    return t(s.avBufferMs > 0 && extraMs <= s.avBufferMs + 10 ? "sync.buffered" : "sync.audioDelayed", {
      ms: Math.round(extraMs),
      before,
    });
  return t("sync.videoDelayed", { ms: Math.round(videoDelayMs), before });
}

/** 一级「声音与同步」那行右边的状态字：听没听、同步没同步、麦克风在不在说，一眼看全 */
function audioValue(s: RemoteSession, t: ReturnType<typeof useT>): string {
  if (!s.audioEnabled) return t("session.soundOff");
  const parts = [t("session.soundOn")];
  if (s.syncActive) parts.push(t("session.avSyncOn"));
  if (s.micEnabled) parts.push(t("session.micShort"));
  return parts.join(" · ");
}

function SwitcherItem({ s, active, onPick }: { s: RemoteSession; active: boolean; onPick: () => void }) {
  useSession(s);
  const title = useSessionTitle(s);
  return (
    <button className={`dd-item ${active ? "active" : ""}`} onClick={onPick}>
      <span className="dd-main">
        <span className={`dot ${s.state}`} />
        <span className="ellipsis">{title}</span>
      </span>
      <span className="tm-val ellipsis">{s.state === "live" ? fmtCode(s.code) : sessionStateText(s)}</span>
    </button>
  );
}

/**
 * 功能菜单：窗口模式那颗按钮（标题栏里）和全屏 / 专注模式那颗（画面右上）打开的是同一张。
 *
 * 结构照手机端来（见 android 的 PhoneSession.kt 的 MainMenu）：一级一行，带箭头的行进二级；
 * 二级就在这张面板里换内容 —— 不再像上一版那样每点一项又浮出一个小弹窗，
 * 一次只开一层，看着不叠。Esc 也是同一套语义：先退一级，再收起。
 */
type MenuPage =
  | "root"
  | "video"
  | "display"
  | "mouse"
  | "keyboard"
  | "audio"
  | "sessions";

type ToolsMenuProps = {
  menuRef: RefObject<HTMLDivElement | null>;
  s: RemoteSession;
  page: MenuPage;
  title: string;
  overlay: boolean;
  /** 头一行里要不要那颗拖动抓手（专注模式：标题栏收起来了，窗口上没地方拖） */
  drag: boolean;
  multi: boolean;
  touchable: boolean;
  viewMode: "focus" | "window" | "fullscreen";
  setViewMode: (m: "focus" | "window" | "fullscreen") => void;
  showingAll: boolean;
  confirmDisconnect: boolean;
  setConfirmDisconnect: (v: boolean) => void;
  canRebuildScreen: boolean;
  typeClipboard: () => void;
  onFail: (msg: string) => void;
  go: (p: MenuPage) => void;
  onClose: () => void;
};

/** 功能面板头上那行连接信息：只读数字，不占点击。
 *  和标题栏胶囊同一份数据（`useLiveStats`：一秒取一次、带迟滞，数字不会一直抖）。 */
function LiveInfo({ s }: { s: RemoteSession }) {
  const t = useT();
  const live = useLiveStats();
  if (s.state !== "live" || !live) return null;
  const route = t(live.lan ? "session.lan" : live.direct ? "session.direct" : "session.relayed");
  const items = [
    live.width > 0 ? `${live.width}×${live.height}` : null,
    `${live.fps} fps`,
    live.rtt == null ? null : `${live.rtt} ms`,
    live.kbps > 0 ? fmtKbps(live.kbps) : null,
    live.codec ? `${live.codec}${live.hw ? " · " + t("server.liveHw") : ""}` : null,
    route,
    live.syncMs != null ? `${t("server.liveSync")} ${live.syncMs} ms` : null,
  ].filter((x): x is string => x !== null);
  return (
    <div className="tm-live" title={t("server.live")}>
      {items.map((it) => (
        <span className="tm-live-i" key={it}>
          {it}
        </span>
      ))}
    </div>
  );
}

export function ToolsMenu({
  menuRef,
  s,
  page,
  title,
  overlay,
  drag,
  multi,
  touchable,
  viewMode,
  setViewMode,
  showingAll,
  confirmDisconnect,
  setConfirmDisconnect,
  canRebuildScreen,
  typeClipboard,
  onFail,
  go,
  onClose,
}: ToolsMenuProps) {
  const t = useT();
  const MouseIcon = MOUSE_ICONS[s.mouseMode];

  // 滚轮兜底：面板里的画质那一段（码率滑块、自适应分辨率那几行）以前只能去拖右侧滚动条——
  // 滑块、分段控件会把 wheel 吃掉，事件到不了外面那层滚动容器，滚轮就成了没反应。
  // 这里在面板根上接管：从事件目标往上找最近真的能滚的那一层，自己把它滚起来；
  // 滚到底了才放手（让它照常冒泡出去，别把整个页面的滚动一起锁死）。
  useEffect(() => {
    const el = menuRef.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      if (!e.deltaY) return;
      let node = e.target instanceof HTMLElement ? e.target : null;
      let box: HTMLElement | null = null;
      while (node && node !== el) {
        const oy = getComputedStyle(node).overflowY;
        if ((oy === "auto" || oy === "scroll") && node.scrollHeight > node.clientHeight + 1) {
          box = node;
          break;
        }
        node = node.parentElement;
      }
      // 目标本身不在滚动容器里（点空白、点头部）：退到这一页的滚动区
      box ??= el.querySelector<HTMLElement>(".tm-page, .tm-list");
      if (!box) return;
      const before = box.scrollTop;
      box.scrollTop = before + e.deltaY;
      if (box.scrollTop !== before) e.preventDefault();
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, [menuRef]);

  // 二级页的标题就是返回按钮上那行字：点它退回一级
  const pageTitle: Record<Exclude<MenuPage, "root">, string> = {
    video: t("quality.title"),
    display: t("session.switchDisplay"),
    mouse: t("session.mouseTouch"),
    keyboard: t("session.keyboardInput"),
    audio: t("session.audioSync"),
    sessions: t("session.switchSession"),
  };

  // 显示模式：三种互斥，做成头一行右侧三颗纯图标（不写字、不画框），当前那个点亮；
  // 和设备名、拖动抓手、关闭叉排在同一行，顺序从左到右：设备名 · 三颗图标 · 抓手 · 叉
  // 图标 18px / 按钮 34px：这排主要是手指在触摸屏上点，别按鼠标 15px 的尺寸给
  const viewModes = [
    { id: "focus" as const, icon: <IconCompact size={18} />, label: t("view.focusName") },
    { id: "window" as const, icon: <IconRestoreBar size={18} />, label: t("view.windowName") },
    { id: "fullscreen" as const, icon: <IconExpand size={18} />, label: t("session.fullscreen") },
  ];

  return (
    // `overlay`：全屏 / 专注模式没有标题栏，卡片改从画面顶端 12px 处落下（见 styles.css 的 .tools-menu.overlay）
    <div className={`tools-menu ${overlay ? "overlay" : ""}`} role="menu" ref={menuRef}>
      {/* 头一行常驻：连的是哪台 + 显示模式 + 拖动抓手（专注模式）+ 关闭。
          连没连上不在这儿另点一颗圆点：标题栏那颗「在线」胶囊里就是状态，点开还有全部实时数字 */}
      <div className="tm-head">
        <span className="tm-host ellipsis">{title}</span>
        <div className="tm-modes" role="group" aria-label={t("session.viewMode")}>
          {viewModes.map((m) => (
            <button
              key={m.id}
              className={`tm-mode ${viewMode === m.id ? "active" : ""}`}
              aria-pressed={viewMode === m.id}
              aria-label={m.label}
              title={m.label}
              onClick={() => void setViewMode(m.id)}
            >
              {m.icon}
            </button>
          ))}
        </div>
        {drag && api.frame && (
          <button
            className="tm-grip"
            title={t("session.dragWindow")}
            aria-label={t("session.dragWindow")}
            onPointerDown={(e) => {
              if (e.button !== 0) return;
              e.preventDefault();
              void api.frame?.startDragging();
            }}
          >
            <IconGrip size={18} />
          </button>
        )}
        <button className="tm-close" onClick={onClose} aria-label={t("session.closeMenu")} title={t("session.closeMenu")}>
          <IconClose size={18} />
        </button>
      </div>
      {/* 设备名下面这一行：这条连接现在什么样（帧率、延迟、码率、分辨率、编码、通路、音画同步）。
          原来这些数字在标题栏那颗「在线」胶囊点开的那张服务器详情卡里，卡已取消，数字挪到这儿——
          看画面质量时顺手就在同一块面板里，不用再去点别处。只在首页写，二级页自己占满了 */}
      {page === "root" && <LiveInfo s={s} />}
      {/* 换内容的那一层：key 跟着 page 走，React 才会把节点换掉，CSS 才有得动画 */}
      <div className="tm-body" key={page}>
      {page === "root" ? (
        <>
          <div className="tm-list">
            {/* 画面和声音是最常开的两页，排在最上面一组：画质之后紧跟声音，
                其余（输入、显示器、会话）都在下面那组里 */}
            <MenuLink icon={<IconSparklesTV size={17} />} label={t("quality.title")} onClick={() => go("video")} />
            {/* 声音的三件事（放不放声音、要不要和画面对齐、同步缓冲多少）都收在这一页，一级只留一行带状态 */}
            <MenuLink
              icon={s.audioEnabled ? <IconVolume size={17} /> : <IconVolumeOff size={17} />}
              label={t("session.audioSync")}
              value={audioValue(s, t)}
              onClick={() => go("audio")}
            />
            <div className="dd-sep" />
            <MenuLink
              icon={<MouseIcon size={17} />}
              label={t("session.mouseTouch")}
              value={t(`mouse.${s.mouseMode}`)}
              onClick={() => go("mouse")}
            />
            {/* 键盘与输入：触摸键盘、Ctrl/Command 对调、剪贴板都归在这一页（剪贴板往对方机器里"打字"，同属输入） */}
            <MenuLink
              icon={<IconKeyboard size={17} />}
              label={t("session.keyboardInput")}
              value={s.clipboardSync ? t("session.clipSync") : undefined}
              onClick={() => go("keyboard")}
            />
            {/* 防窥模式不再进二级页：这一行本身就是开关，右边点了就切；状态和开不了的原因在悬停提示里 */}
            {s.privacyState !== null && (
              <label className={`dd-item toggle ${privacyUsable(s) ? "" : "disabled"}`} title={privacyHint(s)}>
                <span className="dd-label">
                  {privacyActive(s) ? <IconEyeSlash size={17} /> : <IconEye size={17} />}
                  {t("session.privacy")}
                </span>
                <input
                  type="checkbox"
                  className="switch"
                  checked={privacyActive(s)}
                  disabled={!privacyUsable(s)}
                  onChange={(e) => s.setPrivacy(e.target.checked)}
                />
              </label>
            )}
            {s.displays.length > 1 && (
              <MenuLink
                icon={<IconMonitor size={17} />}
                label={t("session.switchDisplay")}
                value={showingAll ? t("session.allDisplays") : t("session.display", { n: s.currentDisplay + 1 })}
                onClick={() => go("display")}
              />
            )}
            {overlay && multi && (
              <MenuLink icon={<IconGrid size={17} />} label={t("session.switchSession")} onClick={() => go("sessions")} />
            )}
            <div className="dd-sep" />
            {canRebuildScreen && (
              <button
                className="dd-item"
                onClick={() => {
                  s.sendSystem("restartCapture");
                  // 过场跟着这条命令一起挂上：被控端重启采集这段时间画面本来就是断的
                  s.rebuildCaptureHint();
                  onClose();
                  s.focus();
                }}
              >
                <span className="dd-label">
                  <IconRestart size={17} />
                  {t("session.restartCapture")}
                </span>
              </button>
            )}
            {/* 断开是对会话的破坏性操作：先变成确认态，再点一次才真的断开 */}
            <button
              className={`dd-item ${confirmDisconnect ? "danger" : ""}`}
              onClick={() => {
                if (!confirmDisconnect) {
                  setConfirmDisconnect(true);
                  return;
                }
                onClose();
                closeTab(s.id);
              }}
            >
              <span className="dd-label">
                <IconLogout size={17} />
                {t(confirmDisconnect ? "session.disconnectConfirm" : "session.disconnect")}
              </span>
            </button>
          </div>
        </>
      ) : (
        <>
          <button className="tm-back" onClick={() => go("root")}>
            <IconChevron size={15} className="tm-back-arrow" />
            <span className="ellipsis">{pageTitle[page]}</span>
          </button>
          <div className="dd-sep" />
          <div className="tm-page">
            {page === "video" && <QualityPanel s={s} embed onClose={onClose} />}
            {page === "display" && <DisplayItems s={s} showingAll={showingAll} onClose={onClose} onFail={onFail} />}
            {page === "mouse" && <MouseItems s={s} onClose={onClose} />}
            {page === "keyboard" && (
              <KeyItems s={s} touchable={touchable} onClose={onClose} typeClipboard={typeClipboard} />
            )}
            {page === "audio" && <AudioItems s={s} />}
            {page === "sessions" && (
              <div className="tm-list">
                <SessionsItems current={s} onClose={onClose} />
              </div>
            )}
          </div>
        </>
      )}
      </div>
    </div>
  );
}

/** 一级里「进下一级」的一行：左边图标和名字，右边是现在的状态字和箭头。
 *  右边那一列宽度固定（见 styles.css 的 --tm-row-tail）：取值靠右、箭头再靠右，
 *  有没有取值、取值长短都不影响箭头的横坐标，所有箭头落在同一条竖线上。
 *  取值用次要色但和左边的名字同字号（13px），一二级看起来是同一张表里的两栏，不是大小两档字 */
function MenuLink({
  icon,
  label,
  value,
  onClick,
}: {
  icon: ReactNode;
  label: string;
  value?: string;
  onClick: () => void;
}) {
  return (
    <button className="dd-item tm-link" onClick={onClick}>
      <span className="dd-label">
        {icon}
        {label}
      </span>
      <span className="tm-tail">
        {value && (
          <span className="tm-val ellipsis" title={value}>
            {value}
          </span>
        )}
        <IconChevron size={14} />
      </span>
    </button>
  );
}

/** 显示屏（二级页）：点一个只看它；在新窗口里那一路就切到那个窗口 */
function DisplayItems({
  s,
  showingAll,
  onClose,
  onFail,
}: {
  s: RemoteSession;
  showingAll: boolean;
  onClose: () => void;
  onFail: (msg: string) => void;
}) {
  const t = useT();
  return (
    <>
      <div className="tm-list">
        {s.displays.map((d) => {
          const popped = s.isPopped(d.index);
          const canPop = s.canPopOut(d.index);
          return (
            <div key={d.index} className="dd-row">
              <button
                className={`dd-item ${(showingAll ? s.shown.includes(d.index) : d.index === s.currentDisplay) ? "active" : ""}`}
                onClick={() => {
                  if (popped) {
                    onClose();
                    s.focusPopout(d.index);
                    return;
                  }
                  s.selectDisplay(d.index);
                  onClose();
                }}
              >
                <span>
                  {t("session.display", { n: d.index + 1 })}
                  {d.primary ? t("session.primary") : ""}
                  {popped && <span className="muted small block">{t("session.inWindow")}</span>}
                </span>
                <span className="tm-val ellipsis">
                  {d.width}×{d.height}
                </span>
              </button>
              {(popped || canPop) && (
                // 放到单独的窗口里 / 放回来（要在点击里开窗口：浏览器只在用户操作里让开）
                <button
                  className="dd-icon"
                  title={popped ? t("session.popIn") : t("session.popOut")}
                  aria-label={popped ? t("session.popIn") : t("session.popOut")}
                  onClick={() => {
                    if (popped) {
                      s.dockDisplay(d.index);
                      onClose();
                    } else {
                      if (!s.popOut(d.index)) {
                        onFail(t("session.popOutFailed"));
                        return;
                      }
                      onClose();
                    }
                  }}
                >
                  {popped ? <IconPopIn size={16} /> : <IconPopOut size={16} />}
                </button>
              )}
            </div>
          );
        })}
      </div>
      {s.canShowAll && (
        <>
          <div className="dd-sep" />
          <label className="dd-item toggle">
            <span>
              {t("session.showAll")}
              <span className="muted small block">{t("session.showAllHint")}</span>
              {s.displays.length > s.maxStreams && (
                <span className="muted small block">{t("session.showAllLimit", { n: s.maxStreams })}</span>
              )}
            </span>
            <input
              type="checkbox"
              className="switch"
              checked={s.allDisplays}
              onChange={(e) => {
                s.setAllDisplays(e.target.checked);
                s.focus();
              }}
            />
          </label>
          <div className="dd-foot muted small">{t("session.popOutHint")}</div>
        </>
      )}
    </>
  );
}

/** 键盘与输入（二级页）：快捷键做成按钮一眼看全；Mac 被控端还有 Ctrl / ⌘ 互换；触摸屏能叫出软键盘 */
function KeyItems({
  s,
  touchable,
  onClose,
  typeClipboard,
}: {
  s: RemoteSession;
  touchable: boolean;
  onClose: () => void;
  typeClipboard: () => void;
}) {
  const t = useT();
  return (
    <>
      {s.hostActions.length > 0 ? (
        // 手机：系统操作（返回、主页……），对方列出了哪些就显示哪些
        <div className="dd-btns col">
          {s.hostActions.map((a) => (
            <button
              key={a}
              className="dd-btn"
              title={t(`action.${a}` as const)}
              onClick={() => {
                s.sendSystem(a);
                onClose();
              }}
            >
              {t(`action.${a}` as const)}
            </button>
          ))}
        </div>
      ) : (
        // 桌面：一行一个。三列挤着摆时「Command + Option + Esc 强制退出」这种整句会被省略号
        // 切成「Command + Opt…」，看不出是哪一组键，等于列了也没法认
        <div className="dd-btns col">
          {combosFor(s.hostPlatform, s.hostOs).map((c) => (
            <button
              key={c.label}
              className="dd-btn"
              title={t(c.label)}
              onClick={() => {
                s.sendCombo(c.keys);
                onClose();
              }}
            >
              {t(c.label)}
            </button>
          ))}
        </div>
      )}
      {s.hostPlatform === "mac" && (
        <>
          <div className="dd-sep" />
          <label className="dd-item toggle">
            <span>{t("session.swapCtrlCommand")}</span>
            <input
              type="checkbox"
              className="switch"
              checked={s.swapCtrlCommand}
              onChange={(e) => {
                s.setSwapCtrlCommand(e.target.checked);
                s.focus();
              }}
            />
          </label>
        </>
      )}
      {touchable && (
        <>
          <div className="dd-sep" />
          {/* 触摸屏没有实体键盘：画面不是输入框，系统键盘不会自己弹出来，只能从这里打开 */}
          <label className="dd-item toggle">
            <Hint text={t("session.typing")} hint={t("session.typingHint")} />
            <input
              type="checkbox"
              className="switch"
              checked={s.keypadOpen}
              onChange={(e) => {
                // 键位焦点要交给软键盘的输入框，所以这里不走 onClose（它会把焦点还给画面）
                if (e.target.checked) s.openKeyboard();
                else s.closeKeyboard();
              }}
            />
          </label>
        </>
      )}
      {/* 剪贴板归到这一页：往对方机器里"打字"和键盘是同一件事，一级不再单占一行。
          同步是双向的（两边复制都能过），旁边那颗是把本机剪贴板当键盘输入发过去 */}
      <div className="dd-sep" />
      <div className="dd-title pop-title">{t("session.clipboard")}</div>
      <label className="dd-item toggle">
        <Hint
          text={t("session.clipSync")}
          hint={`${t(api.kind === "web" ? "session.clipSyncHintWeb" : "session.clipSyncHint")} · ${
            t(api.kind === "web" ? "session.clipFilesHintWeb" : "session.clipFilesHint")
          }`}
        />
        <input
          type="checkbox"
          className="switch"
          checked={s.clipboardSync}
          onChange={(e) => s.setClipboardSync(e.target.checked)}
        />
      </label>
      <button
        className="dd-item"
        onClick={() => {
          onClose();
          void typeClipboard();
        }}
      >
        <Hint text={t("session.clipType")} hint={t("session.clipTypeHint")} />
      </button>
    </>
  );
}

/** 声音与同步（二级页）：听 → 对齐 → 缓冲 → 说，一条线走完。
 *  一级里只留一行入口（右边写现在的状态），不再把「放不放声音」单独摆在主栏——
 *  放声音、开同步、调缓冲本来是同一个决定，分两处反而要多点一次才找得到。 */
function AudioItems({ s }: { s: RemoteSession }) {
  const t = useT();
  const hasMic = (s.micState !== null && s.micState !== "unsupported") || s.muteLocal !== null;
  return (
    <>
      <label className="dd-item toggle">
        <Hint text={t("session.playSound")} hint={audioHint(s)} warn={s.audioEnabled && s.audioError !== null} />
        <input
          type="checkbox"
          className="switch"
          checked={s.audioEnabled}
          onChange={(e) => s.setAudioEnabled(e.target.checked)}
        />
      </label>
      {/* 同步紧贴着声音开关：要不要和画面对齐，是开了声音之后紧接着的下一个决定 */}
      <label className={`dd-item toggle ${s.audioEnabled ? "" : "disabled"}`}>
        <Hint
          text={t("session.avSync")}
          hint={`${t("session.avSyncHint")} · ${syncHint(s)}`}
          warn={s.audioEnabled && s.avSync && s.syncStats.skewMs === null}
        />
        <input
          type="checkbox"
          className="switch"
          checked={s.avSync}
          disabled={!s.audioEnabled}
          onChange={(e) => s.setAvSync(e.target.checked)}
        />
      </label>
      {/* 档位只在开着同步（且真的在放声音）时出现——关着的时候这个值是被忽略的 */}
      {s.audioEnabled && s.avSync && (
        <div className="dd-item dd-col">
          <Hint text={t("session.avBuffer")} hint={t("session.avBufferHint")} />
          <div className="segmented">
            {BUFFER_LEVELS.map((ms) => (
              <button key={ms} className={s.avBufferMs === ms ? "active" : ""} onClick={() => s.setAvBufferMs(ms)}>
                {ms === 0 ? t("session.avBufferOff") : t("session.avBufferLevel", { ms })}
              </button>
            ))}
          </div>
        </div>
      )}
      {hasMic && (
        <>
          <div className="dd-sep" />
          {s.micState !== null && s.micState !== "unsupported" && (
            <>
              <div className="dd-title pop-title">{t("session.mic")}</div>
              <label className="dd-item toggle">
                <Hint text={t("mic.send")} hint={micHint(s)} warn={micProblem(s)} />
                <input
                  type="checkbox"
                  className="switch"
                  checked={s.micEnabled}
                  onChange={(e) => s.setMicEnabled(e.target.checked)}
                />
              </label>
            </>
          )}
          {/* 被控端是 macOS 14.2 以上才有这一项（它自己在 hello 之后会说）：没有就不显示这一行 */}
          {s.muteLocal !== null && (
            <label className="dd-item toggle">
              <Hint text={t("muteLocal.toggle")} hint={t("muteLocal.hint")} />
              <input
                type="checkbox"
                className="switch"
                checked={s.muteLocal === true}
                onChange={(e) => s.setMuteLocal(e.target.checked)}
              />
            </label>
          )}
        </>
      )}
    </>
  );
}

/** 切换连接（二级页）：全屏时标签栏收起来了，从这里换 */
function SessionsItems({ current, onClose }: { current: RemoteSession; onClose: () => void }) {
  const sessions = useStore((st) => st.sessions);
  return (
    <>
      {sessions.map((x) => (
        <SwitcherItem
          key={x.id}
          s={x}
          active={x === current}
          onPick={() => {
            onClose();
            store.setView(x.id);
          }}
        />
      ))}
    </>
  );
}
