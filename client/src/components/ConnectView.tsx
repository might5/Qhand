// 新建连接标签（首页）：左右两栏——「远程」（连接过的电脑）与「附近」（同一局域网设备）。
//
// 布局（v2.1）：顶部一条工具条（每栏几列 + 添加设备），下面两栏并排、各带标题图标和折叠按钮；
// 每台设备是一张大卡（封面 + 名称），封面按「真壁纸 → 画面 → 渐变」自动挑，见 components/Cover。
// 「添加设备」不再是首页上摊开的一条输入行，而是一颗「+」点开的中央弹窗：控制码、局域网地址、
// 配对码、解锁密码一次填完，提交后弹窗等结果——连上了就收起，报错就留在原地显示原因。
//
// 输入的内容不再放 store 的 Draft 里：填一半关掉就等于放弃，不留草稿。Draft 仍由 openSession 建。
import { useEffect, useRef, useState } from "react";
import {
  api,
  toProblem,
  type LanDevice,
  type Problem,
  type QualitySettings,
  type SavedDevice,
} from "../lib/api";
import { closeTab, fmtCode, forgetDevice, openSession, renameDevice, restoreDevice, setDevicePairing } from "../lib/actions";
import { canConnect, deviceKey, deviceTitle, matchDevice, relativeTime } from "../lib/devices";
import { getLang, useT } from "../lib/i18n";
import { forgetSeen, restoreSeen, seenLan, useLanSeen, type LanSeen } from "../lib/lanSeen";
import { problemText, sessionStateText } from "../lib/messages";
import { bestCodec } from "../lib/codec";
import { defaultQuality } from "../lib/conn-defaults";
import { HOME_COLS, readCols, writeCols, type HomeCols } from "../lib/home";
import type { RemoteSession } from "../lib/session";
import { forgetPassword, passwordStored, savePassword } from "../lib/unlock";
import { store, useSession, useStore, type HomeAlert } from "../lib/store";
import { paperKey } from "../lib/wallpaper";
import { Cover, coverLabelKey, nextCover, readCover, writeCover, type CoverKind } from "./Cover";
import {
  IconBolt,
  IconChevron,
  IconClose,
  IconCopy,
  IconGrid,
  IconKey,
  IconLock,
  IconLogout,
  IconMonitor,
  IconMore,
  IconPencil,
  IconPlus,
  IconNearby,
  IconSearch,
  IconWarn,
} from "./Icons";
import { Popover } from "./Popover";

const sleep = (ms: number) => new Promise<void>((r) => window.setTimeout(r, ms));

// 两栏永远左右并排（手机屏也不改成上下摆）：挤的时候只把「附近」栏收窄、卡片缩小；
// 手机上「附近」栏干脆只占一颗胶囊按钮的宽度，点开才在两栏下面摊开列表。
/** 当前窗口宽度允许多少列（用户选的值是上限，放不下只降渲染，不改他选的值） */
function allowedCols(width: number): number {
  if (width < 520) return 1;
  if (width < 1100) return 2;
  if (width < 1400) return 3;
  return 4;
}

/** 窗口宽度（跟着 resize 变）：宽度定了列数上限，也定了两栏是并排还是上下摆 */
function useViewportWidth(): number {
  const [w, setW] = useState(() => window.innerWidth);
  useEffect(() => {
    const on = () => setW(window.innerWidth);
    window.addEventListener("resize", on);
    return () => window.removeEventListener("resize", on);
  }, []);
  return w;
}

export function ConnectView() {
  const t = useT();
  const draft = useStore((s) => s.draft);
  const server = useStore((s) => s.server);
  const devices = useStore((s) => s.devices);
  const decoders = useStore((s) => s.decoders);
  const lan = useLanDiscovery();

  /** 每栏几列（本机偏好，见 lib/home） */
  const [cols, setCols] = useState<HomeCols>(() => readCols());
  /** 「+」点开的添加设备弹窗 */
  const [add, setAdd] = useState(false);
  /** 「▦」点开的每栏几列浮层（效果图是一颗按钮点开选，不是摊开成一排） */
  const [dens, setDens] = useState(false);
  /** 手机屏下「附近」栏默认只占一颗胶囊的宽，点开才在右栏里摊开列表 */
  const [nearOpen, setNearOpen] = useState(false);
  const width = useViewportWidth();
  /** 手机屏：两栏照旧并排，但右栏只占一颗胶囊的宽度，左栏卡片跟着缩（见 styles.css 的 .nt-near-toggle） */
  const narrow = width <= 520;
  /** 手机屏展开「附近」时：左栏「远程」折叠成一颗胶囊，整宽让给「附近」列表 */
  const foldRemote = narrow && nearOpen;

  // 新建连接标签总是有的时候才显示这一页；万一没有（例如状态不一致），补一个
  useEffect(() => {
    if (!draft) store.newTab();
  }, [draft]);

  if (!draft) return null;

  // 还不知道对方支持什么：先按本机能解码的选，连上后会按双方都支持的重新选（见 RemoteSession.fitCodec）
  const codec = bestCodec(decoders);
  const quality = defaultQuality(codec, decoders);
  const online = server.state === "connected";
  const effCols = Math.min(cols, allowedCols(width));

  /** 我的设备：画质按设置里的「连接默认」走（连着的时候在悬浮条里临时调，只对那一次有效） */
  const openDevice = (d: SavedDevice) => void openSession(d.code, quality);

  const pickCols = (n: HomeCols) => {
    setCols(n);
    writeCols(n);
  };

  return (
    <div className="newtab">
      {/* 一级标题只留给读屏：面上只有一条工具条和两栏设备 */}
      <h1 className="nt-sr">{t("connect.title")}</h1>
      <div className="nt-wrap nt-home">
        {/* 两栏：远程 / 附近。一律左右并排，窗口窄了只收窄「附近」栏、卡片跟着缩小 */}
        <div className="nt-cols" style={{ "--cols": effCols } as React.CSSProperties}>
          {/* 手机屏展开「附近」时，左栏折叠成一颗胶囊，宽度全让给右栏的「附近」列表 */}
          <section className={`nt-col ${foldRemote ? "folded" : ""}`}>
            <div className="nt-col-head">
              {foldRemote ? (
                // 折叠态：只剩一颗胶囊，点它把「远程」栏放回来（「附近」随之收起）
                <button
                  className="nt-near-toggle nt-fold-toggle"
                  aria-expanded={false}
                  aria-label={t("home.remote")}
                  title={t("home.remote")}
                  onClick={() => setNearOpen(false)}
                >
                  <IconMonitor size={14} />
                  <span>{t("home.remote")}</span>
                  {devices.length > 0 && <span className="count">{devices.length}</span>}
                  <span className="chev">
                    <IconChevron size={12} />
                  </span>
                </button>
              ) : (
              <span className="nt-col-title">
                <IconMonitor size={14} />
                <span>{t("home.remote")}</span>
                {devices.length > 0 && <span className="count">{devices.length}</span>}
              </span>
              )}
              {!foldRemote && (
              <>
              <span className="nt-col-tools">
                {/* 每栏几列：只有这一颗圆钮（▦），点开才选 1/2/3/4——效果图就是这么一颗 */}
                <button
                  className={`nt-dens ${dens ? "open" : ""}`}
                  aria-haspopup="true"
                  aria-expanded={dens}
                  title={t("home.cols")}
                  aria-label={t("home.cols")}
                  onClick={() => setDens((v) => !v)}
                >
                  <IconGrid size={15} />
                </button>
                <button
                  className={`nt-add ${add ? "open" : ""}`}
                  aria-label={t("home.addTitle")}
                  aria-expanded={add}
                  title={t("home.addTitle")}
                  onClick={() => setAdd((v) => !v)}
                >
                  <IconPlus size={15} />
                </button>
              </span>
              {dens && (
                <>
                  {/* 点空白处收起，和弹窗同一套手势 */}
                  <div className="nt-dens-scrim" onClick={() => setDens(false)} />
                  <div className="dens-pop" role="group" aria-label={t("home.cols")}>
                    {HOME_COLS.map((n) => (
                      <button
                        key={n}
                        className={`db ${n === cols ? "on" : ""}`}
                        aria-pressed={n === cols}
                        title={t("home.colsN", { n })}
                        aria-label={t("home.colsN", { n })}
                        onClick={() => {
                          pickCols(n);
                          setDens(false);
                        }}
                      >
                        <span className="dens-ico" data-n={n}>
                          {Array.from({ length: n }, (_, i) => (
                            <span key={i} />
                          ))}
                        </span>
                      </button>
                    ))}
                  </div>
                </>
              )}
              </>
              )}
            </div>
            {/* 折叠态左栏没有设备列表，密度 / 新建入口一并收起 */}
            {!foldRemote && <MyDevicesPanel onOpen={openDevice} busy={add} online={online} />}
          </section>

          <section className={`nt-col nt-col-near ${narrow && !nearOpen ? "collapsed" : ""}`}>
            {!foldRemote && (
            <div className="nt-col-head">
              {/* 手机屏：右栏只占一颗胶囊的宽度（和设备并排，绝不改成上下摆），点开才摊列表 */}
              {narrow ? (
                <button
                  className={`nt-near-toggle ${nearOpen ? "open" : ""}`}
                  aria-expanded={nearOpen}
                  title={t("home.near")}
                  onClick={() => setNearOpen((v) => !v)}
                >
                  <span className="nt-near-glyph">
                    <IconNearby size={11} />
                  </span>
                  <span>{t("home.near")}</span>
                  {lan.found.length > 0 && <span className="count">{lan.found.length}</span>}
                  <span className="chev">
                    <IconChevron size={12} />
                  </span>
                </button>
              ) : (
                <span className="nt-col-title">
                  <span className="nt-near-glyph">
                    <IconNearby size={11} />
                  </span>
                  <span>{t("home.near")}</span>
                  {lan.found.length > 0 && <span className="count">{lan.found.length}</span>}
                </span>
              )}
            </div>
            )}
            {/* 「附近」的设备只在展开时显示，而且就摊在右栏里——不往两栏下面搬 */}
            {(!narrow || nearOpen) && <LanPanel discovery={lan} busy={add} quality={quality} />}
          </section>
        </div>
      </div>

      {add && <AddDialog quality={quality} online={online} onClose={() => setAdd(false)} />}
      {/* 同一句话再在页面上浮一下：视线停在卡片上时容易错过面板下面那条（见 lib/actions 的 sayHome） */}
      <HomeToast />
    </div>
  );
}

