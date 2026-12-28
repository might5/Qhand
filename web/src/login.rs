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
/// 图内容 = `client/public/logo.png` 缩到 96×96（透明底橙黄断裂圆环，深浅两套登录页都可见）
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
