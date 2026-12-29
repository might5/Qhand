//! 本机装了什么应用（见 `qhand_proto::session` 的"App 资源库"）：给控制端一份清单，让它点一下就打开。
//!
//! 只扫本机上人人可见的那几处（见 [`DIRS`]），`/Applications` 里套子目录的也算（`Utilities`、
//! 厂商自己的文件夹）。名字用 `.app` 的名字：`Info.plist` 里的 `CFBundleName` 常常是缩写（`"Chrome"`），
//! 文件名反倒更认得出来。认应用的键优先取 `CFBundleIdentifier`，取不到就用路径。
//!
//! 启动交给 LaunchServices（`open`）：已经在跑的应用会切到前台，不会起第二份。这台机器不是 macOS 时
//! 清单是空的（Windows、Linux 还没做）。
//!
//! 图标也问 LaunchServices 要（[`icon`]）：控制端看到哪几个才要哪几个，一张 128×128 的 PNG。
//! 原图常见 512 / 1024 的 PNG，一张几百 KB，传过去也没人看得见那点细节，所以先按 128 重画一遍。

use qhand_proto::session::AppEntry;

/// 扫这几处（子目录里也找，最深入 [`DEPTH`] 层）
const DIRS: [&str; 2] = ["/Applications", "/System/Applications"];
/// 用户自己的（`~/Applications`）
const HOME_DIR: &str = "Applications";
/// 往下找几层：`/Applications/Utilities/`、`/Applications/Adobe Photoshop 2024/` 都够
const DEPTH: usize = 3;
/// 一次最多列这么多：控制端只画得过来几百个，再多也没人翻
const MAX: usize = 600;

/// 本机装了哪些应用（问了才扫，不缓存：刚装上的下一次就能看到）。按名字排好
///
/// 清单优先取**钉在 Dock 上**的那批（[`dock_apps`]）：控制端资源库就那么大，把整台机器上几百个
/// 应用都倒过去，翻起来比在手机上还费劲 —— 用户自己摆进 Dock 的才是天天要点的那几个。
/// Dock 读不到（非 macOS、plist 没权限、Dock 是空的）才退回扫盘，不至于一个都不给。
pub fn list() -> Vec<AppEntry> {
    let mut found = dock_apps();
    if found.is_empty() {
        let mut dirs: Vec<std::path::PathBuf> = DIRS.iter().map(std::path::PathBuf::from).collect();
        if let Some(home) = home() {
            dirs.push(home.join(HOME_DIR));
        }
        for dir in dirs {
            scan(&dir, DEPTH, &mut found);
        }
    }
    found.sort_by(|a: &AppEntry, b: &AppEntry| {
        a.name.to_lowercase().cmp(&b.name.to_lowercase())
    });
    found.dedup_by(|a, b| a.id == b.id);
    found.truncate(MAX);
    found
}

