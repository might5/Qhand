import { useEffect, useMemo, useRef, useState } from "react";
import type { AppEntry } from "../lib/api";
import { useT } from "../lib/i18n";
import type { RemoteSession } from "../lib/session";
import { useSession } from "../lib/store";
import { IconApps, IconRefresh } from "./Icons";

/**
 * 应用资源库（工具栏「应用」二级页）：对方电脑上装了什么，点一下就在那台机器上打开。
 *
 * 清单是问了才扫的（见 `RemoteSession.refreshApps`）：打开这一页时问一次，之后点「重新读取」再问——
 * 刚在对方机器上装的东西，重新读一次就有了。搜索只在本机过滤（几百个应用，不用惊动对方）。
 *
 * 点了之后不关面板：连着开几个（编辑器 + 浏览器 + 终端）是常人的做法。开没开起来这边看不到
 * （对方不回执），所以这里不做"已打开"的提示，免得说了假话。
 *
 * 图标是按需要的（见 `RemoteSession.requestAppIcon`）：滚到哪几行就要哪几个，不要的不问——
 * 几百个应用一次全要，慢网络下会把画面挤住。没回来之前用名字的首字母顶着，回不来的一直顶着。
 */
export function AppsPanel({ s }: { s: RemoteSession }) {
  const t = useT();
  useSession(s);
  const [query, setQuery] = useState("");
  const asked = useRef(false);
  const listRef = useRef<HTMLDivElement | null>(null);

  // 打开这一页问一次：对方装了什么，上一次连接时看到的清单可能已经变了
  // （asked 只挡开发模式下 StrictMode 的第二次挂载，不是缓存：面板每次打开都是新的实例）
  useEffect(() => {
    if (asked.current) return;
    asked.current = true;
    s.refreshApps();
  }, [s]);

  const list = s.apps;
  const shown: AppEntry[] = useMemo(() => {
    if (!list) return [];
    const q = query.trim().toLowerCase();
    if (!q) return list;
    return list.filter((a) => a.name.toLowerCase().includes(q) || a.path.toLowerCase().includes(q));
  }, [list, query]);

  // 滚到哪几行就要哪几个图标：在列表里盯着（滚动容器就是列表自己），露头就向对方要
  useEffect(() => {
    const root = listRef.current;
    if (!root || shown.length === 0) return;
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          const id = (e.target as HTMLElement).dataset.appId;
          io.unobserve(e.target);
          if (id) s.requestAppIcon(id);
        }
      },
      // 提前一点要：滚到跟前时图标已经在了，不至于先看到一排首字母
      { root, rootMargin: "160px 0px" },
    );
    for (const el of root.querySelectorAll<HTMLElement>("[data-app-id]")) {
      const id = el.dataset.appId;
      if (id && !s.appIcons.has(id)) io.observe(el);
    }
    return () => io.disconnect();
    // appIcons 不进依赖：图标回来了不用重看一遍（看着的那些回一个就少一个）
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [s, shown]);

  return (
    <div className="apps-panel">
      <div className="apps-head">
        <label className="apps-search">
          <IconApps size={14} />
          <input
            type="search"
            value={query}
            placeholder={t("apps.search")}
            aria-label={t("apps.search")}
            spellCheck={false}
            onChange={(e) => setQuery(e.target.value)}
          />
        </label>
        <button
          className="apps-refresh"
          title={t("apps.refresh")}
          aria-label={t("apps.refresh")}
          onClick={() => s.refreshApps()}
        >
          <IconRefresh size={15} />
        </button>
      </div>
      {list === null ? (
        <div className="apps-note">{s.appsLoading ? t("apps.loading") : t("apps.hint")}</div>
      ) : shown.length === 0 ? (
        <div className="apps-note">{list.length === 0 ? t("apps.emptyAll") : t("apps.empty")}</div>
      ) : (
        <div className="apps-list" ref={listRef}>
          {shown.map((a) => (
            <button
              key={a.id}
              className="dd-item apps-row"
              data-app-id={a.id}
              aria-label={t("apps.row", { name: a.name, path: a.path })}
              onClick={() => {
                s.launchApp(a.id);
                s.focus();
              }}
            >
              <span className="apps-icon" aria-hidden="true">
                {/* 图标回来了放图标，没有（或还没回来）放名字的首字母 */}
                {s.appIcons.get(a.id) ? (
                  <img src={s.appIcons.get(a.id) ?? ""} alt="" draggable={false} />
                ) : (
                  a.name.slice(0, 1).toUpperCase()
                )}
              </span>
              {/* 路径只在悬停时给（面板窄，一行放不下；对方报上来的路径就是点它时发回去的 id） */}
              <span className="apps-name ellipsis" title={a.path}>
                {a.name}
              </span>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}