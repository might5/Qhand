// 中转服务器：标签栏右侧那个状态胶囊（ServerIndicator），以及改服务器地址和证书指纹的表单（ServerForm）。
//
// 点胶囊原来会弹一张服务器详情卡（ServerPanel）；那张卡整个取消了——连接信息现在写在会话的
// 功能面板里、设备名下面（见 SessionView 的 `LiveInfo`），点胶囊就是打开那只会话的功能面板。
// 服务器地址 / 指纹改在设置面板的「中转服务器」一组（settings/RemoteGroups.tsx，用的也是 ServerForm）。
import { useEffect, useId, useState } from "react";
import { api, toProblem, type Problem, type ServerConfig } from "../lib/api";
import { useT } from "../lib/i18n";
import { problemText } from "../lib/messages";
import { normalizeFingerprint, validServer } from "../lib/server-config";
import { serverStatus, useStore } from "../lib/store";
import { fmtCode } from "../lib/devices";
import { CODEC_LABEL } from "../lib/presets";
import { fmtKbps } from "./QualityPanel";
import { IconWarn } from "./Icons";

/** 当前这条连接最近一秒的帧率、延迟与通路，外加设备名。
 *  原来这些字散在画面顶端那条悬浮地址栏里，现在统一写在胶囊上，悬浮条只留按钮。
 *  按整秒取一次，并且带迟滞：帧率差 1 以内、延迟差 2ms 以内就不换字。
 *  原生那颗胶囊是照 data-native-text 画的，字一变就重建，一秒改好几回的话边界一直在抖。 */
type LiveStats = {
  name: string | null;
  fps: number;
  rtt: number | null;
  direct: boolean;
  /** 走的是局域网直连（同一个网段里直接连上，见 RemoteSession.lan）：此时 direct 是 false */
  lan: boolean;
  kbps: number;
  width: number;
  height: number;
  /** 编码：codec 短名 + 是否硬件；没连上时为空 */
  codec: string | null;
  codecName: string;
  hw: boolean;
  /** 音画同步：音频比视频慢多少毫秒，5ms 以下不写 */
  syncMs: number | null;
};

export function useLiveStats(): LiveStats | null {
  const view = useStore((s) => s.view);
  const sess = useStore((s) => s.sessions.find((x) => x.id === s.view));
  const alias = useStore((s) => s.devices.find((d) => d.code === (sess?.code ?? ""))?.alias ?? null);
  const [live, setLive] = useState<LiveStats | null>(null);
  useEffect(() => {
    if (!sess) {
      setLive(null);
      return;
    }
    const name = alias || sess.hostName || fmtCode(sess.code);
    const read = () => {
      if (sess.state !== "live") {
        setLive((cur) => (cur === null ? cur : null));
        return;
      }
      const st = sess.stats;
      const fps = Math.round(st.fps);
      const rtt = st.rttMs == null ? null : Math.round(st.rttMs);
      const enc = sess.encoder;
      const syncMs = sess.syncActive && sess.syncStats.videoDelayMs >= 5 ? Math.round(sess.syncStats.videoDelayMs) : null;
      const next: LiveStats = {
        name,
        fps,
        rtt,
        direct: st.direct,
        lan: sess.lan !== null,
        kbps: st.kbps,
        width: st.width,
        height: st.height,
        codec: enc ? CODEC_LABEL[enc.codec] ?? enc.codec : null,
        codecName: enc?.name ?? "",
        hw: !!enc?.hardware,
        syncMs,
      };
      setLive((cur) => {
        if (!cur) return next;
        // 迟滞：帧率差 1 以内、延迟差 2ms 以内、码率变化不到 5% 就不换字。
        // 原生那颗胶囊照 data-native-text 画，字一变就重建，数字一跳就重建会一直抖
        const rttQuiet = cur.rtt === null ? next.rtt === null : next.rtt !== null && Math.abs(cur.rtt - next.rtt) <= 2;
        const kbpsQuiet = cur.kbps === 0 ? next.kbps === 0 : Math.abs(cur.kbps - next.kbps) <= Math.max(8, cur.kbps * 0.05);
        if (
          cur.name === next.name &&
          cur.direct === next.direct &&
          cur.lan === next.lan &&
          cur.width === next.width &&
          cur.height === next.height &&
          cur.codec === next.codec &&
          cur.hw === next.hw &&
          cur.syncMs === next.syncMs &&
          Math.abs(cur.fps - next.fps) <= 1 &&
          rttQuiet &&
          kbpsQuiet
        ) {
          return cur;
        }
        return next;
      });
    };
    read();
    const id = window.setInterval(read, 1000);
    return () => window.clearInterval(id);
  }, [sess, view, alias]);
  return live;
}

