//! 访问密码的登录页（`QHAND_WEB_PASSWORD` 设了才存在）。
//!
//! 以前靠浏览器自带的 HTTP Basic 弹窗收密码：那只框由浏览器绘制，样式改不了，第一眼很简陋。
//! 现在改成自己渲染的一页表单（`GET /login` 显示，`POST /login` 收密码），登录成功照旧发同一个
//! Cookie（见 [`crate::auth`]），所以 `/ws` 的握手也照样带得上凭据。
//!
//! 几处刻意的约束：
//! * 页面不发脚本（`script-src 'self'`，这里没有可载入的脚本文件），提交就是普通表单 POST，
//!   登录成功用 303 跳回去，避免刷新时重复提交；
//! * `next` 只接受同源的绝对路径（`/` 开头且不是 `//`），防止被当成开放重定向；
//! * 密码错时不区分「没填」和「填错」，一律 500ms 之后回同一页：和 Basic 时代的等待一致。
use std::sync::Arc;

use axum::extract::{Request, State};
use axum::http::header::{ACCEPT_LANGUAGE, LOCATION, SET_COOKIE};
use axum::http::{HeaderMap, HeaderValue, StatusCode};
use axum::response::{Html, IntoResponse, Response};
use tokio::time::{Duration, sleep};

use crate::http::{App, Conn};

/// 登录页与登录提交的路径
pub const PATH: &str = "/login";

/// 退出登录（清掉 Cookie 再回登录页）
pub const LOGOUT: &str = "/logout";

const MAX_BODY: usize = 4096;

/// 需要登录时给浏览器看的那一页
pub async fn page(State(app): State<Arc<App>>, req: Request) -> Response {
    let next =
        query_param(req.uri().query(), "next").map_or_else(|| "/".to_string(), |n| safe_next(&n));
    // 已经登录过（Cookie 还有效）就别再走一遍表单
    if let Some(auth) = &app.auth
        && auth.cookie_ok(req.headers())
    {
        return redirect(&next);
    }
    Html(render(lang(req.headers()), &next, false)).into_response()
}

/// 收密码：对了发 Cookie 跳到 `next`，错了回同一页并标一下
pub async fn submit(State(app): State<Arc<App>>, req: Request) -> Response {
    let secure = req.extensions().get::<Conn>().is_some_and(|c| c.tls);
    let headers = req.headers().clone();
    let body = match axum::body::to_bytes(req.into_body(), MAX_BODY).await {
        Ok(b) => b,
        Err(_) => return (StatusCode::BAD_REQUEST, "Qhand: form too large").into_response(),
    };
    let form = String::from_utf8_lossy(&body);
    let next = form_field(&form, "next").map_or_else(|| "/".to_string(), |n| safe_next(&n));
    let password = form_field(&form, "password").unwrap_or_default();

    let Some(auth) = &app.auth else {
        // 没设密码了（服务端刚重启换了配置）：直接把登录页让开
        return redirect(&next);
    };
    if auth.accepts(&password) {
        let mut res = redirect(&next);
        res.headers_mut().append(SET_COOKIE, auth.cookie(secure));
        return res;
    }
    // 和 Basic 时代一样的减速：让暴力猜测更难
    sleep(Duration::from_millis(500)).await;
    (
        StatusCode::UNAUTHORIZED,
        Html(render(lang(&headers), &next, true)),
    )
        .into_response()
}

/// 退出登录：把 Cookie 换成过期值，再回登录页。
/// 没有设置密码的部署点了也只是刷新一页，不做特殊处理
pub async fn logout(req: Request) -> Response {
    let secure = req.extensions().get::<Conn>().is_some_and(|c| c.tls);
    let mut res = redirect(PATH);
    res.headers_mut()
        .append(SET_COOKIE, crate::auth::Auth::clear(secure));
    res
}

/// 未登录的浏览器导航：302 到登录页，把原本要去的地方带上
pub fn to_login(req_path_and_query: &str) -> Response {
    let mut res = Response::new(axum::body::Body::empty());
    *res.status_mut() = StatusCode::FOUND;
    let target = format!(
        "{PATH}?next={}",
        percent_encode(req_path_and_query.as_bytes())
    );
    if let Ok(v) = HeaderValue::from_str(&target) {
        res.headers_mut().insert(LOCATION, v);
    }
    res
}

fn redirect(next: &str) -> Response {
    let mut res = Response::new(axum::body::Body::empty());
    *res.status_mut() = StatusCode::SEE_OTHER;
    let target = HeaderValue::from_str(next).unwrap_or_else(|_| HeaderValue::from_static("/"));
    res.headers_mut().insert(LOCATION, target);
    res
}

/// `next` 只能是同源的绝对路径：`/` 开头、不是协议相对地址、不带反斜杠与控制字符
fn safe_next(raw: &str) -> String {
    let ok = raw.starts_with('/')
        && !raw.starts_with("//")
        && !raw.contains('\\')
        && !raw.chars().any(|c| c.is_control() || c.is_whitespace());
    if ok { raw.to_string() } else { "/".to_string() }
}

