// 「本机」那 6 组设置：控制与配对 / 被控行为 / 启动 / 外观与语言 / 更新 / 关于。
//
// 内容基本是从原来的设置菜单（AppMenu.tsx）搬过来的：以前它是一块 320px 宽的弹出层，
// 挂在齿轮按钮下面，全屏时标题栏不渲染就点不到（Command+, 也没反应）。现在这块内容住进画面中央的
// 设置面板（见 components/SettingsPanel.tsx），一次只渲染当前选中那一组，所以这里是 6 个组件。
//
// 开关的值都在 config.toml 里（Rust 的 config::SettingsSnapshot），改一项交给 lib/settings.ts 写盘；
// 托盘菜单里也能改同一份设置，改完两边同步。
import { useEffect, useId, useState } from "react";
import {
  api,
  type LanDiscoveryMode,
  type LanIface,
  type PairedController,
  type UpdateChannel,
  type UpdateStatus,
} from "../../lib/api";
import { digitsOf, relativeTime } from "../../lib/devices";
import { kickController, useHostControllers } from "../../lib/host-controllers";
import { newCode, newPairing, useHostCodes } from "../../lib/host-codes";
import { getLang, t, useT } from "../../lib/i18n";
import { updateProblemText } from "../../lib/messages";
import { keys } from "../../lib/keys";
import { OS } from "../../lib/platform";
import { changeSetting, useSettings } from "../../lib/settings";
import { useStore } from "../../lib/store";
import { THEMES, setThemePref, useResolvedTheme, useThemePref, type ThemePref } from "../../lib/theme";
import { IconDown, IconRefresh } from "../Icons";
import { Logo } from "../Logo";
import { Group, GroupHint, Keys, Row, Toggle, breakablePath, CopyButton } from "./Section";
import { LangSwitch } from "./LangSwitch";

// ───────────────────── 控制与配对 ─────────────────────

/** 控制与配对：本机叫什么、这台电脑的控制码和配对码、控制台自己的键盘快捷键 */
export function ControlGroup() {
  const t = useT();
  const app = useStore((s) => s.app);
  const web = api.kind === "web";
  return (
    <Group title={t("settings.section.control")} scope="local">
      <Row label={t("menu.name")} hint={web ? t("menu.nameHintWeb") : undefined}>
        <span className="am-value" title={web ? t("menu.nameHintWeb") : (app?.hostname ?? undefined)}>
          {app?.hostname || t("common.thisComputer")}
        </span>
      </Row>
      {/* 这几个码是"这台电脑被别人连"时用的：网页版控制台所在的那台电脑没有本机被控端，没有可显示的东西 */}
      {!web && <HostCodeRows />}
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("menu.shortcuts")}</span>
          <span className="muted small">{t("menu.shortcutsHint")}</span>
        </div>
      </div>
      <div className="am-keys">
        <Keys keys={[keys("mod", "t")]}>{t("shortcut.newTab")}</Keys>
        <Keys keys={[keys("mod", "w")]}>{t("shortcut.closeTab")}</Keys>
        <Keys keys={[keys("mod", "tab")]}>{t("shortcut.nextTab")}</Keys>
        <Keys keys={[keys("mod", "1~9")]}>{t("shortcut.nthTab")}</Keys>
        <Keys keys={[keys("mod", "shift", "t")]}>{t("shortcut.reopen")}</Keys>
        {/* 会话里的那一个（见 components/SessionView.tsx）：不进设置也能切「让对方窗口铺满」 */}
        <Keys keys={[keys("mod", "shift", "f")]}>{t("shortcut.fillWindows")}</Keys>
      </div>
    </Group>
  );
}

/**
 * 控制码、配对码这两行。
 *
 * 值都由 Rust 给出（见 lib/host-codes.ts）：控制码要连上中转服务器才有，配对码要等被控端启动——
 * 所以两种"还没有"各说各的，别留空行让人以为坏了
 */
