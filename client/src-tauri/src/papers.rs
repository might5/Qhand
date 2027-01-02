//! 首页设备卡的真壁纸：被控端每次连上都发一张缩略图（`SessionEvent` 的 wallpaper，base64 的 JPEG，
//! 最长边 1280），首页的设备卡拿它当封面（前端见 `lib/wallpaper.ts`、`components/Cover.tsx`）。
//!
//! 只放内存里的话，控制台窗口一关就没了：设备列表还在（`config.toml` 里的 `[[devices]]`），
//! 卡片却退回系统底图，看起来就是「壁纸没存住」。所以收下来的图写一份到本用户目录下的
//! `papers/`（和 `prefs.json` 同一个目录，见 [`crate::prefs`]）：一台一张 JPEG，
//! 文件名的键就是前端 `paperKey()` 算出来的那个（对方公钥前 16 位 / 控制码）。
//!
//! # 为什么不塞进 `prefs.json`
//!
//! 一张几十 KB、最多 16 张，塞进去会让那份文件胖到几百 KB，而它每改一个开关都要整份重写。
//! 单独的目录更好清理：删掉整个 `papers/` 也不影响别的，下次连上又有了。
//!
//! 写盘在 `spawn_blocking` 里做：收壁纸的地方在会话的异步任务上，不能让磁盘 IO 卡住它。

use std::path::{Path, PathBuf};
use std::time::SystemTime;

use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use base64::Engine;
use serde::Serialize;
use tracing::warn;

const DIR: &str = "papers";

/// 最多留几台：和前端 `wallpaper.ts` 的 `MAX` 一致（连着连很多台时别一直往上涨）
const MAX: usize = 16;

/// 一张壁纸：前端拿到之后自己拼成 `base64,...`
#[derive(Serialize)]
pub struct Paper {
    /// 前端 `paperKey()` 算出来的键
    key: String,
    /// base64 的 JPEG（就是被控端发来那份，没重压；前端 `SavedPaper.image`）
    image: String,
}

/// 壁纸目录：和 `prefs.json` 同一个父目录（见 [`crate::prefs`] 的 `path`），
/// 不跟 `config.toml` 走——为所有用户安装时安装目录在 Program Files 下，普通用户写不进去
fn dir() -> Option<PathBuf> {
    #[cfg(windows)]
    let base = std::env::var_os("APPDATA").map(PathBuf::from)?;
    #[cfg(not(windows))]
    let base = dirs::config_dir()?;
    Some(base.join(crate::config::BUNDLE_ID).join(DIR))
}

/// 键是控制码 / 公钥前缀，可能带空格、盘符，直接当文件名不保险：
/// base64url 只留 `A-Z a-z 0-9 - _`，还能原样还原回键（启动时靠它认回每张图是哪台设备）
fn file(key: &str) -> Option<PathBuf> {
    if key.is_empty() {
        return None;
    }
    let name = URL_SAFE_NO_PAD.encode(key.as_bytes());
    Some(dir()?.join(format!("{name}.jpg")))
}

fn key_of(path: &Path) -> Option<String> {
    let stem = path.file_stem()?.to_str()?;
    let bytes = URL_SAFE_NO_PAD.decode(stem).ok()?;
    let key = String::from_utf8(bytes).ok()?;
    if key.is_empty() {
        None
    } else {
        Some(key)
    }
}

fn mtime(path: &Path) -> SystemTime {
    std::fs::metadata(path)
        .and_then(|m| m.modified())
        .unwrap_or(SystemTime::UNIX_EPOCH)
}

/// 盘上现有的壁纸，按修改时间从旧到新：「最久没连 → 刚连过」的顺序
fn entries() -> Vec<(PathBuf, String)> {
    let Some(d) = dir() else { return Vec::new() };
    let Ok(rd) = std::fs::read_dir(&d) else {
        return Vec::new();
    };
    let mut list: Vec<(PathBuf, String)> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("jpg"))
        })
        .filter_map(|p| key_of(&p).map(|k| (p.clone(), k)))
        .collect();
    list.sort_by_key(|(p, _)| mtime(p));
    list
}

/// 盘上比上限多出来的那几张（上限调小过、或者留着旧版本的文件）：最旧的先删
fn trim(list: &[(PathBuf, String)]) {
    for (old, _) in list.iter().take(list.len().saturating_sub(MAX)) {
        let _ = std::fs::remove_file(old);
    }
}

/// 上次存的壁纸：前端开工时先读一遍，设备卡不用重新连一次也有封面
#[tauri::command]
pub async fn papers_load() -> Vec<Paper> {
    tauri::async_runtime::spawn_blocking(|| {
        let list = entries();
        trim(&list);
        let first = list.len().saturating_sub(MAX);
        list.into_iter()
            .skip(first)
            .filter_map(|(path, key)| match std::fs::read(&path) {
                Ok(bytes) if !bytes.is_empty() => Some(Paper {
                    key,
                    image: STANDARD.encode(bytes),
                }),
                Ok(_) => None,
                Err(e) => {
                    warn!("can't read {}: {e}", path.display());
                    None
                }
            })
            .collect()
    })
    .await
    .unwrap_or_default()
}

/// 记下一张壁纸（`data` 是 base64 的 JPEG）：同名覆盖，同一台电脑每连一次就换一张新的
#[tauri::command]
pub async fn papers_save(key: String, data: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let bytes = STANDARD
            .decode(data.as_bytes())
            .map_err(|e| format!("bad wallpaper: {e}"))?;
        if bytes.is_empty() {
            return Ok(());
        }
        let path = file(&key).ok_or_else(|| "no user directory".to_string())?;
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("can't create {}: {e}", parent.display()))?;
        }
        std::fs::write(&path, &bytes)
            .map_err(|e| format!("can't write {}: {e}", path.display()))?;
        // 存完顺手把最旧的挤掉：盘上不会比上限多（内存那边由前端自己淘汰，两边键一致）
        trim(&entries());
        Ok(())
    })
    .await
    .map_err(|e| e.to_string())?
}

/// 忘掉一台的壁纸：被挤出上限的那台（前端淘汰时一起叫一声），删了下次也不会误显示旧图
#[tauri::command]
pub async fn papers_forget(key: String) {
    let _ = tauri::async_runtime::spawn_blocking(move || {
        if let Some(path) = file(&key) {
            let _ = std::fs::remove_file(path);
        }
    })
    .await;
}