/** 窗口有多宽：胶囊的字按它分档，越窄写得越少（原生那边只照这串字画，量不出「还剩多少位置」）。
 *  满宽时「在线 · 名字 · 60 fps · 23 ms · 直连」；挤了依次：延迟去掉空格、藏掉设备名、藏掉通路，
 *  只留「在线 · 60 fps · 23ms」；再窄就只剩状态本身。几步之间留 40px 迟滞，拖动窗口不会来回跳字。 */
function useCapsuleWidth(): number {
  const [w, setW] = useState(() => window.innerWidth);
  useEffect(() => {
    const step = 40;
    const on = () => setW((cur) => (Math.abs(window.innerWidth - cur) >= step ? window.innerWidth : cur));
    on();
    window.addEventListener("resize", on);
    return () => window.removeEventListener("resize", on);
  }, []);
  return w;
}

/** 标签栏右侧的服务器状态：**只显示**，不接点击。
 *
 *  沿革：先是点开一张自己的详情卡（ServerPanel，写帧率 / 延迟 / 码率 / 分辨率 / 编码 / 通路 / 音画同步）；
 *  后来卡取消了，点它改成打开当前会话的功能面板（那些数字挪到面板设备名下面，见 SessionView 的
 *  `LiveInfo`）；现在连这一下也去掉——状态和实时数字在胶囊上已经直接读得到，点开面板纯属多一步，
 *  而且它和旁边的「功能」键挨着，误点就弹面板。要看详细数字就去功能面板。
 *  因此它也不再登记进原生标题栏按钮（没有 `data-native-*`）：系统那边不再画成一颗可按压的玻璃键，
 *  改由网页画成一块静态胶囊（见 styles.css 的 `.server-ind.readonly`）。 */
export function ServerIndicator({ float = false }: { float?: boolean } = {}) {
  const t = useT();
  const status = useStore(serverStatus);
  const server = useStore((s) => s.server);
  const app = useStore((s) => s.app);
  const live = useLiveStats();
  const winW = useCapsuleWidth();
  const label = t(`server.${server.state}`);
  // 连上并且在跑的时候，这行字把「帧率 · 延迟 · 通路」一并写出来——
  // 胶囊本来就按文字撑宽度，多几个字就长一点，画面顶端那条悬浮条不用再另开一块信息区。
  // 位置不够就按上面的顺序往回收：延迟先去掉空格，再藏设备名，最后藏通路，帧率和延迟始终保留。
  const text = (() => {
    const short = t(`server.short.${status}`);
    if (!(live && status === "connected")) return short;
    // 胶囊里不写设备名（连的是哪台看标签页就够）：状态 + 实时数字，名字只在悬停提示里
    const ms = live.rtt == null ? "— ms" : `${live.rtt} ms`;
    // 走的是哪条路有三态：同一个网段里直接连上（局域网直连）/ 打洞直连 / 服务器中转
    const route = t(live.lan ? "session.lan" : live.direct ? "session.direct" : "session.relayed");
    // 码率是被控端压得狠不狠、画面为什么糊的第一手数字，宽窗口下跟着一起写；
    // 窗口窄了它先让位（延迟和帧率是「卡不卡」的判断依据，任何时候都留）
    const kbps = live.kbps > 0 ? ` · ${fmtKbps(live.kbps)}` : "";
    if (winW >= 1100) return `${short} · ${live.fps} fps · ${ms}${kbps} · ${route}`;
    if (winW >= 760) return `${short} · ${live.fps} fps · ${ms.replace(" ", "")} · ${route}`;
    if (winW >= 620) return `${short} · ${live.fps} fps · ${ms.replace(" ", "")}`;
    return short;
  })();
  return (
    <div className="menu-anchor">
      {/* 只读状态牌：不挂 `data-native-*`（原生标题栏不会再画成一颗粒可按的玻璃键），
          也没有 onClick——点它什么都不发生。`readonly` 让 styles.css 里那条「原生化后网页让位」
          的规则放过它，照旧由网页画这块静态胶囊；`title` 只留给悬停看服务器地址。 */}
      <span
        className={`server-ind readonly ${status} ${server.state === "connecting" ? "trying" : ""} ${float ? "in-bar" : ""}`}
        // 不是控件，别让读屏当按钮念（role="img" 才让 aria-label 生效）
        role="img"
        title={`${t("server.title")} · ${label}${app && server.state === "connected" ? ` · ${app.server}` : ""}`}
        aria-label={`${t("server.title")} · ${label}${app && server.state === "connected" ? ` · ${app.server}` : ""}`}
      >
        <span className="dot" />
        <span className="server-ind-text">{text}</span>
      </span>
    </div>
  );
}

/**
 * 改服务器地址和证书指纹（桌面版）。规则和 Rust 的一样（见 server-config.ts），填得不对时就在输入框下面说明、不让保存。
 * 保存后 Rust 写进 config.toml，本机的被控端和控制台马上换过去；`changed`：设置变了（和控制端服务的连接会断开一下）
 */