function HostCodeRows() {
  const t = useT();
  const codes = useHostCodes();
  if (!codes) {
    return (
      <Row label={t("settings.controlCode")}>
        <span className="muted small">{t("settings.loading")}</span>
      </Row>
    );
  }
  return (
    <>
      <CodeRow
        label={t("settings.controlCode")}
        code={codes.code}
        pending={t("settings.controlCodePending")}
        hint={t("settings.controlCodeHint")}
        pendingHint={t("settings.controlCodeOfflineHint")}
        // 还没有码时不给「更换」：控制码由中转服务器分配，没连上就没有可换的
        onChange={codes.code ? newCode : undefined}
      />
      <CodeRow
        label={t("settings.pair.title")}
        code={codes.pairing}
        pending={t("settings.pair.codePending")}
        hint={codes.pairingLocked ? t("settings.pair.codeLocked") : t("settings.pair.codeHint")}
        pendingHint={t("settings.pair.codeOfflineHint")}
        // 配对暂停（有人多次输错）时正是靠换一个码恢复，所以这时也要能换
        onChange={newPairing}
      />
    </>
  );
}

/**
 * 一个 6 位码：有值时放大显示、可复制、可更换；没有时说清楚为什么没有（pending），别留空。
 *
 * 显示的是 Rust 分好组的写法（`123 456`，见 qhand_proto::format_code / format_pairing），
 * 复制出去的是纯数字（`digitsOf`）：对方要输入的、后端认的都是纯数字。
 * `onChange` 不传就是不提供「更换」（控制码还不知道是几时）。换码失败时只在下面那行说一句，
 * 不弹窗——失败基本只有一个原因（被控端没在跑），说清楚比弹个框省事
 */
function CodeRow(props: {
  label: string;
  code: string | null;
  pending: string;
  hint: string;
  pendingHint: string;
  onChange?: () => Promise<void>;
}) {
  const t = useT();
  const { label, code, pending, hint, pendingHint, onChange } = props;
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const change = () => {
    if (!onChange || busy) return;
    setBusy(true);
    setFailed(false);
    void onChange()
      .catch(() => setFailed(true))
      .finally(() => setBusy(false));
  };
  return (
    <div className="am-row am-stack">
      <div className="am-row-line">
        <span className="am-label">{label}</span>
        {code && (
          <span className="am-code-actions">
            <CopyButton text={digitsOf(code)} />
            {onChange && (
              // 和左边的复制按钮同一档（chip-btn、同样带图标）：两件事挨着做，样式上不该分主次
              <button type="button" className="chip-btn" disabled={busy} onClick={change}>
                <IconRefresh size={13} />
                <span>{t(busy ? "settings.codeChanging" : "settings.codeChange")}</span>
              </button>
            )}
          </span>
        )}
      </div>
      <div className={code ? "am-code" : "am-code muted"}>{code ?? pending}</div>
      <div className={failed ? "am-hint warn" : "am-hint"}>
        {!code ? pendingHint : failed ? t("settings.codeChangeFailed") : hint}
      </div>
    </div>
  );
}

// ───────────────────── 被控行为 ─────────────────────

/**
 * 「谁在控制本机」：分组第一排。正在被控制时列出控制端的计算机名和安全码，并在行内断开
 * （一个也能断，多个可以逐个断、也可以一次全断）；没有人控制时只说一句空闲。
 *
 * 名单由 Rust 给出（见 lib/host-controllers.ts）：谁连进来了只有被控端知道。
 * 有人控制时整行换成强调色（.am-controlling.live），一眼能看出来
 */