/// 钉在 Dock 上的应用：`com.apple.dock` 里 `persistent-apps` 那张表，每一项的 `_CFURLString`
/// 就是 `.app` 的位置。
///
/// 用 `/usr/bin/defaults` 读而不是解 plist：读的是**当前登录用户**的 Dock（`defaults` 自己处理
/// 域、缓存和二进制格式），不用为了一个清单在 macOS 上多搭一套 plist 解析。只认 `file-tile`
/// 那类（文件夹、分隔符这些 `persistent-others` 本来就不在这里），已经不存在的残留项跳过。
fn dock_apps() -> Vec<AppEntry> {
    let Ok(out) = std::process::Command::new("/usr/bin/defaults")
        .args(["read", "com.apple.dock", "persistent-apps"])
        .output()
    else {
        return Vec::new();
    };
    if !out.status.success() {
        return Vec::new();
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let mut found = Vec::new();
    for line in text.lines() {
        // 只认这一行：`"_CFURLString" = "file:///Applications/xxx.app/";`
        let Some(rest) = line.trim().strip_prefix("\"_CFURLString\" = \"") else {
            continue;
        };
        let Some(url) = rest.split('"').next() else {
            continue;
        };
        let Some(path) = file_url_to_path(url) else {
            continue;
        };
        let p = std::path::Path::new(&path);
        let Some(file) = p.file_name().map(|n| n.to_string_lossy().to_string()) else {
            continue;
        };
        if !file.ends_with(".app") || !p.exists() {
            continue;
        }
        if let Some(app) = describe(p, &file) {
            found.push(app);
        }
    }
    found
}

/// `file:///Applications/Foo%20Bar.app/` → `/Applications/Foo Bar.app`
fn file_url_to_path(url: &str) -> Option<String> {
    let raw = url.strip_prefix("file://")?;
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(v) = u8::from_str_radix(hex, 16) {
                    out.push(v);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    let s = String::from_utf8(out).ok()?;
    let s = s.trim_end_matches('/').to_string();
    (!s.is_empty()).then_some(s)
}

/// 用户主目录（拼 `~/Applications` 用）。不走 `dirs`：那个 crate 只在非 Windows 下声明，而这段
/// 代码各平台都要编得过（Windows 上清单本来就是空的，只是不能因此编不过），取环境变量就够了：
/// macOS / Linux 是 `HOME`，Windows 是 `USERPROFILE`
fn home() -> Option<std::path::PathBuf> {
    #[cfg(windows)]
    const KEY: &str = "USERPROFILE";
    #[cfg(not(windows))]
    const KEY: &str = "HOME";
    std::env::var_os(KEY)
        .map(std::path::PathBuf::from)
        .filter(|p| !p.as_os_str().is_empty())
}

/// 打开 `id` 这个应用（`AppEntry::id` 原样回传的）。打不开返回 `false`（调用方什么也不用说）
pub fn launch(id: &str) -> bool {
    if id.is_empty() {
        return false;
    }
    #[cfg(target_os = "macos")]
    {
        // 路径形式（没有 Bundle Identifier 的应用）直接开路径，其余按 Bundle Identifier 开
        let mut cmd = std::process::Command::new("/usr/bin/open");
        if id.starts_with('/') {
            cmd.arg(id);
        } else {
            cmd.arg("-b").arg(id);
        }
        // 别等它、别把它的输出接到我们这边：开起来就走
        match cmd
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn()
        {
            Ok(_) => true,
            Err(e) => {
                tracing::warn!(id, "could not open the app: {e}");
                false
            }
        }
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = id;
        false
    }
}

/// 图标画多大（边长的像素）。控制端按 64pt 显示，Retina 上要 128 才不糊
#[cfg(target_os = "macos")]
const ICON_SIDE: usize = 128;

/// 取一个应用的图标：128×128 的 PNG。`id` 同 [`AppEntry::id`]（Bundle Identifier，或 `.app` 的路径）。
///
/// 取不到（不是 macOS、路径没了、图标不是图）：`None`——控制端用名字的首字母顶着，不会再问第二遍。
/// 取过的留在 [`ICONS`] 里：同一批应用反复看（翻回来、重连）不重复问 LaunchServices。
pub fn icon(id: &str) -> Option<Vec<u8>> {
    if id.is_empty() {
        return None;
    }
    #[cfg(target_os = "macos")]
    {
        let cache = ICONS.get_or_init(|| std::sync::Mutex::new(Cache::default()));
        if let Some(hit) = cache.lock().unwrap().get(id) {
            return hit;
        }
        let png = render_icon(id);
        cache.lock().unwrap().put(id, png.clone());
        png
    }
    #[cfg(not(target_os = "macos"))]
    {
        None
    }
}

/// 画过的图标（见 [`icon`]）：最多留 [`ICON_CACHE`] 张，超了丢最早的那张
#[cfg(target_os = "macos")]
static ICONS: std::sync::OnceLock<std::sync::Mutex<Cache>> = std::sync::OnceLock::new();

/// 留多少张：一屏加上翻几页的，十几 KB 一张，合几 MB
#[cfg(target_os = "macos")]
const ICON_CACHE: usize = 128;

#[cfg(target_os = "macos")]
#[derive(Default)]
struct Cache {
    /// 取过的图标（`None` 是"问过了，没有"：也缓存，免得反复问）
    map: std::collections::HashMap<String, Option<Vec<u8>>>,
    /// 进来的顺序：超了从最早的开始丢
    order: std::collections::VecDeque<String>,
}

#[cfg(target_os = "macos")]
impl Cache {
    fn get(&self, id: &str) -> Option<Option<Vec<u8>>> {
        self.map.get(id).cloned()
    }

    fn put(&mut self, id: &str, png: Option<Vec<u8>>) {
        if self.map.insert(id.to_string(), png).is_none() {
            self.order.push_back(id.to_string());
        }
        while self.order.len() > ICON_CACHE {
            if let Some(old) = self.order.pop_front() {
                self.map.remove(&old);
            }
        }
    }
}

/// 让 LaunchServices 找图标，按 [`ICON_SIDE`] 重画一遍再压成 PNG
#[cfg(target_os = "macos")]
fn render_icon(id: &str) -> Option<Vec<u8>> {
    use objc2::AnyThread;
    use objc2_app_kit::{
        NSBitmapImageFileType, NSBitmapImageRep, NSGraphicsContext, NSImage, NSWorkspace,
    };
    use objc2_core_graphics::{
        CGBitmapContextCreate, CGBitmapContextCreateImage, CGColorSpace, CGImageAlphaInfo,
    };
    use objc2_foundation::{NSDictionary, NSPoint, NSRect, NSSize, NSString};

    // `id` 是路径（没有 Bundle Identifier 的应用）就直接问这个路径，否则按 Bundle Identifier 找它的位置
    let workspace = NSWorkspace::sharedWorkspace();
    let path = if id.starts_with('/') {
        NSString::from_str(id)
    } else {
        let bundle = NSString::from_str(id);
        let url = workspace.URLForApplicationWithBundleIdentifier(&bundle)?;
        url.path()?
    };
    let image: objc2::rc::Retained<NSImage> = workspace.iconForFile(&path);

    // 画到一张 128×128 的位图上（原图的细节丢掉：传过去也看不见）
    let side = ICON_SIDE;
    let space = CGColorSpace::new_device_rgb()?;
    // RGBA、每个分量 8 位、不要行间填充（bytes_per_row 给 0 由系统定）：一张 128×128 的位图
    let ctx = unsafe {
        CGBitmapContextCreate(
            std::ptr::null_mut(),
            side,
            side,
            8,
            0,
            Some(&space),
            CGImageAlphaInfo::PremultipliedLast.0,
        )
    }?;
    let graphics = NSGraphicsContext::graphicsContextWithCGContext_flipped(&ctx, false);
    NSGraphicsContext::saveGraphicsState_class();
    NSGraphicsContext::setCurrentContext(Some(&graphics));
    let rect = NSRect::new(
        NSPoint::new(0.0, 0.0),
        NSSize::new(side as f64, side as f64),
    );
    image.drawInRect(rect);
    NSGraphicsContext::restoreGraphicsState_class();

    let cg_image = CGBitmapContextCreateImage(Some(&ctx))?;
    let rep = NSBitmapImageRep::initWithCGImage(NSBitmapImageRep::alloc(), &cg_image);
    let data = unsafe {
        rep.representationUsingType_properties(NSBitmapImageFileType::PNG, &NSDictionary::new())
    }?;
    let png = data.to_vec();
    // 一张 128×128 的 PNG 十几 KB；大得出奇（系统里那种整张照片当图标的）也不要，界面有首字母顶着
    (png.len() <= MAX_ICON_PNG).then_some(png)
}

/// 图标最多这么大（字节）：比这还大的不传，界面用首字母顶着
#[cfg(target_os = "macos")]
const MAX_ICON_PNG: usize = 256 * 1024;

/// 找 `dir` 底下的 `.app`（`depth` 层为止）。找不到、没权限：什么也没有
fn scan(dir: &std::path::Path, depth: usize, out: &mut Vec<AppEntry>) {
    if depth == 0 || out.len() >= MAX {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let Ok(ft) = entry.file_type() else { continue };
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if name.ends_with(".app") {
            if let Some(app) = describe(&path, &name) {
                out.push(app);
            }
            // `.app` 里面不再找
            continue;
        }
        // `file_type` 不跟符号链接：`/Applications` 里很少见，跟了可能绕圈
        if ft.is_dir() {
            scan(&path, depth - 1, out);
        }
        if out.len() >= MAX {
            return;
        }
    }
}

/// 一个 `.app` 在清单里长什么样。名字取文件名（去掉 `.app`）
fn describe(path: &std::path::Path, file: &str) -> Option<AppEntry> {
    let name = file.strip_suffix(".app").unwrap_or(file).to_string();
    if name.is_empty() {
        return None;
    }
    let path_str = path.to_string_lossy().to_string();
    Some(AppEntry {
        id: bundle_id(path).unwrap_or_else(|| path_str.clone()),
        name,
        path: path_str,
    })
}

/// 这个 `.app` 的 Bundle Identifier（`Info.plist` 的 `CFBundleIdentifier`）。读不到时 `None`
#[cfg(target_os = "macos")]
fn bundle_id(path: &std::path::Path) -> Option<String> {
    use objc2_foundation::{NSBundle, NSString};

    let path = NSString::from_str(&path.to_string_lossy());
    let bundle = NSBundle::bundleWithPath(&path)?;
    let id = bundle.bundleIdentifier()?;
    Some(id.to_string())
}

#[cfg(not(target_os = "macos"))]
fn bundle_id(_path: &std::path::Path) -> Option<String> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 名字取文件名，去掉 `.app`
    #[test]
    fn names_an_app_after_its_file() {
        let app = describe(std::path::Path::new("/Applications/Safari.app"), "Safari.app");
        let app = app.expect("应当列出来");
        assert_eq!(app.name, "Safari");
        assert_eq!(app.path, "/Applications/Safari.app");
        // 有 Bundle Identifier 时用它当 id，没有时用路径（两种都原样发回去启动）
        assert!(app.id == "com.apple.Safari" || app.id == "/Applications/Safari.app");
    }

    /// 不是应用、名字空的：不列
    #[test]
    fn skips_what_is_not_an_app() {
        assert!(describe(std::path::Path::new("/Applications/.app"), ".app").is_none());
    }

    /// 图标：系统里的应用能画出一张 PNG（不是空、不是别的格式），不认识的 id 返回空
    /// （控制端拿名字的首字母顶着，见 `AppsPanel`）
    #[cfg(target_os = "macos")]
    #[test]
    fn draws_a_png_for_an_installed_app() {
        let png = icon("com.apple.Safari").expect("系统自带的应用应当有图标");
        assert_eq!(&png[..8], b"\x89PNG\r\n\x1a\n");
        assert!(png.len() <= MAX_ICON_PNG);
        assert!(icon("com.example.this.app.does.not.exist").is_none());
    }

    /// 空 id 不开（`open -b ""` 会打开默认的什么东西）
    #[test]
    fn does_not_open_an_empty_id() {
        assert!(!launch(""));
    }
}