/**
 * 首页浮一下的那句提示（见 lib/actions 的 sayHome）：2.4 秒后自己消失。
 * 设备面板下面那条错误条留在原地等用户看，这里只是把注意力拉过去一下
 */
function HomeToast() {
  const t = useT();
  const toast = useStore((s) => s.homeToast);
  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => store.setHomeToast(null), 2400);
    return () => clearTimeout(timer);
  }, [toast]);
  if (!toast) return null;
  return (
    <div className={`nt-toast ${toast.kind}`} role="status">
      <IconWarn size={15} />
      <span>{homeAlertText(toast, t)}</span>
    </div>
  );
}

/** 首页要说给用户的那句话：busy / gone 是固定说法，连不上的原因跟着语言走（见 lib/store 的 HomeAlert） */
function homeAlertText(alert: HomeAlert, t: ReturnType<typeof useT>): string {
  if (alert.kind === "busy") return t("devices.busyHint");
  if (alert.kind === "gone") return t("devices.goneHint");
  return problemText(alert.problem);
}

/**
 * 局域网发现（见 Rust 的 `lan` 模块）。
 *
 * 发现一直在后台跑：订阅挂在这一层（`ConnectView`）上，两栏同时显示，发现不会重来。
 * 连它们不过服务器：点一下先用 `lan_resolve` 问出地址（发现到的那份可能是上一轮公告的端口），
 * 再把地址填进 `connect` 的 `lan`（见 `lib/actions` 的 `OpenOptions.lan`）。
 * 网页版没有发现（`api.lan` 为空），只能填地址。
 */
function useLanDiscovery() {
  const saved = useStore((s) => s.devices);
  const [found, setFound] = useState<LanDevice[]>([]);
  /** 上一次点设备的结局（写在栏底下，见 LanPanel）：不只是一句 resolve 的错 */
  const [failure, setFailure] = useState<LanFailure | null>(null);
  /** 正在问地址的那一个（问的过程里先置灰，免得连点两下） */
  const [asking, setAsking] = useState<string | null>(null);
  /**
   * 正在连的那一个：从问完地址一直亮到这次连接出结果（局域网最长 dial + boot + 握手十几秒）。
   * 以前置灰只跟着 asking，`openSession` 一发起就收掉了，栏上什么都不动，只有标签栏那颗小转圈一闪
   */
  const [connecting, setConnecting] = useState<string | null>(null);
  const lan = api.lan;

  // 进这一页：先读一次，再催一轮（等下一轮公告要好几秒，见 Rust 的 lan_refresh）
  useEffect(() => {
    if (!lan) return;
    let alive = true;
    lan.devices().then(
      (list) => alive && setFound(list),
      () => {},
    );
    void lan.refresh().catch(() => {});
    const off = lan.onChanged((list) => setFound(list));
    return () => {
      alive = false;
      off();
    };
  }, [lan]);

  /** 连过去：`id` 交给 Rust 解成地址（本来就是地址的原样返回）；配过对的沿用它的控制码，标签并到那台设备上 */
  const connect = async (id: string, fallback: string, name: string, os: string, quality: QualitySettings) => {
    if (!lan || asking || connecting) return;
    setAsking(id);
    setFailure(null);
    try {
      const addr = (await lan.resolve(id)) ?? fallback;
      const paired = saved.find((s) => s.hostKey?.toLowerCase().startsWith(id));
      // 地址问到了：接着这次连接要等真结果，行上的"连接中"交给 connecting 亮到出结果为止
      setAsking(null);
      setConnecting(id);
      // report: "panel"：结局只写在栏底下，别再让首页错误条和浮字各说一遍（同一件事报三次）
      const out = await openSession(paired?.code ?? addr, quality, {
        lan: { addr, name, os },
        report: "panel",
      });
      // 口径：只收连接成功过的——握过手才记进「附近」的存档，之后发现层过期也不消失（见 lib/lanSeen）
      if (out.kind === "connected") seenLan(id, name, os, addr);
      // 连不上 / 要配对码：原因照抄到栏底下，别只在首页浮一下就没了（配对码那条还会开一个会话标签）
      if (out.kind === "failed" || out.kind === "pairing") setFailure({ kind: "problem", problem: out.problem });
      else if (out.kind === "busy") setFailure({ kind: "busy" });
      else if (out.kind === "gone") setFailure({ kind: "gone" });
    } catch (e) {
      setFailure({ kind: "resolve", text: problemText(toProblem(e)) });
    } finally {
      setAsking(null);
      setConnecting(null);
    }
  };

  return {
    supported: !!lan,
    found,
    failure,
    dismissFailure: () => setFailure(null),
    asking,
    connecting,
    connect,
  };
}