function ControllersRow() {
  const t = useT();
  const list = useHostControllers();
  // 断开进行中的那个：会话号（字符串，见 HostController.sessionId）或者 "all"
  const [busy, setBusy] = useState<string | null>(null);
  // 网页版控制台所在的那台电脑没有本机被控端：这一行不显示
  if (!api.hostControllers) return null;
  const kick = (sessionId?: string) => {
    setBusy(sessionId ?? "all");
    void kickController(sessionId).finally(() => setBusy(null));
  };
  const n = list?.length ?? 0;
  return (
    <div className={`am-row am-stack am-controlling${n > 0 ? " live" : ""}`}>
      <div className="am-row-line">
        <span className="am-label">{t("settings.controlling")}</span>
        {list === null ? (
          <span className="muted small">{t("settings.loading")}</span>
        ) : n > 0 ? (
          // 一个：断开它自己；多个：这一下断开所有（逐个断在下面每一行里）
          <button
            type="button"
            className="chip-btn danger"
            disabled={busy !== null}
            onClick={() => kick(n > 1 ? undefined : list[0].sessionId)}
          >
            {n > 1 ? t("settings.kickAll") : t("settings.kick")}
          </button>
        ) : (
          // 没人控制：这一行留在原地报个平安，不用等到有人连进来才冒出来
          <span className="am-controlling-idle">{t("settings.controllingNone")}</span>
        )}
      </div>
      {n > 0 && (
        <>
          {/* 只有一个时名单里就那一行，不用再点一遍数量 */}
          {n > 1 && <div className="am-controlling-count">{t("settings.controllingCount", { n })}</div>}
          <ul className="am-controlling-list">
            {list?.map((c) => (
              <li key={c.sessionId}>
                {/* 控制端没报名字（老版本）时用 IP 顶上，总比空着好 */}
                <span className="am-controlling-name" title={c.ip}>
                  {c.name || c.ip}
                </span>
                {/* 对方的地址：不藏在提示里，直接写出来（和手机端「共享本机」页一致） */}
                {c.name && <span className="am-controlling-ip">{c.ip}</span>}
                {c.safety && (
                  <span className="am-controlling-safety" title={t("settings.controllingSafety")}>
                    {c.safety}
                  </span>
                )}
                {n > 1 && (
                  <button
                    type="button"
                    className="chip-btn danger"
                    disabled={busy !== null}
                    onClick={() => kick(c.sessionId)}
                  >
                    {t("settings.kick")}
                  </button>
                )}
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

/**
 * 「配对过的控制端」：连过一次、记住了身份的控制端，下次可以不再输配对码直接连。
 *
 * 名单在 config.toml 的 `[[paired]]` 里（见 Rust 的 status::PairedController）：这里只负责显示，
 * 移除交给 Rust（`host_forget_paired`）——运行中的被控端立刻不认它，写盘之后重启也照样有效。
 * 名单不长（最多 64 条），每次改完重读一遍就够了，不另挂事件
 */
function PairedRow() {
  const t = useT();
  const [list, setList] = useState<PairedController[] | null>(null);
  const [busy, setBusy] = useState<string | "all" | null>(null);
  const source = api.hostPaired;
  const reload = () => {
    if (!source) return;
    source.list().then(setList, () => setList([]));
  };
  useEffect(() => {
    let live = true;
    source?.list().then(
      (c) => {
        if (live) setList(c);
      },
      () => {
        if (live) setList([]);
      },
    );
    return () => {
      live = false;
    };
  }, [source]);
  // 网页版控制台所在的那台电脑没有本机被控端：这一块不显示
  if (!source) return null;
  const forget = (key?: string) => {
    setBusy(key ?? "all");
    const run = key ? source.forget(key) : source.forgetAll();
    // 被控端没在跑时会报错：按钮回到可点，名单照旧（下次打开面板还会再读一次）
    void run
      .catch(() => {})
      .finally(() => {
        setBusy(null);
        reload();
      });
  };
  const n = list?.length ?? 0;
  const locale = getLang() === "zh" ? "zh-CN" : "en";
  return (
    <div className="am-row am-stack">
      <div className="am-row-line">
        <span className="am-label">{t("settings.paired")}</span>
        {list === null ? (
          <span className="muted small">{t("settings.loading")}</span>
        ) : n > 0 ? (
          <button
            type="button"
            className="chip-btn danger"
            disabled={busy !== null}
            onClick={() => forget()}
          >
            {t("settings.pairedForgetAll")}
          </button>
        ) : (
          <span className="muted small">{t("settings.pairedNone")}</span>
        )}
      </div>
      {n > 0 && (
        <ul className="am-controlling-list">
          {list?.map((c) => (
            <li key={c.key}>
              {/* 老版本的控制端没报名字：给一句通用的，不留空行 */}
              <span className="am-controlling-name" title={c.key}>
                {c.name || t("settings.pairedUnnamed")}
              </span>
              <span className="am-controlling-ip">{relativeTime(c.since, Date.now(), locale)}</span>
              <button
                type="button"
                className="chip-btn danger"
                disabled={busy !== null}
                onClick={() => forget(c.key)}
              >
                {t("settings.pairedForget")}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** 被控行为：这台电脑被别人控制时怎么表现（都是本机的 config.toml） */
export function HostGroup() {
  const t = useT();
  const s = useSettings();
  return (
    <Group title={t("settings.section.host")} scope="local">
      <ControllersRow />
      <PairedRow />
      <GroupHint>{t("settings.host.hint")}</GroupHint>
      <Toggle
        label={t("settings.lockOnEnd")}
        hint={t("settings.lockOnEndHint")}
        checked={s?.lock_on_end ?? false}
        disabled={!s}
        onChange={(on) => void changeSetting("lock_on_end", on)}
      />
      <Toggle
        label={t("settings.preventSleep")}
        hint={t("settings.preventSleepHint")}
        checked={s?.prevent_sleep ?? false}
        disabled={!s}
        onChange={(on) => void changeSetting("prevent_sleep", on)}
      />
      {/* 采集声音时本机静音、暂停隔空投送：都是 macOS 上的事（见 config.rs 的 mute_local_audio / pause_awdl） */}
      {OS === "mac" && (
        <Toggle
          label={t("settings.muteLocal")}
          hint={t("settings.muteLocalHint")}
          checked={s?.mute_local_audio ?? false}
          disabled={!s}
          onChange={(on) => void changeSetting("mute_local_audio", on)}
        />
      )}
      <Toggle
        label={t("settings.autoUnlock")}
        hint={t("settings.autoUnlockHint")}
        checked={s?.auto_unlock ?? false}
        disabled={!s}
        onChange={(on) => void changeSetting("auto_unlock", on)}
      />
      {OS === "mac" && (
        <Toggle
          label={t("settings.pauseAwdl")}
          hint={t("settings.pauseAwdlHint")}
          checked={s?.pause_awdl ?? false}
          disabled={!s}
          onChange={(on) => void changeSetting("pause_awdl", on)}
        />
      )}
      <Toggle
        label={t("settings.privacyMode")}
        hint={t("settings.privacyModeHint")}
        checked={s?.privacy_mode ?? false}
        disabled={!s}
        onChange={(on) => void changeSetting("privacy_mode", on)}
      />
      <LanDiscoveryRow />
    </Group>
  );
}

/** 局域网发现的三档（见 qhand_proto::discovery::LanDiscovery）：默认完整档。
 *
 *  单独一个组件是因为它走的是另一条路：值在 Rust 的发现模块里也有一份（发现开没开、广播发不发），
 *  所以读写用 `lan_mode` / `lan_set_mode`（写盘之后发现和局域网入口马上跟着换），
 *  改完 Rust 会推 `settings-changed`，上面那些开关跟着刷新 */
function LanDiscoveryRow() {
  const t = useT();
  const s = useSettings();
  const [mode, setMode] = useState<LanDiscoveryMode | null>(null);
  // 初值问一次发现模块（网页版没有局域网，api.lan 为空时用设置里的那份）
  useEffect(() => {
    let alive = true;
    api.lan?.mode().then(
      (m) => alive && setMode(m),
      () => {},
    );
    return () => {
      alive = false;
    };
  }, []);
  const current = mode ?? s?.lan_discovery ?? "full";
  const choose = (next: LanDiscoveryMode) => {
    if (next === current) return;
    // 先在界面上换过去（和 lib/settings.changeSetting 一样：请求失败再拨回来由 settings-changed 兜着）
    setMode(next);
    void api.lan?.setMode(next).catch((e) => {
      setMode(null);
      console.warn("can't change the LAN discovery mode", e);
    });
  };
  return (
    <div className="am-row am-stack">
      <div className="am-row-line">
        <span className="am-label">{t("settings.lanDiscovery")}</span>
        <div className="segmented" role="group" aria-label={t("settings.lanDiscovery")}>
          {LAN_MODES.map((m) => (
            <button
              key={m}
              className={current === m ? "active" : ""}
              aria-pressed={current === m}
              disabled={!s}
              onClick={() => choose(m)}
            >
              {t(`settings.lanDiscovery.${m}` as const)}
            </button>
          ))}
        </div>
      </div>
      <div className="am-hint">{t(`settings.lanDiscoveryHint.${current}` as const)}</div>
      {/* 「只发现别人」「关闭」两档根本不广播，挑网卡没意义，不显示 */}
      {current === "full" ? <LanIfaceRow /> : null}
      <LanPortRow />
    </div>
  );
}

/** 局域网入口的端口（见 Rust 的 `config::lan_port`）：固定了别人才能手输 `ip:端口` 连进来，
 *  对方没开"被发现"时也能连。改完写盘 + 让入口按新端口重起（`settings_set` 里那条路） */
function LanPortRow() {
  const t = useT();
  const s = useSettings();
  const saved = s?.lan_port ?? 60000;
  const [text, setText] = useState(String(saved));
  const [bad, setBad] = useState(false);

  // 外面改了（别的窗口、配置文件）：跟着显示新的
  useEffect(() => setText(String(saved)), [saved]);

  const commit = () => {
    const port = Number.parseInt(text.trim(), 10);
    // 0 交给系统挑；其它小于 1024 的是系统保留端口，Rust 那边也不收
    if (!Number.isFinite(port) || port < 0 || port > 65535 || (port !== 0 && port < 1024)) {
      setBad(true);
      setText(String(saved));
      return;
    }
    setBad(false);
    if (port !== saved) void changeSetting("lan_port", port);
  };

  return (
    <div className="am-row am-stack">
      <div className="am-row-line">
        <span className="am-label">{t("settings.lanPort")}</span>
        <input
          className="sp-input lan-port-input"
          inputMode="numeric"
          value={text}
          disabled={!s}
          aria-invalid={bad}
          onChange={(e) => setText(e.target.value.replace(/[^0-9]/g, ""))}
          onBlur={commit}
          onKeyDown={(e) => {
            if (e.key === "Enter") e.currentTarget.blur();
          }}
        />
      </div>
      <div className="am-hint">{t("settings.lanPortHint")}</div>
    </div>
  );
}

/** 从哪块网卡广播（见 Rust 的 `qhand_link::discover::iface`）：默认每块能用的网卡都发。
 *
 *  多网卡（虚拟网卡、回环）时有意义：指定一块，UDP 广播和 mDNS 公告都只走它，对面不会拿到
 *  另一块连不上的地址。收不受影响，哪块网卡来的都收。
 *  单独一个组件是因为它走的是另一条路：值同时影响发现模块（广播的目的地址、mDNS 注册的地址），
 *  所以读写用 `lan_ifaces` / `lan_set_iface`，写盘之后发现马上跟着重开两条通道 */
function LanIfaceRow() {
  const t = useT();
  const s = useSettings();
  const [list, setList] = useState<LanIface[] | null>(null);
  const [busy, setBusy] = useState(false);
  const current = s?.lan_iface ?? "";

  // 打开面板时读一次网卡；选完再读一次（`selected` 跟着更新，网卡的地址也可能变了）
  const load = () => {
    api.lan?.ifaces().then(setList, () => {});
  };
  useEffect(load, []);

  const choose = (name: string) => {
    if (name === current || busy) return;
    setBusy(true);
    void api.lan
      ?.setIface(name === "" ? null : name)
      .catch((e) => console.warn("can't change the LAN broadcast interface", e))
      .finally(() => {
        setBusy(false);
        load();
      });
  };

  // 选过的那块现在不在了（拔了网卡、换了名字）：照实说，别让它悄悄退回"所有网卡"
  const missing = current !== "" && list !== null && !list.some((i) => i.name === current);
  return (
    <div className="am-row am-stack">
      <div className="am-row-line">
        <span className="am-label">{t("settings.lanIface")}</span>
        <select
          className="sp-input"
          value={current}
          disabled={!s || busy || list === null}
          aria-label={t("settings.lanIface")}
          onChange={(e) => choose(e.target.value)}
        >
          <option value="">{t("settings.lanIface.all")}</option>
          {(list ?? []).map((i) => (
            <option key={i.name} value={i.name} disabled={!i.usable}>
              {i.usable
                ? `${i.name} · ${i.ip}`
                : `${i.name} · ${t("settings.lanIface.unusable")}`}
            </option>
          ))}
          {missing ? (
            <option value={current}>{`${current} · ${t("settings.lanIface.missing")}`}</option>
          ) : null}
        </select>
      </div>
      <div className="am-hint">
        {t(missing ? "settings.lanIfaceHint.missing" : "settings.lanIfaceHint")}
      </div>
    </div>
  );
}

/** 三档，顺序就是界面上的顺序：关闭 / 只发现别人 / 完整 */
const LAN_MODES: LanDiscoveryMode[] = ["off", "receive-only", "full"];

// ───────────────────── 启动 ─────────────────────

/** 启动：开机登录时自动启动（macOS 改系统的登录项，Windows 改服务里的被控端） */
export function StartupGroup() {
  const t = useT();
  const s = useSettings();
  return (
    <Group title={t("settings.section.startup")} scope="local">
      <Toggle
        label={t("settings.autostart")}
        hint={t(OS === "mac" ? "settings.autostartHint.mac" : OS === "win" ? "settings.autostartHint.win" : "settings.autostartHint")}
        checked={s?.autostart ?? false}
        disabled={!s}
        onChange={(on) => void changeSetting("autostart", on)}
      />
    </Group>
  );
}

// ───────────────────── 外观与语言 ─────────────────────

/** 外观：跟随系统 / 浅色 / 深色（跟随系统时写出系统现在是什么）；语言：中文 / EN */
export function LookGroup() {
  const t = useT();
  const pref = useThemePref();
  const resolved = useResolvedTheme();
  const choose = (p: ThemePref) => {
    setThemePref(p);
    void api.setTheme(p);
  };
  return (
    <Group title={t("settings.section.look")} scope="local">
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("theme.title")}</span>
          <div className="segmented lang-switch" role="group" aria-label={t("theme.title")}>
            {THEMES.map((p) => (
              <button key={p} className={pref === p ? "active" : ""} aria-pressed={pref === p} onClick={() => choose(p)}>
                {t(`theme.${p}` as const)}
              </button>
            ))}
          </div>
        </div>
        <div className="am-hint">
          {pref === "system" ? t(`theme.systemNow.${resolved}` as const) : t(`theme.hint.${pref}` as const)}
        </div>
      </div>
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("menu.language")}</span>
          <LangSwitch />
        </div>
        <div className="am-hint">{t("settings.langHint")}</div>
      </div>
      {/* 画质、帧率这些是「连着的那一路」的参数，一项一份、会话关了就没意义，
          所以仍然在画面右上角的画质面板里调，这里只说明从哪进——不在设置里再抄一份 */}
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("settings.qualityEntry")}</span>
        </div>
        <div className="am-hint">{t("settings.qualityEntryHint")}</div>
      </div>
    </Group>
  );
}

// ───────────────────── 更新 ─────────────────────

const CHANNELS: UpdateChannel[] = ["stable", "prerelease"];

/**
 * 自动更新（桌面版，有更新源的构建才有）：现在怎么样、一个按钮（检查 / 更新 / 重试）、更新通道、自动检查。
 * 检查、下载、安装都在 Rust 里（托盘菜单里也有同样的选项），这里只显示和转达
 */
export function UpdateGroup() {
  const t = useT();
  const u = useStore((s) => s.update);
  const updates = api.updates;
  const autoId = useId();
  if (!u?.enabled || !updates) return <UpdateUnavailable />;
  const release = "release" in u ? u.release : null;
  const pct = u.state === "downloading" && u.total > 0 ? Math.min(100, Math.floor((u.received * 100) / u.total)) : 0;
  const showRestartHint = u.canInstall && (u.state === "available" || (u.state === "failed" && release));
  return (
    <Group title={t("settings.section.update")} scope="local">
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("update.title")}</span>
          <UpdateButton u={u} />
        </div>
        <div className={`am-update ${u.state}`} role={u.state === "failed" ? "alert" : undefined}>
          <span>{updateStateText(u)}</span>
          {release?.prerelease && <span className="badge warn">{t("update.prereleaseBadge")}</span>}
          {release && (
            <button className="am-link" onClick={() => void updates.openPage()}>
              {t("update.notes")}
            </button>
          )}
        </div>
        {u.state === "downloading" && (
          <div className="am-progress" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100}>
            <div style={{ width: `${pct}%` }} />
          </div>
        )}
        {showRestartHint && <div className="am-hint">{t("update.restartHint")}</div>}
        {!u.canInstall && release && <div className="am-hint">{t("update.manualHint")}</div>}
      </div>
      <div className="am-row am-stack">
        <div className="am-row-line">
          <span className="am-label">{t("update.channel")}</span>
          <div className="segmented lang-switch" role="group" aria-label={t("update.channel")}>
            {CHANNELS.map((c) => (
              <button
                key={c}
                className={u.channel === c ? "active" : ""}
                aria-pressed={u.channel === c}
                onClick={() => void updates.setChannel(c)}
              >
                {t(`update.channel.${c}` as const)}
              </button>
            ))}
          </div>
        </div>
        <div className="am-hint">{t(`update.channelHint.${u.channel}` as const)}</div>
      </div>
      <div className="am-row" title={t("update.autoHint")}>
        <label className="am-label" htmlFor={autoId}>
          {t("update.auto")}
        </label>
        <input
          id={autoId}
          type="checkbox"
          className="switch"
          checked={u.autoCheck}
          onChange={(e) => void updates.setAutoCheck(e.target.checked)}
        />
      </div>
    </Group>
  );
}

/** 这个构建没有更新源（自己编译的、网页版）：说明一下，不显示一堆用不上的按钮 */
function UpdateUnavailable() {
  const t = useT();
  return (
    <Group title={t("settings.section.update")} scope="local">
      <Row label={t("update.title")}>
        <span className="muted small">{t("update.unavailable")}</span>
      </Row>
    </Group>
  );
}

/** 更新现在怎么样了 */
function updateStateText(u: UpdateStatus): string {
  switch (u.state) {
    case "idle":
      return t("update.idle");
    case "checking":
      return t("update.checking");
    case "upToDate":
      return t("update.upToDate");
    case "available":
      return t("update.available", { version: u.release.version });
    case "downloading": {
      const pct = u.total > 0 ? Math.min(100, Math.floor((u.received * 100) / u.total)) : 0;
      return t("update.downloading", { version: u.release.version, pct });
    }
    case "installing":
      return t("update.installing", { version: u.release.version });
    case "failed": {
      const reason = updateProblemText(u.problem);
      return u.release
        ? t("update.failedInstall", { version: u.release.version, reason })
        : t("update.failedCheck", { reason });
    }
  }
}

/** 更新那一行右边的按钮：找到了新版本是"更新"（不能自己装时是"去下载"），没能更新是"重试"，其它时候是"检查更新" */
function UpdateButton({ u }: { u: UpdateStatus }) {
  const t = useT();
  const updates = api.updates;
  if (!updates || u.state === "downloading" || u.state === "installing") return null;
  const release = "release" in u ? u.release : null;
  const manual = !u.canInstall || (u.state === "failed" && u.problem.kind === "noPermission");
  if (release) {
    const label = manual ? t("update.download") : t(u.state === "failed" ? "update.retry" : "update.install");
    // 图标和文字不能糊成一片：accent 按钮上文字是纯白，图标单独压一档不透明度（见 styles.css 的
    // `.chip-btn.accent > svg`），一眼能看出这是「下载并更新」的按钮
    return (
      <button className="chip-btn accent" onClick={() => void updates.install()}>
        <IconDown size={13} />
        <span>{label}</span>
      </button>
    );
  }
  return (
    <button className="chip-btn" disabled={u.state === "checking"} onClick={() => void updates.check()}>
      <IconRefresh size={13} className={u.state === "checking" ? "spin" : undefined} />
      <span>{t("update.check")}</span>
    </button>
  );
}

// ───────────────────── 关于 ─────────────────────

/** 关于：是什么、什么版本、配置文件和我的设备保存在哪（长路径可复制） */
export function AboutGroup() {
  const t = useT();
  const app = useStore((s) => s.app);
  const web = api.kind === "web";
  const [signedIn, setSignedIn] = useState(false);
  useEffect(() => {
    let alive = true;
    void api.needsLogin?.().then((on) => {
      if (alive) setSignedIn(on);
    });
    return () => {
      alive = false;
    };
  }, []);
  const version = t(web ? "menu.versionWeb" : "menu.version", { version: app?.version ?? "—" });
  return (
    <Group title={t("settings.section.about")} scope="local">
      <div className="settings-about">
        <Logo size={38} />
        <div className="am-head-text">
          <div className="am-name">Qhand</div>
          <div className="muted small">{version}</div>
        </div>
      </div>
      {/* 设置、本机的控制码、我的设备都在这个文件里 */}
      {app?.configPath && (
        <div className="am-row am-stack" title={t("menu.configHint")}>
          <div className="am-row-line">
            <span className="am-label">{t("menu.config")}</span>
            <CopyButton text={app.configPath} />
          </div>
          <div className="am-path">{breakablePath(app.configPath)}</div>
        </div>
      )}
      <div className="am-row am-stack">
        <div className="am-hint">{web ? t("settings.about.hintWeb") : t("settings.about.hint")}</div>
      </div>
      {/* 网页版的登录状态是一个长期 Cookie：公用电脑、或者想换个人用，得有个正经的退出口。
          服务端没设访问密码时没有"登录"可言，这一行就不出现 */}
      {web && signedIn && (
        <div className="am-row am-stack">
          <div className="am-row-line">
            <span className="am-label">{t("settings.logout")}</span>
            <button className="ghost-btn" onClick={() => void api.logout?.()}>
              {t("settings.logoutAction")}
            </button>
          </div>
          <div className="am-hint">{t("settings.logoutHint")}</div>
        </div>
      )}
    </Group>
  );
}