enum Lang {
    Zh,
    En,
}

fn lang(headers: &HeaderMap) -> Lang {
    let raw = headers
        .get(ACCEPT_LANGUAGE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if raw.to_ascii_lowercase().starts_with("zh") {
        Lang::Zh
    } else {
        Lang::En
    }
}

fn form_field(form: &str, key: &str) -> Option<String> {
    form.split('&').find_map(|pair| {
        let (k, v) = pair.split_once('=')?;
        (percent_decode(k) == key).then(|| percent_decode(v))
    })
}

fn query_param(query: Option<&str>, key: &str) -> Option<String> {
    let q = query?;
    q.split('&').find_map(|pair| {
        let (k, v) = pair.split_once('=')?;
        (percent_decode(k) == key).then(|| percent_decode(v))
    })
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' if i + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).ok();
                match hex.and_then(|h| u8::from_str_radix(h, 16).ok()) {
                    Some(b) => {
                        out.push(b);
                        i += 3;
                    }
                    None => {
                        out.push(bytes[i]);
                        i += 1;
                    }
                }
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn percent_encode(raw: &[u8]) -> String {
    let mut out = String::with_capacity(raw.len());
    for &b in raw {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char)
            }
            // 只留 `/` 和 `?`：`&` `=` 必须编码，否则 next 里的查询串会被表单解析当成另一个字段
            b'/' | b'?' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

fn escape_html(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            c => out.push(c),
        }
    }
    out
}

/// 应用图标（和 `client/public/logo.png` 同一张图；登录页 CSP 只放开 `img-src data:`，
/// 所以这里把 96×96 的 PNG 内联成 data URI，不引用外部文件）
const LOGO: &str = r##"<img width="40" height="40" alt="" aria-hidden="true" src="data:image/png;base64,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">"##;

