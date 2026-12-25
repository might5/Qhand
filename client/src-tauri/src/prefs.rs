//! 控制台自己的本机偏好：「连接默认」里选的帧率 / 画质预设 / 编码格式、界面细节的那几个开关、悬浮球位置……
//!
//! # 为什么不放 localStorage
//!
//! 控制台窗口是隐私模式建的（见 `lib.rs` 的 `.incognito(true)`）：macOS 的 WKWebView（Windows 的 WebView2）
//! 隐私模式不保存网页数据，localStorage 跟着窗口一起没。用户把「连接默认」的帧率改成 60，关掉控制台再打开又是
//! 120——就是这个文件存在的理由。
//!
//! 所以这些值落在本用户自己的可写目录里的一个小 JSON 文件里（见 [`path`]）：
//!
//! * 读：[`all`] 在建窗时读一遍，随初始化脚本注入 `window.__QHAND_PREFS__`（见 `lib.rs` 的
//!   `.initialization_script`）：前端照旧同步读，首帧之前就有，不用等一次异步 invoke；
//! * 写：前端改一项就调 [`prefs_set`]（见 `client/src/lib/prefs.ts`），整份文件重写一遍（文件很小）。
//!
//! 键就是前端原来用的那个 localStorage 键（`qhand.conn`、`qhand.chrome`……），值就是它原来存的字符串：
//! 前端那几处不用改格式，只是换了个存的地方（网页版没这条通道，还是 localStorage，见 `lib/prefs.ts`）。

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Mutex;

use tracing::warn;

const FILE_NAME: &str = "prefs.json";

/// 后端只有这一个进程在写它（前端串行调 [`prefs_set`]，但两次 invoke 也可能挨在一起）：整份读改写要串起来
static WRITE: Mutex<()> = Mutex::new(());

/// 文件放在本用户的可写目录里：macOS 是 `~/Library/Application Support/app.qhand.client/prefs.json`
/// （和 `config.toml` 同一个目录，见 [`crate::config::path`]），Windows 是 `%APPDATA%\app.qhand.client\prefs.json`。
///
/// # 为什么不和 Windows 上的 `config.toml` 一样放在安装目录
///
/// `config.toml` 放那儿是因为系统服务（SYSTEM）和托盘进程都要读它、服务还要写它；这份偏好只有控制台窗口
/// （登录用户）读写。为所有用户安装时安装目录在 Program Files 下，普通用户没有写权限：`prefs_set` 会静默失败，
/// 「连接默认」改完下次开控制台又回默认值（升级一次也一样），就是从这里开始的。
fn path() -> Option<PathBuf> {
    // Windows 上没有 `dirs`（见 Cargo.toml 的 target-specific 依赖）：`%APPDATA%` 就是它，和 Tauri 的
    // app_config_dir（卸载时勾了"删除应用程序数据"会被清掉）是同一个目录
    #[cfg(windows)]
    let base = std::env::var_os("APPDATA").map(PathBuf::from)?;
    #[cfg(not(windows))]
    let base = dirs::config_dir()?;
    Some(base.join(crate::config::BUNDLE_ID).join(FILE_NAME))
}

/// 老版本把它写在安装目录（Windows 上的 `config.toml` 旁边）：新位置还没有文件时读一次旧的，
/// 升级过来不至于白丢一次偏好。写只写新位置（旧位置普通用户本来也写不进去）
fn legacy_path() -> Option<PathBuf> {
    #[cfg(windows)]
    {
        let exe = std::env::current_exe().ok()?;
        Some(exe.parent()?.join(FILE_NAME))
    }
    #[cfg(not(windows))]
    {
        None
    }
}

/// 读出存着的文本：新位置没有（老版本刚升级上来）就看一眼老位置
fn read_stored() -> Option<String> {
    let mut missing_primary = false;
    if let Some(p) = path() {
        match std::fs::read_to_string(&p) {
            Ok(text) => return Some(text),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => missing_primary = true,
            Err(e) => {
                warn!("can't read {}: {e}", p.display());
                // 读不出来的新位置不用再看老位置：老位置里的只可能更旧
                return None;
            }
        }
    }
    if !missing_primary {
        return None;
    }
    let p = legacy_path()?;
    match std::fs::read_to_string(&p) {
        Ok(text) => {
            warn!("using the preferences at {} (from an older version)", p.display());
            Some(text)
        }
        Err(_) => None,
    }
}

/// 存着的全部偏好（键 → 前端存的那个字符串）。文件不在、读不出来、内容坏了都是空表：偏好丢了就是回到默认值，
/// 不该连带控制台建不出来
pub fn all() -> BTreeMap<String, String> {
    let Some(text) = read_stored() else {
        return BTreeMap::new();
    };
    match serde_json::from_str(&text) {
        Ok(map) => map,
        Err(e) => {
            warn!(
                "{}: {e}; ignoring the stored preferences",
                path().map_or_else(|| FILE_NAME.into(), |p| p.display().to_string())
            );
            BTreeMap::new()
        }
    }
}

/// 建窗时要注入的那一句（`lib.rs` 的控制台窗口、`popout.rs` 的弹出窗口都带上它）：
/// 前端 `lib/prefs.ts` 在首帧之前同步读 `window.__QHAND_PREFS__`
pub fn boot_script() -> String {
    format!(
        "window.__QHAND_PREFS__ = {};",
        serde_json::to_string(&all()).unwrap_or_else(|_| "{}".to_string())
    )
}

fn write(map: &BTreeMap<String, String>) -> std::io::Result<()> {
    let Some(p) = path() else {
        return Ok(());
    };
    if let Some(dir) = p.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let text = serde_json::to_string_pretty(map).unwrap_or_else(|_| "{}".to_string());
    // 直接覆盖写：文件只有几 KB，写到一半断电最多是这份偏好坏了（[`all`] 认出坏内容就回默认值），
    // 换名字再 rename 那一套在 Windows 上还得先删目标文件，不划算
    std::fs::write(&p, text)
}

/// 前端改了一项（`value` 为 `null`：删掉这一项，回到默认值）：
/// 写进文件，下次建窗注入的就是它（见 `client/src/lib/prefs.ts` 的 `write`)
#[tauri::command]
pub fn prefs_set(key: String, value: Option<String>) -> Result<(), String> {
    let _guard = WRITE.lock().unwrap();
    let mut map = all();
    match value {
        Some(value) => {
            map.insert(key, value);
        }
        None => {
            map.remove(&key);
        }
    }
    write(&map).map_err(|e| {
        warn!(
            "can't write {}: {e}",
            path().map_or_else(|| FILE_NAME.into(), |p| p.display().to_string())
        );
        e.to_string()
    })
}