/** 「附近」栏里一次点击的结局：都要落成栏底那句人话（见 LanPanel） */
type LanFailure =
  /** 连地址都没问出来（lan_resolve 失败）：只有一句话 */
  | { kind: "resolve"; text: string }
  /** 连接失败 / 对方要配对码：存类型化的 Problem，切换语言时文字跟着变 */
  | { kind: "problem"; problem: Problem }
  /** 上一次连接还没结束，这一下没开始 */
  | { kind: "busy" }
  /** 这台电脑的标签已经断到底了，重连不会再试 */
  | { kind: "gone" };

/** 「附近」栏：只负责画（发现状态在 `useLanDiscovery` 里，折叠再展开也不丢） */
function LanPanel({
  discovery,
  busy,
  quality,
}: {
  discovery: ReturnType<typeof useLanDiscovery>;
  busy: boolean;
  quality: QualitySettings;
}) {
  const t = useT();
  const saved = useStore((s) => s.devices);
  const { supported, found, failure, dismissFailure, asking, connecting, connect } = discovery;
  /** 连接成功过的（口径见 lib/lanSeen）：发现层过期也不消失，离线那档读它 */
  const seen = useLanSeen();
  /** 移除之后那句能撤销的提示（栏底）：误删一台不用再去连着它一次 */
  const [removed, setRemoved] = useState<LanSeen | null>(null);
  /** 本机的局域网地址（`ip:端口`）：对方没开"被发现"时，让它照这个地址手输就能连过来 */
  const [mine, setMine] = useState<string | null>(null);
  /**
   * 本机的指纹：存档里若留着本机自己（以前自连成功过一次），那不是"附近的另一台设备"。
   * 发现层现在按网卡地址就把本机自己的广播滤掉了（见 Rust 的 `discover::Inner::is_local`），
   * 这里管的是那一档"连过就一直在"的记忆，别让它把本机又摆回列表里
   */
  const [me, setMe] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  /** 点了但连不了的原因：写在行下面，别让用户觉得"点了没反应" */
  const [why, setWhy] = useState<string | null>(null);

  // 本机地址随被控端启停、端口变化而变：设备列表一刷新就跟着问一次（很便宜）
  useEffect(() => {
    let alive = true;
    api.lan
      ?.share()
      .then((v) => alive && setMine(v ?? null))
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [found.length, discovery.asking]);

  // 本机的指纹（同上，只在进这一页时问一次：它跟着身份密钥走，不会变）
  useEffect(() => {
    let alive = true;
    api.lan
      ?.me()
      .then((v) => alive && setMe(v))
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, []);

  const copyMine = () => {
    if (!mine) return;
    void navigator.clipboard
      ?.writeText(mine)
      .then(() => {
        setCopied(true);
        setTimeout(() => setCopied(false), 1600);
      })
      .catch(() => {});
  };

  const connectTo = (id: string, fallback: string, name: string, os: string) => {
    // 这一下点下去没开始，也得说一句——原来直接 return，用户看到的就是"点了没反应"：
    // 正在为别的一台问地址、别的一台正在连、本机上一次连接还没结束，都是这个下场
    if (connecting) {
      setWhy(t("lan.why.connecting"));
      return;
    }
    if (asking) {
      setWhy(t("lan.why.asking"));
      return;
    }
    if (busy) {
      setWhy(t("lan.why.selfBusy"));
      return;
    }
    setWhy(null);
    void connect(id, fallback, name, os, quality);
  };

  // 连过、但这会儿没被发现到的那些（指纹或地址任一对上就算在线，不重复列一遍）。
  // 本机自己那条（指纹或地址对上本机）不算"附近"：一台电脑不该在附近里发现自己
  const offline = seen.filter(
    (s) =>
      s.id !== me &&
      s.addr !== mine &&
      !found.some((d) => d.id === s.id || d.addr === s.addr),
  );

  /** 上一次点击的结局（连不上 / 要配对码 / 上一发还没完 / 标签已断到底）：写在栏底下 */
  const failureText = failure
    ? failure.kind === "resolve"
      ? failure.text
      : failure.kind === "busy"
        ? t("devices.busyHint")
        : failure.kind === "gone"
          ? t("devices.goneHint")
          : problemText(failure.problem)
    : null;

  // 栏底这条结果一出现，就把行下面那句"点不动"的说明收掉：两条说的是同一件事，叠着像报了两次错
  useEffect(() => {
    if (failure) setWhy(null);
  }, [failure]);

  return (
    <section className="nt-devices">
      {!supported && <p className="nt-empty muted small">{t("lan.unsupported")}</p>}

      {/* 本机地址：被控端固定端口之后，对方不靠广播也能连（手输这个地址 + 托盘里的配对码） */}
      {supported && mine && (
        <button className="near-mine" onClick={copyMine} title={t("lan.mineTip")}>
          <span className="near-mine-label">{t("lan.mine")}</span>
          <span className="near-mine-addr">{mine}</span>
          <span className="near-mine-copy">
            {copied ? t("lan.mineCopied") : <IconCopy size={13} />}
          </span>
        </button>
      )}

      {supported && found.length > 0 && (
        <div className="near-list">
          {found.map((d) => {
            const paired = saved.some((s) => s.hostKey?.toLowerCase().startsWith(d.id));
            // 这一行正在连：从问完地址一直亮到这次连接出结果，行上自己说"正在连接…"
            const self = connecting === d.id;
            // 点不动的时候一定说清楚为什么：整行灰掉却不给字，用户只会以为坏了（原来就是这样）
            const blocked =
              self || busy || asking === d.id
                ? t("lan.why.selfBusy")
                : d.busy
                  ? t("lan.why.peerBusy")
                  : !d.accepting
                    ? t("lan.why.notAccepting")
                    : null;
            const off = blocked !== null;
            // 正在连的这一行不算"点不动"：它说的是"正在连接…"，也不灰掉（灰掉看着就像已经失败了）
            const sub = self
              ? t("lan.connecting")
              : off
                ? blocked
                : [osLabel(d.os), paired ? t("lan.paired") : t("lan.needsPairing")].filter(Boolean).join(" · ");
            const tap = () => (off && !self ? setWhy(blocked) : connectTo(d.id, d.addr, d.name, d.os));
            // 卡片本身不再可点：只有右边那颗「连接」按钮发起连接，点别的地方没有任何副作用
            return (
              <div
                key={d.id}
                className={`near-row ${off && !self ? "disabled" : ""} ${self ? "connecting" : ""}`}
              >
                <span className={`dot ${self ? "connecting" : off ? "idle" : "live"}`} />
                <span className="near-text" title={`${d.name || d.addr} · ${d.addr}`}>
                  <span className="near-name">{d.name || d.addr}</span>
                  <span className="near-note">（{sub}）</span>
                </span>
                <button
                  type="button"
                  className="primary-btn small near-connect"
                  disabled={self || off}
                  aria-label={`${t("connect.go")}：${d.name || d.addr}`}
                  title={off && !self ? blocked ?? undefined : undefined}
                  onClick={tap}
                >
                  {self ? t("lan.connecting") : t("connect.go")}
                </button>
              </div>
            );
          })}
        </div>
      )}
      {supported && found.length === 0 && offline.length === 0 && (
        <p className="nt-empty muted small">{t("lan.empty")}</p>
      )}

      {/* 连接成功过的：不随发现层过期消失，排成第二档标"不在线"；只有这一档给「移除」 */}
      {supported && offline.length > 0 && (
        <>
          <p className="nt-empty muted small near-saved">{t("lan.saved")}</p>
          <div className="near-list">
            {offline.map((s) => (
              <div key={s.id} className="near-row disabled" title={t("lan.offlineTip")}>
                <span className="dot idle" />
                <span className="near-text" title={`${s.name || s.addr} · ${s.addr}`}>
                  <span className="near-name">{s.name || s.addr}</span>
                  <span className="near-note">
                    （{[osLabel(s.os), t("lan.offline")].filter(Boolean).join(" · ")}）
                  </span>
                </span>
                <button
                  type="button"
                  className="ghost-btn small near-connect"
                  aria-label={`${t("lan.forget")}：${s.name || s.addr}`}
                  onClick={() => {
                    forgetSeen(s.id);
                    setRemoved(s);
                  }}
                >
                  {t("lan.forget")}
                </button>
              </div>
            ))}
          </div>
        </>
      )}

      {/* 移除之后能撤销：这一档本来就是"手滑删了也能找回"的存档 */}
      {removed && (
        <div className="error-box soft" role="status">
          <span>{t("lan.removed", { name: removed.name || removed.addr })}</span>
          <button
            type="button"
            className="link-btn"
            onClick={() => {
              restoreSeen(removed);
              setRemoved(null);
            }}
          >
            {t("devices.undo")}
          </button>
        </div>
      )}

      {why && (
        <div className="error-box soft" role="alert" onClick={() => setWhy(null)}>
          <IconWarn size={15} />
          <span>{why}</span>
        </div>
      )}

      {/* 点这一栏的设备之后的结果（连不上 / 要配对码 / 上一次还没完）：就写在栏底下，
          不再只靠首页那条几秒就消失的浮字和「我的设备」面板（那一栏这时可能正折叠着） */}
      {failureText && (
        <div className="error-box soft" role="alert" onClick={dismissFailure}>
          <IconWarn size={15} />
          <span>{failureText}</span>
        </div>
      )}
    </section>
  );
}

/** 系统名的写法（装置上认的那个名字，别的地方都按这个显示） */
function osLabel(os: string): string {
  const name = os.toLowerCase();
  if (name.startsWith("mac") || name === "darwin" || name.startsWith("os x")) return "macOS";
  if (name.startsWith("win")) return "Windows";
  if (name.startsWith("android")) return "Android";
  if (name.startsWith("ipad")) return "iPadOS";
  if (name.startsWith("ios") || name.startsWith("iphone")) return "iOS";
  if (name.startsWith("linux")) return "Linux";
  return os;
}

/** 超过这么多台时显示搜索框 */
const SEARCH_FROM = 7;

/**
 * 「我的设备」里这几台在不在线（控制码 → 在不在）。
 *
 * 问的是服务器上「这台电脑此刻登记着没有」（见 api.watchPresence），不发起会话、不唤醒被控端。
 * 订阅之后不再自己轮询：它们上线、下线都由服务器推过来（api.onPresence）——这正是原来那颗点
 * 迟迟不亮的原因（要等下一轮轮询，而第一轮多半赶上 WS 还在握手）。
 *
 * 面板一挂上就订阅（api.watchPresence 内部会等连接开起来，见 ConsoleLink.waitOpen），
 * 回答是服务最近知道的那一份，所以窗口刚打开、链路早就连着的时候，状态点在第一次渲染就是对的。
 * 链路掉线重连、或者 WebView 被挂起期间漏了推送，都由服务在重新连上后补问一遍并发过来；
 * 窗口从后台回来时再订阅一次（幂等），免得漏掉那段时间的推送。
 *
 * 只在这块面板挂在首页时订阅：换到会话标签页时 `ConnectView` 整个卸载，订阅跟着取消。
 *
 * 每台有重连凭证的设备都有一个值，三种：`true` 在线、`false` 不在线、`null` 还没问到（刚订阅、
 * 服务器还在重连）——界面上分别是「在线」「不在线」「正在确认」，不会一开窗就空着那颗点。
 * 没有重连凭证的设备问不出来（必须验过凭证服务器才肯答，否则 6 位码就成了免费的名录），
 * 它们的码不在返回值里，界面上也就不摆状态点：宁可不说，也不要让人把「问不到」看成「对方关机了」。
 */
function usePresence(devices: SavedDevice[]): Record<string, boolean | null> | null {
  /** 问了哪几台：设备列表变了才重来（devices 每次 store 更新都是新数组，不能直接当依赖） */
  const asked = devices
    .filter((d) => d.resume)
    .map((d) => deviceKey(d))
    .join(",");
  const [online, setOnline] = useState<Record<string, boolean | null> | null>(null);

  useEffect(() => {
    const list = store
      .get()
      .devices.filter((d) => d.resume)
      .map((d) => ({ code: d.code, resume: d.resume }));
    if (list.length === 0) {
      setOnline(null);
      return;
    }
    let alive = true;
    /** 这些码现在的样子：都先摆成"还没问到"，问到过的立刻改成答案 */
    const mark = (codes: number[] | null) => {
      const next: Record<string, boolean | null> = {};
      for (const d of list) {
        const key = deviceKey(d);
        next[key] = codes ? codes.includes(Number(d.code)) : (next[key] ?? null);
      }
      setOnline(next);
    };
    // 先摆上"正在确认"：链路还在重连时首轮问不到，这一下也能让卡片不空着
    mark(null);
    const off = api.onPresence((codes) => {
      if (alive) mark(codes);
    });
    const watch = () => {
      api
        .watchPresence(list)
        .then((last) => {
          // null = 服务器还没问到过（它连上之后会自己推一份过来），这里保持"正在确认"
          if (alive && last) mark(last);
        })
        .catch(() => {});
    };
    watch();
    const onVisible = () => {
      if (!document.hidden) watch();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      alive = false;
      document.removeEventListener("visibilitychange", onVisible);
      off();
      // 面板不在首页了：服务器那头不用再推
      void api.unwatchPresence().catch(() => {});
    };
  }, [asked]);

  return online;
}

/** 我的设备（远程栏）：连接过的电脑，最近连过的在前面。点一下就连；可以重命名、移除（能撤销） */
function MyDevicesPanel({ onOpen, busy, online }: { onOpen: (d: SavedDevice) => void; busy: boolean; online: boolean }) {
  const t = useT();
  const devices = useStore((s) => s.devices);
  const sessions = useStore((s) => s.sessions);
  /** 首页设备面板下面那条：点了设备卡没连上 / 上一次连接还没结束（由 openSession 写入，见 lib/actions） */
  const alert = useStore((s) => s.homeAlert);
  /** 正在连的那台的控制码：新建连接标签上的输入就是它（见 openSession），卡片据此显示"正在连接" */
  const busyCode = useStore((s) => (s.draft?.busy ? s.draft.digits.join("") : ""));
  const [query, setQuery] = useState("");
  const [editing, setEditing] = useState<string | null>(null);
  const [removed, setRemoved] = useState<SavedDevice | null>(null);
  /** 点了但打不开的原因：写在卡片下面，别让用户觉得"点了没反应" */
  const [why, setWhy] = useState<string | null>(null);
  /** 这几台在不在线（见 usePresence）：面板停在首页时每 12 秒问服务器一次 */
  const presence = usePresence(devices);

  // 撤销的机会只保留一会儿
  useEffect(() => {
    if (!removed) return;
    const timer = window.setTimeout(() => setRemoved(null), 6000);
    return () => clearTimeout(timer);
  }, [removed]);

  // 首页自己的错误条一出现，就把它先前那条"点不动"的说明收掉：两条说的是同一件事，叠着看着像报了两次错
  useEffect(() => {
    if (alert) setWhy(null);
  }, [alert]);

  if (devices.length === 0 && !removed) {
    return (
      <section className="nt-devices">
        <p className="nt-empty muted small">{t("devices.empty")}</p>
      </section>
    );
  }
  // 开着的那一个标签：按控制码找（和 store 的 recentKey 一个规矩）
  const open = new Map(sessions.map((s) => [s.code, s]));
  const sessionOf = (d: SavedDevice) => open.get(d.code);
  const shown = devices.filter((d) => matchDevice(d, query));
  /** 要说给用户的那句话（首页自己的那条；点不动的说明走 why） */
  const alertText = alert ? homeAlertText(alert, t) : null;

  return (
    <section className="nt-devices">
      {/* 设备多了才出现的搜索框（不再配说明小字，自己靠右） */}
      {devices.length >= SEARCH_FROM && (
        <div className="panel-head end">
          <label className="nt-search">
            <IconSearch size={14} />
            <input
              value={query}
              placeholder={t("devices.search")}
              onChange={(e) => setQuery(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && setQuery("")}
            />
          </label>
        </div>
      )}

      {removed && (
        <div className="undo-bar" role="status">
          <span>{t("devices.removed", { name: deviceTitle(removed) })}</span>
          <button
            className="text-btn"
            onClick={() => {
              restoreDevice(removed);
              setRemoved(null);
            }}
          >
            {t("devices.undo")}
          </button>
        </div>
      )}

      <div className="hc-grid">
        {shown.map((d) => (
          <DeviceCard
            key={deviceKey(d)}
            d={d}
            session={sessionOf(d)}
            // 服务器说它在不在线：null = 还没问到（摆"正在确认"），undefined = 这台没有凭证、问不了（不摆）
            presence={presence ? presence[deviceKey(d)] : undefined}
            // 要经中转信令，服务器没连上就点不动
            disabled={busy || !online}
            // 正在连的那张卡自己得动起来：转圈 + 描边，别让用户以为这一下没点上
            connecting={busyCode !== "" && d.code === busyCode}
            editing={editing === deviceKey(d)}
            onOpen={() => onOpen(d)}
            onBlocked={() => setWhy(t(!online ? "devices.whyOffline" : "devices.whyBusy"))}
            onEdit={(on) => setEditing(on ? deviceKey(d) : null)}
            onForget={() => {
              forgetDevice(d.code);
              setRemoved(d);
            }}
            onDisconnect={() => {
              const s = sessionOf(d);
              if (s) closeTab(s.id);
            }}
          />
        ))}
      </div>
      {shown.length === 0 && <p className="nt-empty muted small">{t("devices.noMatch")}</p>}
      {why && (
        <div className="error-box soft" role="alert" onClick={() => setWhy(null)}>
          <IconWarn size={15} />
          <span>{why}</span>
        </div>
      )}
      {/* 点设备卡之后的结果：连不上（要配对码的另有去处，见 openSession）、上一次连接还没结束。
          和上面那条"点不动"的说明不同时出现，免得看着像报了两次错 */}
      {alertText && !why && (
        <div className="error-box soft" role="alert" onClick={() => store.setHomeAlert(null)}>
          <IconWarn size={15} />
          <span>{alertText}</span>
        </div>
      )}
    </section>
  );
}

/**
 * 展开菜单里那一行输入框时把光标放进去，但别让浏览器为了"露出输入框"去滚外层容器。
 *
 * 首页 `.newtab` 自己是 `overflow-y: auto` 的滚动容器：菜单贴着卡片往右下方展开，展开出输入框后
 * 高度一变，`autoFocus` 引起的隐式 `scrollIntoView` 会把整个首页往上滚一下——菜单跟着整体位移，
 * 手指还按在原处就已经不是那一行了，点下去既点不到、看着又像下面的卡片在动。用
 * `preventScroll` 聚焦，位置原地不动。
 */
function focusNoScroll(el: HTMLInputElement | null) {
  if (!el) return;
  // 等这一帧的布局与 fitPopover 都算完再聚焦，否则还会按旧位置滚一次
  requestAnimationFrame(() => {
    el.focus({ preventScroll: true });
    // 菜单自己被 --pop-max-h 收住、内部能滚时，把刚展开的输入框滚进可视区：
    // 否则输入框落在菜单底边以外，看着就是"点了没反应"
    const menu = el.closest(".device-menu") as HTMLElement | null;
    if (!menu || menu.scrollHeight <= menu.clientHeight) return;
    const input = el.getBoundingClientRect();
    const box = menu.getBoundingClientRect();
    const over = input.bottom + 8 - box.bottom;
    if (over > 0) menu.scrollTop += over;
  });
}

/** 远程栏的一张设备卡：封面（真壁纸 / 画面 / 渐变）+ 名称与状态，参数菜单收在右上角三点里 */
function DeviceCard({
  d,
  session,
  presence,
  disabled,
  connecting,
  editing,
  onOpen,
  onBlocked,
  onEdit,
  onForget,
  onDisconnect,
}: {
  d: SavedDevice;
  /** 已经打开的标签（点一下就切过去） */
  session: RemoteSession | undefined;
  /** 服务器说这台在不在线（见 usePresence）；null = 问不到，不摆状态 */
  /** 在不在线：true 在线 / false 不在线 / null 还没问到（正在确认）/ undefined 问不了（没有凭证，不摆） */
  presence: boolean | null | undefined;
  disabled: boolean;
  /** 这一台正在连（点下去之后、出结果之前）：卡片本身要有反应，否则点完像没点上 */
  connecting: boolean;
  editing: boolean;
  onOpen: () => void;
  /** 点不动的时候说一句为什么：整张卡灰着却不出声，用户只会以为坏了 */
  onBlocked: () => void;
  onEdit: (on: boolean) => void;
  onForget: () => void;
  /** 连着的这一台：卡片右下角那颗「断开」，取代三点菜单（会话页里那套二次确认在这里不做） */
  onDisconnect: () => void;
}) {
  const t = useT();
  useSession(session);
  const title = deviceTitle(d);
  const ref = d.code;
  const sub = fmtCode(d.code);
  /** 右侧三点菜单：这台电脑的参数（封面、重命名、解锁密码、复制控制码、移除）都收在这里 */
  const [menu, setMenu] = useState(false);
  /** 封面这一档（本机偏好，见 components/Cover） */
  const [cover, setCover] = useState<CoverKind>(() => readCover(d.code));
  /** 「画面」那一档抓下来的帧：只在选到它、且这台正开着的时候抓一次 */
  const [frame, setFrame] = useState<string | null>(null);
  /** 这一台正连着（会话活着，人可能已经切到别的标签或者首页） */
  const live = session?.state === "live";
  /** 卡片上那张「此刻画面」：同一路画面直接画进来，见下面的 effect */
  const liveRef = useRef<HTMLCanvasElement | null>(null);
  /** 菜单里「解锁密码」那一行展开着没有 */
  const [pwOpen, setPwOpen] = useState(false);
  const [pw, setPw] = useState("");
  /** 这台电脑存过解锁密码没有（打开菜单时问一次凭据库；null = 正问 / 问不了） */
  const [has, setHas] = useState<boolean | null>(null);
  /** 上一次操作的结果，显示在密码输入框下面 */
  const [note, setNote] = useState<string | null>(null);
  /** 菜单里「配对码」那一行展开着没有 */
  const [pairOpen, setPairOpen] = useState(false);
  const [pairIn, setPairIn] = useState("");
  /** 配对码那一行上一次操作的结果 */
  const [pairNote, setPairNote] = useState<string | null>(null);

  // 卡片上的实时画面：把会话那一路 canvas（已经由 Worker 画好）按 cover 裁切画进卡片。
  // 30 fps 封顶 —— 卡片只有一两百像素宽，跟着 120 fps 空转没有意义；源 canvas 还没画面时这一帧跳过
  useEffect(() => {
    if (!live || !session) return;
    const canvas = liveRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d", { alpha: false });
    if (!ctx) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    let raf = 0;
    let at = -Infinity;
    const tick = (now: number) => {
      raf = requestAnimationFrame(tick);
      if (now - at < 30) return;
      const src = session.shownCanvas;
      const w = canvas.clientWidth;
      const h = canvas.clientHeight;
      if (!src || w <= 0 || h <= 0) return;
      at = now;
      const pw = Math.max(1, Math.round(w * dpr));
      const ph = Math.max(1, Math.round(h * dpr));
      if (canvas.width !== pw || canvas.height !== ph) {
        canvas.width = pw;
        canvas.height = ph;
      }
      // 等比裁切（等于 CSS 的 object-fit: cover）：画面不被拉扁，只裁掉多出来的两边
      const sw = src.width;
      const sh = src.height;
      const scale = Math.max(pw / sw, ph / sh);
      const cw = pw / scale;
      const ch = ph / scale;
      ctx.drawImage(src, (sw - cw) / 2, (sh - ch) / 2, cw, ch, 0, 0, pw, ph);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [live, session]);

  useEffect(() => {
    if (!menu || !d.hostKey) return;
    let alive = true;
    void passwordStored(d.hostKey).then(
      (v) => alive && setHas(v),
      () => {},
    );
    return () => {
      alive = false;
    };
  }, [menu, d.hostKey]);

  // 封面选了「画面」：这台正开着就抓一帧当封面（抓不到就退回壁纸，见 Cover）
  useEffect(() => {
    if (cover !== "frame" || !session) {
      setFrame(null);
      return;
    }
    setFrame(session.snapshot(480));
  }, [cover, session, session?.state]);

  const closeMenu = () => {
    setMenu(false);
    setPwOpen(false);
    setPw("");
    setNote(null);
    setPairOpen(false);
    setPairIn("");
    setPairNote(null);
  };

  const savePw = async () => {
    if (pw === "" || !d.hostKey) return;
    const ok = await savePassword(d.hostKey, pw);
    setPw("");
    if (!ok) {
      // 网页版没开本地加密库，或者本机的加密存储拒绝了这一次写入
      setNote(
        t("settings.devices.unlockFailed", {
          detail: t(api.kind === "web" ? "settings.devices.unlockWebDetail" : "settings.devices.unlockKeychainDetail"),
        }),
      );
      return;
    }
    setHas(true);
    setNote(t("settings.devices.unlockSaved"));
  };

  const clearPw = async () => {
    if (!d.hostKey) return;
    await forgetPassword(d.hostKey);
    setHas(false);
    setPw("");
    setNote(t("settings.devices.unlockCleared"));
  };

  /** 复制控制码（发给别人、或者贴到别的设备上） */
  const copyCode = () => {
    void navigator.clipboard?.writeText(ref).catch(() => {});
    closeMenu();
  };

  /** 记下这台电脑的配对码：存在本机的设备列表里，以后在这儿看、复制（不会自动拿去连） */
  const savePairing = () => {
    if (pairIn.length !== 6) return;
    setDevicePairing(ref, pairIn);
    setPairIn("");
    setPairNote(t("devices.pairingSaved"));
  };

  const clearPairing = () => {
    setDevicePairing(ref, null);
    setPairIn("");
    setPairNote(t("devices.pairingCleared"));
  };

  /** 复制配对码（去对方电脑上重新配对时要输一遍） */
  const copyPairing = () => {
    if (!d.pairing) return;
    void navigator.clipboard?.writeText(d.pairing).catch(() => {});
    closeMenu();
  };
  // 点不动的那些（服务器没连上、正有别的连接在跑、这台正在连）点了要出声，不能就这么吞掉
  const off = disabled && !session;
  // 变灰只给真正点不动的那些：正在连的这张要留着正常明度，靠描边和转圈说"我在动"
  const dim = off && !connecting;
  const status = session
    ? session.state === "live"
      ? t("devices.open")
      : sessionStateText(session)
    : relativeTime(d.lastUsed, Date.now(), getLang() === "zh" ? "zh-CN" : "en");
  const finish = (value: string | null) => {
    if (value !== null) renameDevice(ref, value);
    onEdit(false);
  };

  return (
    // 点不动的那些（服务器没连上、正有别的连接在跑）也要出声：原来直接吞掉，看着就是"点了没反应"
    <div
      role="button"
      tabIndex={0}
      className={`hc-card ${session ? "open" : ""} ${dim ? "disabled" : ""} ${connecting ? "connecting" : ""} ${editing ? "editing" : ""}`}
      title={[title !== d.name && d.name, d.os, sub].filter(Boolean).join(" · ")}
      onClick={() => (editing ? undefined : off ? onBlocked() : onOpen())}
      onKeyDown={(e) => e.key === "Enter" && !editing && (off ? onBlocked() : onOpen())}
    >
      {/* 封面：这台电脑现在长什么样（真壁纸 / 正开着的画面 / 按系统配色的渐变） */}
      <span className="hc-cover" aria-hidden>
        <Cover code={paperKey(d.code, d.hostKey)} os={d.os} kind={cover} frame={frame} />
        {/* 连着的这一台：壁纸上面再铺一层「此刻画面」，和 iOS 首页卡片那层镜像一个意思 */}
        {live && <canvas className="hc-live" ref={liveRef} aria-hidden />}
      </span>

      {/* 左上角：连着的那台报个状态，正在连的那台也一样（没连着、也没在连就不摆胶囊，跟效果图上「在线」那颗同一个位置） */}
      {(session || connecting) && (
        <span className={`hc-state ${session ? session.state : "connecting"}`}>
          <span className={`dot ${session ? session.state : "connecting"}`} />
          {session ? status : t("common.connecting")}
        </span>
      )}

      {/* 没连着、也没在连的那台：服务器说它在不在线（见 usePresence）。
          三态：在线 / 不在线 / 还没问到（刚开窗、服务器还在重连）——最后这种摆"正在确认"，
          别让那颗点空着，也别让人把"还没问到"看成"对方关机了"。
          压根问不了的（没有重连凭证）传进来就是 undefined，不摆 */}
      {!session && !connecting && presence !== undefined && (
        <span className={`hc-state presence ${presence === null ? "waiting" : presence ? "on" : "off"}`}>
          <span className={`dot ${presence === null ? "waiting" : presence ? "live" : "off"}`} />
          {t(presence === null ? "devices.checking" : presence ? "devices.online" : "devices.away")}
        </span>
      )}

      <span className="hc-body">
        {editing ? (
          <input
            className="device-rename"
            autoFocus
            defaultValue={title}
            maxLength={60}
            onClick={(e) => e.stopPropagation()}
            onFocus={(e) => e.target.select()}
            onKeyDown={(e) => {
              e.stopPropagation();
              if (e.key === "Enter") finish(e.currentTarget.value);
              else if (e.key === "Escape") finish(null);
            }}
            onBlur={(e) => finish(e.currentTarget.value)}
          />
        ) : (
          <span className="device-name">{title}</span>
        )}
        <span className="device-sub">
          {sub}
          {status && ` · ${status}`}
        </span>
      </span>

      {!editing && (
        // 菜单里点到空白处不能当成「点开这台电脑」：整块拦住冒泡（点击和回车都拦）
        <span className="hc-actions" onClick={(e) => e.stopPropagation()} onKeyDown={(e) => e.stopPropagation()}>
          {live ? (
            // 连着的这一台：三点换成「断开」（和 iOS 卡片上那颗同一个形态：图标 + 文字 + 胶囊底）
            <button
              className="hc-disconnect"
              title={t("common.disconnect")}
              aria-label={t("common.disconnect")}
              onClick={() => onDisconnect()}
            >
              <IconLogout size={12} />
              <span>{t("common.disconnect")}</span>
            </button>
          ) : (
          <span className="menu-anchor">
            <button
              className="icon-btn subtle"
              title={t("devices.more")}
              aria-label={t("devices.more")}
              aria-expanded={menu}
              onClick={() => (menu ? closeMenu() : setMenu(true))}
            >
              <IconMore size={15} />
            </button>
            {menu && (
              <Popover className="dropdown device-menu" onClose={closeMenu}>
                <button
                  className="dd-item"
                  onClick={() => {
                    const next = nextCover(cover);
                    setCover(next);
                    writeCover(ref, next);
                  }}
                >
                  <span className="dd-label">
                    <IconGrid size={15} />
                    {t("home.cover")}
                  </span>
                  <span className="muted small">{t(coverLabelKey(cover))}</span>
                </button>
                <button
                  className="dd-item"
                  onClick={() => {
                    closeMenu();
                    onEdit(true);
                  }}
                >
                  <span className="dd-label">
                    <IconPencil size={15} />
                    {t("devices.rename")}
                  </span>
                </button>
                {/* 远程解锁的密码：和设置里「配对过的设备」是同一份（按对方公钥指纹存在本机凭据库） */}
                <button
                  className="dd-item"
                  disabled={!d.hostKey}
                  title={d.hostKey ? undefined : t("settings.devices.unlockNoKey")}
                  onClick={() => {
                    setPwOpen((v) => !v);
                    setPw("");
                    setNote(null);
                  }}
                >
                  <span className="dd-label">
                    <IconLock size={15} />
                    {t("settings.devices.unlock")}
                  </span>
                  <span className="muted small">
                    {t(has ? "settings.devices.unlockSet" : "settings.devices.unlockNone")}
                  </span>
                </button>
                {pwOpen && (
                  <div className="device-menu-pw">
                    <input
                      className="sp-input"
                      type="password"
                      ref={focusNoScroll}
                      value={pw}
                      placeholder={t("settings.devices.unlockPlaceholder")}
                      onChange={(e) => {
                        setPw(e.target.value);
                        setNote(null);
                      }}
                      onKeyDown={(e) => {
                        e.stopPropagation();
                        if (e.key === "Enter") void savePw();
                        else if (e.key === "Escape") {
                          setPwOpen(false);
                          setPw("");
                        }
                      }}
                    />
                    <div className="device-menu-btns">
                      <button className="chip-btn accent" disabled={pw === ""} onClick={() => void savePw()}>
                        {t("settings.devices.unlockSave")}
                      </button>
                      <button className="chip-btn" disabled={!has} onClick={() => void clearPw()}>
                        {t("settings.devices.unlockClear")}
                      </button>
                    </div>
                    <div className="am-hint">{note ?? t("settings.devices.unlockHint")}</div>
                  </div>
                )}
                <button className="dd-item" onClick={copyCode}>
                  <span className="dd-label">
                    <IconCopy size={15} />
                    {t("devices.copyCode")}
                  </span>
                  <span className="muted small">{sub}</span>
                </button>
                {/* 配对码：这台电脑上次配对用的那串数字，记在本机的设备列表里，方便再看一遍、复制 */}
                <button
                  className="dd-item"
                  onClick={() => {
                    setPairOpen((v) => !v);
                    setPairIn("");
                    setPairNote(null);
                  }}
                >
                  <span className="dd-label">
                    <IconKey size={15} />
                    {t("devices.pairing")}
                  </span>
                  <span className="muted small">{d.pairing ? fmtCode(d.pairing) : t("devices.pairingNone")}</span>
                </button>
                {pairOpen && (
                  <div className="device-menu-pw">
                    <input
                      className="sp-input"
                      inputMode="numeric"
                      ref={focusNoScroll}
                      value={pairIn}
                      placeholder={t("devices.pairingPlaceholder")}
                      onChange={(e) => {
                        setPairIn(e.target.value.replace(/\D/g, "").slice(0, 6));
                        setPairNote(null);
                      }}
                      onKeyDown={(e) => {
                        e.stopPropagation();
                        if (e.key === "Enter") savePairing();
                        else if (e.key === "Escape") {
                          setPairOpen(false);
                          setPairIn("");
                        }
                      }}
                    />
                    <div className="device-menu-btns">
                      <button className="chip-btn accent" disabled={pairIn.length !== 6} onClick={savePairing}>
                        {t("devices.pairingSave")}
                      </button>
                      <button className="chip-btn" disabled={!d.pairing} onClick={copyPairing}>
                        {t("devices.pairingCopy")}
                      </button>
                      <button className="chip-btn" disabled={!d.pairing} onClick={clearPairing}>
                        {t("devices.pairingClear")}
                      </button>
                    </div>
                    <div className="am-hint">{pairNote ?? t("devices.pairingHint")}</div>
                  </div>
                )}
                <div className="dd-sep" />
                <button
                  className="dd-item danger"
                  onClick={() => {
                    closeMenu();
                    onForget();
                  }}
                >
                  <span className="dd-label">
                    <IconClose size={15} />
                    {t("devices.forget")}
                  </span>
                </button>
              </Popover>
            )}
          </span>
          )}
        </span>
      )}
    </div>
  );
}

/**
 * 「+」点开的添加设备弹窗：控制码 / 局域网地址 / 配对码 / 解锁密码一次填完。
 *
 * 一次性：关掉就等于放弃，不留草稿（以前是首页上一条会一直摆着的输入行）。
 * 提交之后弹窗自己等结果——连上了（store 里出现这个会话）就收起，报错了留在原地显示原因，
 * 这样用户不用先关弹窗再去别处找错误提示。
 */
function AddDialog({ quality, online, onClose }: { quality: QualitySettings; online: boolean; onClose: () => void }) {
  const t = useT();
  const draft = useStore((s) => s.draft);
  const [code, setCode] = useState("");
  const [addr, setAddr] = useState("");
  const [pair, setPair] = useState("");
  const [pw, setPw] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const first = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    first.current?.focus();
  }, []);

  const addrText = addr.trim();
  const isAddr = /[.:]/.test(addrText);
  const ready = isAddr || canConnect(code);

  /** 连上之后把这次的解锁密码记在这台电脑名下（对方公钥要等连上才拿到，所以慢半拍去拿） */
  const saveIfAny = async (key: string) => {
    if (!pw) return;
    for (let i = 0; i < 25; i++) {
      const host = store.get().devices.find((d) => d.code === key)?.hostKey;
      if (host) {
        await savePassword(host, pw).catch(() => false);
        return;
      }
      await sleep(200);
    }
  };

  const submit = async () => {
    if (!ready || busy) return;
    // 首页那边还有一次连接在跑（见 openSession 开头的 busy）：这一次会被直接挡回来，
    // 与其在这儿干等 60 秒再说"等太久了"，不如当场说清楚
    if (store.get().draft?.busy) {
      setProblem(t("devices.busyHint"));
      return;
    }
    setBusy(true);
    setProblem(null);
    let key = code;
    const pairing = /^\d{6}$/.test(pair) ? pair : null;
    let lan: { addr: string; name: string; os: string } | null = null;
    if (isAddr) {
      // 地址：问一次 Rust 拿真实地址（端口可能是上一轮公告的），配过对的沿用那台的控制码
      const resolved = (await api.lan?.resolve(addrText).catch(() => null)) ?? addrText;
      const paired = store.get().devices.find((d) => d.hostKey?.toLowerCase().startsWith(addrText));
      key = paired?.code ?? resolved;
      // 填了配对码就一并带上：对方没开"被发现"时，就是"IP + 配对码"这一条路
      lan = { addr: resolved, name: addrText, os: "" };
    }
    // 这台要是已经有标签（断着的那种），下面等结果时得能分清"这次的新结果"和"它上次就带着的原因"
    const oldTab = store.get().sessions.find((s) => s.code === key);
    const stale = oldTab?.state === "closed" ? oldTab.closedReason : null;
    void openSession(key, quality, { pairing, lan });
    // 等这次连接有结果：成功（会话进了 store 并且是连着的）或者失败（Draft 上带 error）
    for (let i = 0; i < 600; i++) {
      await sleep(100);
      const st = store.get();
      const tab = st.sessions.find((s) => s.code === key);
      if (tab && tab.state !== "closed") {
        await saveIfAny(key);
        onClose();
        return;
      }
      // 要配对码的失败会变成一个会话标签（见 openSession）：那种不算连上，原因在它的 closedReason 上。
      // 这个标签本来就断着、原因也没换（还是上次那条），不算这次的结论，接着等
      const reason = tab?.state === "closed" && tab.closedReason !== stale ? tab.closedReason : null;
      const err = st.draft?.error ?? reason;
      if (err) {
        setProblem(problemText(err));
        setBusy(false);
        return;
      }
    }
    setProblem(t("home.timeout"));
    setBusy(false);
  };

  return (
    <div
      className="nt-scrim"
      onClick={(e) => {
        if (e.target === e.currentTarget && !busy) onClose();
      }}
    >
      <div
        className="nt-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="add-device-title"
        onKeyDown={(e) => {
          if (e.key === "Escape" && !busy) onClose();
        }}
      >
        <div className="nt-dialog-head">
          <h2 id="add-device-title">{t("home.addTitle")}</h2>
          <button className="icon-btn subtle" aria-label={t("home.cancel")} onClick={onClose} disabled={busy}>
            <IconClose size={15} />
          </button>
        </div>

        <label className="nt-field">
          <span className="nt-label-text">{t("home.addCode")}</span>
          <input
            ref={first}
            className="nt-input"
            value={code}
            inputMode="numeric"
            autoComplete="off"
            maxLength={7}
            placeholder="000 000"
            disabled={busy}
            onChange={(e) => setCode(e.target.value.replace(/\D/g, "").slice(0, 6))}
            onKeyDown={(e) => {
              if (e.key === "Enter") void submit();
            }}
          />
          <span className="nt-hint">{t("home.addCodeHint")}</span>
        </label>

        <label className="nt-field">
          <span className="nt-label-text">{t("home.addAddr")}</span>
          <input
            className="nt-input"
            value={addr}
            autoComplete="off"
            spellCheck={false}
            inputMode="url"
            placeholder="192.168.1.8:60000"
            disabled={busy}
            onChange={(e) => setAddr(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") void submit();
            }}
          />
          <span className="nt-hint">{t("home.addAddrHint")}</span>
        </label>

        <div className="nt-dialog-row">
          <label className="nt-field">
            <span className="nt-label-text">{t("connect.pairing")}</span>
            <input
              className="nt-input"
              value={pair}
              inputMode="numeric"
              autoComplete="off"
              maxLength={6}
              placeholder="000000"
              disabled={busy}
              onChange={(e) => setPair(e.target.value.replace(/\D/g, "").slice(0, 6))}
            />
          </label>
          <label className="nt-field">
            <span className="nt-label-text">{t("settings.devices.unlock")}</span>
            <input
              className="nt-input"
              type="password"
              value={pw}
              autoComplete="off"
              disabled={busy}
              onChange={(e) => setPw(e.target.value)}
            />
          </label>
        </div>
        <span className="nt-hint">{t("home.addPwHint")}</span>

        {draft?.error && problem === null && (
          <div className="error-box" role="alert">
            <IconWarn size={15} />
            <span>{problemText(draft.error)}</span>
          </div>
        )}
        {problem && (
          <div className="error-box" role="alert">
            <IconWarn size={15} />
            <span>{problem}</span>
          </div>
        )}
        {!isAddr && !online && (
          <div className="error-box soft" role="status">
            <span className="dot connecting" />
            <span>{t("connect.waitServer")}</span>
          </div>
        )}

        <div className="nt-dialog-foot">
          <button className="chip-btn" onClick={onClose} disabled={busy}>
            {t("home.cancel")}
          </button>
          <button className="chip-btn accent" onClick={() => void submit()} disabled={!ready || busy}>
            {busy ? <span className="spinner" /> : <IconBolt size={15} />}
            <span>{busy ? t("connect.busy") : t("connect.go")}</span>
          </button>
        </div>
      </div>
    </div>
  );
}