/// 登录页：一屏、一张卡、一个密码框（无脚本，普通表单 POST 提交）
fn render(lang: Lang, next: &str, wrong: bool) -> String {
    let (title, sub, label, placeholder, button, error, footnote, tag) = match lang {
        Lang::Zh => (
            "登录 Qhand 控制台",
            "输入访问密码，继续管理这台服务器的远程连接",
            "访问密码",
            "请输入密码",
            "登录",
            "密码不对，再试一次",
            "密码只用于本机控制台的访问校验，不会被保存到浏览器以外的地方",
            "zh-CN",
        ),
        Lang::En => (
            "Sign in to Qhand",
            "Enter the access password to manage this server's remote connections",
            "Access password",
            "Enter password",
            "Sign in",
            "That password isn't right. Try again.",
            "The password only gates this console; it is never stored outside your browser",
            "en",
        ),
    };
    let err = if wrong {
        format!(
            r#"<p class="err" role="alert"><span aria-hidden="true">!</span><span>{}</span></p>"#,
            escape_html(error)
        )
    } else {
        String::new()
    };
    format!(
        r#"<!doctype html>
<html lang="{tag}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{title} · Qhand</title>
<link rel="icon" href="data:,">
<style>
:root {{
  color-scheme: light dark;
  --bg: #f2f2f5;
  --card: #ffffff;
  --text: #14141a;
  --text-2: #5b5b66;
  --line: #d9d9e0;
  --well: #ffffff;
  --accent: #8a5f00;
  --accent-hover: #744f00;
  --accent-text: #ffffff;
  --ring: rgba(138, 95, 0, 0.30);
  --err-text: #a3231b;
  --err-bg: #fdecea;
  --shadow: 0 1px 2px rgba(16, 18, 27, 0.06), 0 12px 32px -12px rgba(16, 18, 27, 0.18);
}}
@media (prefers-color-scheme: dark) {{
  :root {{
    --bg: #141414;
    --card: #1f1f1f;
    --text: #ededed;
    --text-2: #a3a3a3;
    --line: #3a3a3a;
    --well: #191919;
    --accent: #e5b845;
    --accent-hover: #f2c63a;
    --accent-text: #1c1a17;
    --ring: rgba(229, 184, 69, 0.40);
    --err-text: #ff9b95;
    --err-bg: #2b1a19;
    --shadow: 0 1px 2px rgba(0, 0, 0, 0.5), 0 18px 40px -20px rgba(0, 0, 0, 0.8);
  }}
}}
@media (prefers-contrast: more) {{
  :root {{ --line: #767680; --text-2: #3d3d45; }}
  @media (prefers-color-scheme: dark) {{
    :root {{ --line: #8a8a8a; --text-2: #d0d0d0; }}
  }}
}}
* {{ box-sizing: border-box; }}
/* 卡片带 30px 内边距：不开 border-box 的话 100% 宽会把右边界顶出视口（手机窄屏必现） */
*, *::before, *::after {{ box-sizing: border-box; }}
html, body {{ height: 100%; }}
body {{
  margin: 0;
  display: grid;
  place-items: center;
  padding: 24px;
  background: var(--bg);
  color: var(--text);
  font: 15px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC",
    "Segoe UI", "Microsoft YaHei", Roboto, "Helvetica Neue", Arial, sans-serif;
  -webkit-font-smoothing: antialiased;
}}
/* 背景只放两团很淡的品牌色光，纯渐变实现；不要模糊、半透明的"玻璃"层 */
body::before {{
  content: "";
  position: fixed;
  inset: 0;
  pointer-events: none;
  background:
    radial-gradient(620px 420px at 16% 10%, rgba(242, 198, 58, 0.16), transparent 70%),
    radial-gradient(560px 400px at 86% 90%, rgba(217, 154, 43, 0.14), transparent 72%);
}}
@media (prefers-color-scheme: dark) {{
  body::before {{
    background:
      radial-gradient(620px 420px at 16% 10%, rgba(242, 198, 58, 0.26), transparent 70%),
      radial-gradient(560px 400px at 86% 90%, rgba(217, 154, 43, 0.18), transparent 72%);
  }}
}}
@media (prefers-contrast: more) {{
  body::before {{ background: none; }}
}}
.card {{
  position: relative;
  overflow: hidden;
  width: min(404px, 100%);
  max-width: 100%;
  padding: 32px 30px 26px;
  border-radius: 18px;
  background: var(--card);
  border: 1px solid var(--line);
  box-shadow: var(--shadow);
}}
/* 卡片顶部一条品牌色细线，替代装饰性插图 */
.card::before {{
  content: "";
  position: absolute;
  inset: 0 0 auto;
  height: 3px;
  background: linear-gradient(90deg, #d99a2b, #f2c63a, #fbe89f);
}}
.brand {{ display: flex; align-items: center; gap: 10px; margin-bottom: 22px; }}
.brand img {{ display: block; border-radius: 11px; box-shadow: 0 4px 12px -4px rgba(196, 140, 40, 0.45); }}
.brand-name {{ font-size: 15px; font-weight: 600; letter-spacing: 0.2px; }}
h1 {{ margin: 0 0 7px; font-size: 22px; line-height: 1.3; font-weight: 700; letter-spacing: -0.2px; }}
.sub {{ margin: 0 0 22px; font-size: 13.5px; line-height: 1.65; color: var(--text-2); }}
form {{ display: flex; flex-direction: column; gap: 9px; }}
label {{ font-size: 12.5px; font-weight: 600; color: var(--text-2); }}
input[type="password"] {{
  width: 100%;
  height: 46px;
  padding: 0 14px;
  border-radius: 12px;
  border: 1px solid var(--line);
  background: var(--well);
  color: var(--text);
  font: inherit;
  font-size: 15px;
  letter-spacing: 0.04em;
  outline: none;
  transition: border-color 0.15s ease, box-shadow 0.15s ease;
}}
input[type="password"]::-ms-reveal {{ display: none; }}
input[type="password"]:focus-visible {{
  border-color: var(--accent);
  box-shadow: 0 0 0 3px var(--ring);
}}
button {{
  height: 46px;
  margin-top: 6px;
  border: 0;
  border-radius: 12px;
  background: var(--accent);
  color: var(--accent-text);
  font: inherit;
  font-size: 15px;
  font-weight: 600;
  cursor: pointer;
  transition: background-color 0.15s ease;
}}
button:hover {{ background: var(--accent-hover); }}
button:focus-visible {{ outline: 2px solid var(--text); outline-offset: 2px; }}
.err {{
  display: flex;
  gap: 8px;
  align-items: flex-start;
  margin: 14px 0 0;
  padding: 10px 12px;
  border-radius: 10px;
  background: var(--err-bg);
  color: var(--err-text);
  font-size: 12.5px;
  line-height: 1.5;
}}
.err span[aria-hidden] {{
  flex: none;
  width: 16px;
  height: 16px;
  margin-top: 1px;
  border-radius: 50%;
  background: currentColor;
  color: var(--err-bg);
  font-size: 11px;
  font-weight: 700;
  line-height: 16px;
  text-align: center;
}}
.foot {{ margin: 16px 0 0; font-size: 11.5px; line-height: 1.6; color: var(--text-2); }}
/* 手机窄屏：24px 外白留着太白，收到 16px 让卡片两侧有呼吸；内边距同步收窄 */
@media (max-width: 420px) {{
  body {{ padding: 16px; }}
  .card {{ padding: 26px 20px 22px; }}
}}
@media (prefers-reduced-motion: reduce) {{
  * {{ transition: none !important; }}
}}
</style>
</head>
<body>
<main class="card">
  <div class="brand">{LOGO}<span class="brand-name">Qhand</span></div>
  <h1>{title}</h1>
  <p class="sub">{sub}</p>
  <form method="post" action="/login">
    <input type="hidden" name="next" value="{next}">
    <label for="password">{label}</label>
    <input id="password" name="password" type="password" autocomplete="current-password"
      placeholder="{placeholder}" required autofocus>
    <button type="submit">{button}</button>
  </form>
  {err}
  <p class="foot">{footnote}</p>
</main>
</body>
</html>
"#,
        next = escape_html(next),
    )
}
