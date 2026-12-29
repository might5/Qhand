//! 本机装了什么应用（见 `qhand_proto::session` 的"App 资源库"）：给控制端一份清单，让它点一下就打开。
//!
//! 只扫本机上人人可见的那几处（见 [`DIRS`]），`/Applications` 里套子目录的也算（`Utilities`、
//! 厂商自己的文件夹）。名字用 `.app` 的名字：`Info.plist` 里的 `CFBundleName` 常常是缩写（`"Chrome"`），
//! 文件名反倒更认得出来。认应用的键优先取 `CFBundleIdentifier`，取不到就用路径。
//!
//! 启动交给 LaunchServices（`open`）：已经在跑的应用会切到前台，不会起第二份。这台机器不是 macOS 时
//! 清单是空的（Windows、Linux 还没做）。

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
pub fn list() -> Vec<AppEntry> {
    let mut dirs: Vec<std::path::PathBuf> = DIRS.iter().map(std::path::PathBuf::from).collect();
    if let Some(home) = dirs::home_dir() {
        dirs.push(home.join(HOME_DIR));
    }
    let mut found = Vec::new();
    for dir in dirs {
        scan(&dir, DEPTH, &mut found);
    }
    found.sort_by(|a: &AppEntry, b: &AppEntry| {
        a.name.to_lowercase().cmp(&b.name.to_lowercase())
    });
    found.dedup_by(|a, b| a.id == b.id);
    found.truncate(MAX);
    found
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

    /// 空 id 不开（`open -b ""` 会打开默认的什么东西）
    #[test]
    fn does_not_open_an_empty_id() {
        assert!(!launch(""));
    }
}