export function ServerForm({ onCancel, onSaved }: { onCancel: () => void; onSaved: (cfg: ServerConfig, changed: boolean) => void }) {
  const t = useT();
  const settings = api.serverSettings!;
  const [cfg, setCfg] = useState<ServerConfig | null>(null);
  const [address, setAddress] = useState("");
  const [fingerprint, setFingerprint] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<Problem | null>(null);
  const addressId = useId();
  const fpId = useId();

  useEffect(() => {
    let live = true;
    settings.get().then(
      (c) => {
        if (!live) return;
        setCfg(c);
        setAddress(c.server);
        setFingerprint(c.fingerprint);
      },
      (e) => live && setError(toProblem(e)),
    );
    return () => {
      live = false;
    };
  }, [settings]);

  if (!cfg) {
    return error ? (
      <div className="error-box left" role="alert">
        <IconWarn size={15} />
        <span>{problemText(error)}</span>
      </div>
    ) : (
      <div className="sp-loading">
        <span className="spinner tiny" />
      </div>
    );
  }

  const addressOk = validServer(address);
  const fp = normalizeFingerprint(fingerprint);
  const changed = address.trim() !== cfg.server || fp !== cfg.fingerprint;
  const isDefault = address.trim() === cfg.defaultServer && fp === cfg.defaultFingerprint;
  // 没有固定指纹、还是这个服务器时，给看第一次连接时记住的证书（可以和服务器日志对一下，一键固定）
  const remembered = !fp && address.trim() === cfg.server ? cfg.remembered : null;
  const canSave = addressOk && fp !== null && changed && !busy;

  const save = async () => {
    if (!canSave || fp === null) return;
    setBusy(true);
    setError(null);
    try {
      const next = await settings.set(address.trim(), fp);
      onSaved(next, next.server !== cfg.server || next.fingerprint !== cfg.fingerprint);
    } catch (e) {
      setError(toProblem(e));
      setBusy(false);
    }
  };

  return (
    <form
      className="sp-form"
      onSubmit={(e) => {
        e.preventDefault();
        void save();
      }}
    >
      <div className="sp-field">
        <label className="am-label" htmlFor={addressId}>
          {t("server.address")}
        </label>
        <input
          id={addressId}
          className={`sp-input mono ${address.trim() && !addressOk ? "invalid" : ""}`}
          value={address}
          placeholder={cfg.defaultServer}
          spellCheck={false}
          autoComplete="off"
          autoCapitalize="off"
          autoFocus
          disabled={busy}
          onChange={(e) => setAddress(e.target.value)}
        />
        {address.trim() && !addressOk && <div className="sp-invalid">{t("server.invalidAddress")}</div>}
      </div>

      <div className="sp-field">
        <label className="am-label" htmlFor={fpId}>
          {t("server.fingerprint")} <span className="sp-optional">{t("server.optional")}</span>
        </label>
        <textarea
          id={fpId}
          className={`sp-input mono ${fp === null ? "invalid" : ""}`}
          rows={2}
          value={fingerprint}
          placeholder={t("server.fingerprintPlaceholder")}
          spellCheck={false}
          autoComplete="off"
          autoCapitalize="off"
          disabled={busy}
          onChange={(e) => setFingerprint(e.target.value)}
          // 指纹里没有换行：回车和地址栏一样是保存
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault();
              void save();
            }
          }}
        />
        {fp === null ? (
          <div className="sp-invalid">{t("server.invalidFingerprint")}</div>
        ) : (
          <div className="am-hint">{t(fp ? "server.pinnedHint" : "server.unpinnedEditHint")}</div>
        )}
        {remembered && (
          <div className="sp-remembered">
            <div className="am-row-line">
              <span>{t("server.remembered")}</span>
              <button type="button" className="text-btn" disabled={busy} onClick={() => setFingerprint(remembered)}>
                {t("server.pinRemembered")}
              </button>
            </div>
            <div className="mono">{remembered}</div>
          </div>
        )}
      </div>

      <div className="am-hint">{t("server.applyHint")}</div>

      {error && (
        <div className="error-box left" role="alert">
          <IconWarn size={15} />
          <span>{problemText(error)}</span>
        </div>
      )}

      <div className="sp-actions">
        {!isDefault && (
          <button
            type="button"
            className="text-btn"
            title={t("server.useDefaultHint")} aria-label={t("server.useDefaultHint")}
            disabled={busy}
            onClick={() => {
              setAddress(cfg.defaultServer);
              setFingerprint(cfg.defaultFingerprint);
            }}
          >
            {t("server.useDefault")}
          </button>
        )}
        <span className="sp-spacer" />
        <button type="button" className="ghost-btn small" disabled={busy} onClick={onCancel}>
          {t("confirm.cancel")}
        </button>
        <button type="submit" className="primary-btn small" disabled={!canSave}>
          {busy && <span className="spinner tiny" />}
          {t("server.save")}
        </button>
      </div>
    </form>
  );
}
