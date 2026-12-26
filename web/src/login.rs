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
/// 所以这里把 96×96 的 PNG 内联成 data URI，不引用外部文件；
/// 图内容 = `client/public/logo.png` 缩到 96×96（透明底金色圆环，深浅两套登录页都可见）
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
