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
 */
export function AppsPanel({ s }: { s: RemoteSession }) {
  const t = useT();
  useSession(s);
  const [query, setQuery] = useState("");
  const asked = useRef(false);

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
        <div className="apps-list">
          {shown.map((a) => (
            <button
              key={a.id}
              className="dd-item apps-row"
              aria-label={t("apps.row", { name: a.name, path: a.path })}
              onClick={() => {
                s.launchApp(a.id);
                s.focus();
              }}
            >
              <span className="apps-icon" aria-hidden="true">
                {a.name.slice(0, 1).toUpperCase()}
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