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
