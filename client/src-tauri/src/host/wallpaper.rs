//! 被控端的桌面壁纸缩略图：控制端拿它把「这台电脑」的卡片画成对方真实的桌面，而不是一张通用底图。
//!
//! 会话开始时取一次（见 [`crate::host::session`] 的 `HostMsg::Hello` 之后），取不到就不发，
//! 控制端继续用自带的底图——壁纸只是锦上添花，不能因为它拖慢或者搞坏连接。
//!
//! macOS 的壁纸位置藏得比较深：`~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`
//! 里 `AllSpacesAndDisplays.Desktop.Content.Choices[0].Configuration` 是一段 base64 编码的 plist，
//! 解开才有 `url.relative`（`file:///...`）；系统自带的壁纸指向 `.madesktop` 包，真正的图在它自己的
//! `thumbnailPath`（HEIC）。动态壁纸（天空、水面那类）只有一个 `assetID`，缩略图在
//! `~/Library/Application Support/com.apple.wallpaper/aerials/thumbnails/<assetID>.png`。
//!
//! 这里全程只读用户自己的文件，不往壁纸目录写任何东西；转换缩略图交给系统的 `sips`，
//! 临时文件放缓存目录，用完就删。

/// 缩略图最长边：控制端的首页设备卡是 16:9 大卡（iPhone 上一格约 320×180pt），
/// 3 倍屏要画到 960×540 像素；原来按 46~64pt 的小卡取 640，放到大卡上放大 1.5 倍就发虚
const MAX_EDGE: u32 = 1280;
/// 发出去的 JPEG 上限：1280 长边、质量 82 通常只有两三百 KB，这个上限只是兜底，
/// 别让控制端为了画一张卡片收几 MB
const MAX_BYTES: usize = 1536 * 1024;

/// 当前桌面壁纸的 JPEG 缩略图。取不到（纯色壁纸、认不出的壁纸类型、平台还不支持）时 `None`
pub fn thumbnail() -> Option<Vec<u8>> {
    #[cfg(target_os = "macos")]
    {
        mac::thumbnail()
    }
    #[cfg(windows)]
    {
        win::thumbnail()
    }
    #[cfg(all(not(target_os = "macos"), not(windows)))]
    {
        // Linux：桌面环境各有一套（GNOME / KDE / XFCE 的配置位置都不同），先不发，控制端用自带底图
        None
    }
}

/// 解码任意常见图片 → 缩到 [`MAX_EDGE`] → 编成 JPEG；超过 [`MAX_BYTES`] 就降质量重编。
/// Windows 上没有 `sips`，只能自己在进程里转（macOS 走系统 `sips`，见 [`mac::to_jpeg`]）。
#[cfg(windows)]
fn transcode(src: &std::path::Path) -> Option<Vec<u8>> {
    use tracing::warn;

    // 不能用 `image::open`：它靠路径后缀判格式（`TranscodedWallpaper` 没有后缀，直接被判成
    // "不支持的格式"），必须自己读文件头猜。注册表退回的那张原图也可能是 .bmp
    let reader = match image::ImageReader::open(src).and_then(|r| r.with_guessed_format()) {
        Ok(r) => r,
        Err(e) => {
            warn!(path = %src.display(), error = %e, "cannot open the wallpaper file");
            return None;
        }
    };
    let img = match reader.decode() {
        Ok(img) => img,
        Err(e) => {
            warn!(path = %src.display(), error = %e, "cannot decode the wallpaper image");
            return None;
        }
    };
    encode(img)
}

/// 注册表里的那份转码缓存是字节串（没有文件可读），从内存解
#[cfg(windows)]
fn transcode_bytes(bytes: &[u8]) -> Option<Vec<u8>> {
    use tracing::warn;

    match image::load_from_memory(bytes) {
        Ok(img) => encode(img),
        Err(e) => {
            warn!(bytes = bytes.len(), error = %e, "cannot decode the cached wallpaper image");
            None
        }
    }
}

#[cfg(windows)]
fn encode(img: image::DynamicImage) -> Option<Vec<u8>> {
    use tracing::warn;

    let img = if img.width() > MAX_EDGE || img.height() > MAX_EDGE {
        img.thumbnail(MAX_EDGE, MAX_EDGE)
    } else {
        img
    };
    // Windows 自带的「聚焦」壁纸可能带透明通道，JPEG 不认，先落到 RGB8
    let rgb = img.to_rgb8();
    for quality in [82u8, 70, 58, 45] {
        let mut buf = Vec::new();
        let mut enc = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut buf, quality);
        if enc.encode_image(&rgb).is_err() {
            warn!(quality, "jpeg encode failed for wallpaper");
            return None;
        }
        if buf.len() <= MAX_BYTES {
            return Some(buf);
        }
    }
    warn!(
        bytes = MAX_BYTES,
        "wallpaper thumbnail still too large, skipped"
    );
    None
}

/// `TranscodedImageCache` 里图片从第几个字节开始：前面那段是壁纸路径和其它信息，长度各版本不一样，
/// 所以按图片签名找，不按固定头长硬切。与平台无关，放在顶层好在 macOS 上也能跑测试。
#[cfg(any(windows, test))]
fn image_start(raw: &[u8]) -> Option<usize> {
    // 先认头部信息量够的几种：JPEG / PNG / WebP（RIFF 容器）
    const SIGNATURES: [&[u8]; 3] = [b"\xFF\xD8\xFF", b"\x89PNG\r\n\x1a\n", b"RIFF"];
    let strong = SIGNATURES
        .iter()
        .filter_map(|sig| raw.windows(sig.len()).position(|w| w == *sig))
        .min();
    // BMP 的 "BM" 只有两个字节，前面那段路径文本里也可能凑出来，得再看保留字段是不是 0
    strong.or_else(|| {
        raw.windows(2)
            .position(|w| w == b"BM")
            .filter(|&at| raw.len() >= at + 10 && raw[at + 6..at + 10] == [0, 0, 0, 0])
    })
}

#[cfg(test)]
mod tests {
    use super::image_start;

    /// 头部多长都不影响：只在签名处切开
    #[test]
    fn image_starts_at_the_signature() {
        for head in [24usize, 32, 60] {
            let mut raw = vec![0u8; head];
            let at = raw.len();
            raw.extend_from_slice(b"\xFF\xD8\xFF\xE0the rest of a jpeg");
            assert_eq!(image_start(&raw), Some(at));
        }
    }

    /// 路径文本里凑出 "BM"（例如 "BMPictures"）不能把 BMP 当成起点
    #[test]
    fn a_stray_bm_in_the_path_does_not_win() {
        let mut raw = b"C:\\Users\\me\\BMPictures\\wall.jpg".to_vec();
        let at = raw.len();
        raw.extend_from_slice(b"\x89PNG\r\n\x1a\npng body");
        assert_eq!(image_start(&raw), Some(at));
    }

    /// 真的是 BMP 时也认（有 "BM"、保留字段是 0）
    #[test]
    fn plain_bmp_is_recognised() {
        let mut raw = vec![7u8; 24];
        let at = raw.len();
        raw.extend_from_slice(b"BM");
        raw.extend_from_slice(&[0x36, 0x00, 0x00, 0x00]); // 文件大小
        raw.extend_from_slice(&[0, 0, 0, 0]); // 保留字段
        raw.extend_from_slice(&[0x36, 0x00, 0x00, 0x00]); // 像素数据偏移
        assert_eq!(image_start(&raw), Some(at));
    }

    /// 认不出是图片时返回 None：调用方据此去试下一个来源
    #[test]
    fn nonsense_is_not_an_image() {
        assert_eq!(image_start(&[0u8; 40]), None);
        assert_eq!(image_start(b"BM"), None);
    }
}

#[cfg(windows)]
mod win {
    use std::path::{Path, PathBuf};

    use tracing::{info, warn};

    /// 一个登录用户的壁纸落点：它的配置单元（`HKEY_USERS\<sid>`；`None` = 当前进程自己的 `HKCU`）和 Roaming 目录。
    ///
    /// 为什么按用户找而不是直接用 `%APPDATA%`：Windows 安装版的被控端是系统服务拉起的 `--agent`，
    /// 身份是 **SYSTEM**（见 `crate::winsvc`）。它的 `HKCU` 是 SYSTEM 自己的，`%APPDATA%` 是
    /// `C:\Windows\system32\config\systemprofile\AppData\Roaming`，两处都没有登录用户的壁纸，
    /// 所以「读 TranscodedWallpaper → CachedFiles → 注册表」这条链在服务安装下**整条都是空的**。
    /// 登录用户的设置在它已加载的配置单元里（同一台机器上的 `mic/steam.rs` 也是这么读的）。
    struct Profile {
        sid: Option<String>,
        roaming: PathBuf,
    }

    pub(super) fn thumbnail() -> Option<Vec<u8>> {
        let profiles = profiles();
        if profiles.is_empty() {
            warn!("no user profile to look in: the desktop wallpaper can't be read");
            return None;
        }
        for src in sources(&profiles) {
            match super::transcode(&src) {
                Some(jpeg) => {
                    info!(src = %src.display(), bytes = jpeg.len(), "wallpaper thumbnail ready");
                    return Some(jpeg);
                }
                // 找到了文件但解不了（壁纸是动态壁纸的中间产物、文件正在被改写……）：换下一个源
                None => warn!(src = %src.display(), "not a readable wallpaper, trying next"),
            }
        }
        for profile in &profiles {
            if let Some(bytes) = registry_image_cache(profile.sid.as_deref()) {
                if let Some(jpeg) = super::transcode_bytes(&bytes) {
                    info!(
                        bytes = jpeg.len(),
                        "wallpaper thumbnail ready (from TranscodedImageCache)"
                    );
                    return Some(jpeg);
                }
                warn!("TranscodedImageCache is not a readable image, trying next");
            }
        }
        warn!("no wallpaper found on this desktop: the controller keeps its own cover");
        None
    }

    /// 该看谁家的壁纸。
    ///
    /// 两份都看，只是顺序不同：服务的身份是 SYSTEM 时登录用户（控制台那个优先）排前面，当前身份兜底；
    /// 仅当前用户安装时托盘进程就是用户本人，读自己那份就够（`sid` 为 `None`）。
    /// 不单纯靠 [`crate::winsvc::is_agent`] 分叉：身份判断万一不准（换过安装方式、命令行手工拉起），
    /// 两份都试一遍才有兜底，读的是同一批键，代价可以忽略。
    fn profiles() -> Vec<Profile> {
        let mut user: Vec<Profile> = logged_in_profiles();
        let here = roaming_dir().map(|roaming| Profile { sid: None, roaming });
        // 登录用户 hive 里那份和自己这份指向同一个目录时留一份（托盘进程下就是同一户）。
        // 路径比较按不区分大小写来：Windows 上同一个目录的大小写写法不保证一致
        if let Some(me) = &here {
            let mine = me.roaming.to_string_lossy().to_ascii_lowercase();
            user.retain(|p| p.roaming.to_string_lossy().to_ascii_lowercase() != mine);
        }
        let mut out: Vec<Profile> = Vec::new();
        match (crate::winsvc::is_agent(), here) {
            (true, Some(me)) => {
                out.extend(user);
                out.push(me);
            }
            (true, None) => out.extend(user),
            (false, Some(me)) => {
                out.push(me);
                out.extend(user);
            }
            (false, None) => out.extend(user),
        }
        out
    }

    /// `HKEY_USERS` 里所有交互登录的用户（SYSTEM 的 `S-1-5-18` 与各 hive 的 `_Classes` 附属项跳过），
    /// 坐在控制台那个用户排最前面：多用户同时登录时，被控端采集的是控制台会话的画面
    fn logged_in_profiles() -> Vec<Profile> {
        use winreg::RegKey;
        use winreg::enums::HKEY_USERS;

        const SHELL_FOLDERS: &str =
            r"Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders";

        let users = RegKey::predef(HKEY_USERS);
        let (mut console, mut rest) = (Vec::new(), Vec::new());
        for sid in users.enum_keys().flatten() {
            // 只要真实账户的 hive：S-1-5-21-…（本地账户、域账户）、S-1-12-1-…（加入 Entra ID 的机器）。
            // SYSTEM、服务账户、虚拟账户都不带壁纸
            let real_user = sid.starts_with("S-1-5-21-") || sid.starts_with("S-1-12-1-");
            if !real_user || sid.ends_with("_Classes") {
                continue;
            }
            let Ok(hive) = users.open_subkey(&sid) else {
                continue;
            };
            // 登录用户的 Roaming：userenv 写在 Volatile Environment 里，退回壳文件夹登记的那份
            let volatile = hive.open_subkey("Volatile Environment").ok();
            let roaming = volatile
                .as_ref()
                .and_then(|k| k.get_value::<String, _>("APPDATA").ok())
                .or_else(|| {
                    hive.open_subkey(SHELL_FOLDERS)
                        .and_then(|k| k.get_value::<String, _>("AppData"))
                        .ok()
                });
            let Some(roaming) = roaming.map(PathBuf::from) else {
                continue;
            };
            let at_console = volatile
                .as_ref()
                .and_then(|k| k.get_value::<String, _>("SESSIONNAME").ok())
                .is_some_and(|name| name.eq_ignore_ascii_case("console"));
            let profile = Profile {
                sid: Some(sid),
                roaming,
            };
            if at_console {
                console.push(profile);
            } else {
                rest.push(profile);
            }
        }
        console.extend(rest);
        console
    }

    /// 按优先级列出候选壁纸文件：转码后的当前壁纸 → `CachedFiles` 里最新的一张 → 注册表登记的原图
    fn sources(profiles: &[Profile]) -> Vec<PathBuf> {
        let mut out: Vec<PathBuf> = Vec::new();
        for profile in profiles {
            let themes = profile.roaming.join(r"Microsoft\Windows\Themes");
            // Windows 把当前壁纸解码、缩放后写在这里，没有后缀（按内容猜格式，见 super::transcode）
            add(&mut out, Some(themes.join("TranscodedWallpaper")));
            // 幻灯片、Windows 聚焦：一张张转码出来的副本
            add(&mut out, newest_in(&themes.join("CachedFiles")));
            // 注册表登记的原图：转码文件被清理掉时还能兜住（用户自己设的本地图片）
            add(
                &mut out,
                registry_wallpaper(profile.sid.as_deref()).map(PathBuf::from),
            );
        }
        out
    }

    fn add(out: &mut Vec<PathBuf>, path: Option<PathBuf>) {
        if let Some(path) = path {
            if path.exists() && !out.contains(&path) {
                out.push(path);
            }
        }
    }

    /// 目录里最近写过的那个文件
    fn newest_in(dir: &Path) -> Option<PathBuf> {
        std::fs::read_dir(dir)
            .ok()?
            .flatten()
            .filter(|e| e.file_type().is_ok_and(|t| t.is_file()))
            .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path())))
            .max_by_key(|(time, _)| *time)
            .map(|(_, path)| path)
    }

    /// 当前进程自己的 Roaming 目录（服务安装下是 SYSTEM 的，只作兜底）
    fn roaming_dir() -> Option<PathBuf> {
        match std::env::var_os("APPDATA") {
            Some(dir) if !dir.is_empty() => Some(PathBuf::from(dir)),
            _ => registry_appdata().map(PathBuf::from),
        }
    }

    fn registry_appdata() -> Option<String> {
        use winreg::RegKey;
        use winreg::enums::HKEY_CURRENT_USER;

        let key = RegKey::predef(HKEY_CURRENT_USER)
            .open_subkey(r"Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders")
            .ok()?;
        key.get_value("AppData").ok()
    }

    /// 某一户的「桌面」设置在哪个键里：`sid` 有值时读它已加载的配置单元，没有就是当前用户的 `HKCU`
    fn desktop_key(sid: Option<&str>) -> Option<winreg::RegKey> {
        use winreg::RegKey;
        use winreg::enums::{HKEY_CURRENT_USER, HKEY_USERS};

        let path = r"Control Panel\Desktop";
        match sid {
            Some(sid) => RegKey::predef(HKEY_USERS)
                .open_subkey(format!(r"{sid}\{path}"))
                .ok(),
            None => RegKey::predef(HKEY_CURRENT_USER).open_subkey(path).ok(),
        }
    }

    /// 注册表里那份「当前壁纸」的原始字节：前面 24 个字节是路径等信息，后面才是图片本身
    fn registry_image_cache(sid: Option<&str>) -> Option<Vec<u8>> {
        let key = desktop_key(sid)?;
        let raw = key.get_raw_value("TranscodedImageCache").ok()?.bytes;
        let at = super::image_start(&raw)?;
        (raw.len() > at).then(|| raw[at..].to_vec())
    }

    /// 注册表登记的壁纸原图路径
    fn registry_wallpaper(sid: Option<&str>) -> Option<String> {
        let key = desktop_key(sid)?;
        let path: String = key.get_value("WallPaper").ok()?;
        (!path.trim().is_empty()).then_some(path)
    }
}

#[cfg(target_os = "macos")]
mod mac {
    use std::path::{Path, PathBuf};
    use std::process::Command;

    use base64::Engine;
    use tracing::{info, warn};

    use super::{MAX_BYTES, MAX_EDGE};

    pub(super) fn thumbnail() -> Option<Vec<u8>> {
        let src = source()?;
        let jpeg = to_jpeg(&src)?;
        if jpeg.is_empty() || jpeg.len() > MAX_BYTES {
            warn!(bytes = jpeg.len(), "wallpaper thumbnail too large, skipped");
            return None;
        }
        info!(path = %src.display(), bytes = jpeg.len(), "wallpaper thumbnail ready");
        Some(jpeg)
    }

    /// 当前壁纸的图片文件
    fn source() -> Option<PathBuf> {
        let index = dirs::home_dir()?
            .join("Library/Application Support/com.apple.wallpaper/Store/Index.plist");
        if !index.exists() {
            warn!("no wallpaper index, skipped");
            return None;
        }
        // 用户自己设过的（AllSpacesAndDisplays）优先，没有就用系统默认的
        for scope in ["AllSpacesAndDisplays", "SystemDefault"] {
            let key = format!("{scope}.Desktop.Content.Choices.0.Configuration");
            let Some(b64) = extract(&index, &key) else {
                continue;
            };
            if let Some(p) = from_configuration(&b64) {
                return Some(p);
            }
        }
        warn!("wallpaper index understood nothing, skipped");
        None
    }

    /// `Configuration` 是一段 base64 编码的 plist：里面有 `url.relative`（图片壁纸）或 `assetID`（动态壁纸）
    fn from_configuration(b64: &str) -> Option<PathBuf> {
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(b64.trim())
            .ok()?;
        let dir = dirs::cache_dir()?.join("qhand");
        std::fs::create_dir_all(&dir).ok()?;
        let tmp = dir.join("wallpaper-inner.plist");
        std::fs::write(&tmp, &bytes).ok()?;
        let rel = extract(&tmp, "url.relative");
        let id = extract(&tmp, "assetID");
        let _ = std::fs::remove_file(&tmp);
        if let Some(rel) = rel {
            if let Some(p) = from_url(&rel) {
                return Some(p);
            }
        }
        id.as_deref().and_then(aerial)
    }

    /// `file:///System/Library/Desktop%20Pictures/Catalina%20Sunset.madesktop` → 真正的图片
    fn from_url(url: &str) -> Option<PathBuf> {
        let path = percent_decode(url.trim_start_matches("file://"));
        let path = Path::new(decode(&path));
        if !path.exists() {
            return None;
        }
        // 系统自带的壁纸是 `.madesktop` 包：图在它自己的 thumbnailPath 里
        if path.extension().and_then(|e| e.to_str()) == Some("madesktop") {
            let thumb = PathBuf::from(extract(path, "thumbnailPath")?);
            return thumb.exists().then_some(thumb);
        }
        Some(path.to_path_buf())
    }

    /// 动态壁纸：缩略图按 assetID 存在 aerials/thumbnails 下
    fn aerial(id: &str) -> Option<PathBuf> {
        let p = dirs::home_dir()?
            .join("Library/Application Support/com.apple.wallpaper/aerials/thumbnails")
            .join(format!("{id}.png"));
        p.exists().then_some(p)
    }

    /// `plutil -extract <key> raw`：单个键取出来是纯值，取不到返回 None
    fn extract(plist: &Path, key: &str) -> Option<String> {
        let out = Command::new("/usr/bin/plutil")
            .arg("-extract")
            .arg(key)
            .arg("raw")
            .arg("-o")
            .arg("-")
            .arg(plist)
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let v = String::from_utf8_lossy(&out.stdout).trim().to_string();
        (!v.is_empty()).then_some(v)
    }

    /// 交给系统的 sips 转成 JPEG（HEIC / PNG / JPEG 都认），临时文件用完就删
    fn to_jpeg(src: &Path) -> Option<Vec<u8>> {
        let dir = dirs::cache_dir()?.join("qhand");
        std::fs::create_dir_all(&dir).ok()?;
        let out = dir.join("wallpaper-thumb.jpg");
        let status = Command::new("/usr/bin/sips")
            .args(["-s", "format", "jpeg", "-Z"])
            .arg(MAX_EDGE.to_string())
            .arg(src)
            .arg("--out")
            .arg(&out)
            .output()
            .ok()?;
        if !status.status.success() {
            warn!(
                stderr = %String::from_utf8_lossy(&status.stderr).trim(),
                "sips failed to make a wallpaper thumbnail"
            );
            return None;
        }
        let bytes = std::fs::read(&out).ok();
        let _ = std::fs::remove_file(&out);
        bytes
    }

    fn percent_decode(s: &str) -> String {
        let b = s.as_bytes();
        let mut out = Vec::with_capacity(b.len());
        let mut i = 0;
        while i < b.len() {
            if b[i] == b'%' && i + 2 < b.len() {
                if let (Some(h), Some(l)) = (hex(b[i + 1]), hex(b[i + 2])) {
                    out.push(h * 16 + l);
                    i += 3;
                    continue;
                }
            }
            out.push(b[i]);
            i += 1;
        }
        String::from_utf8_lossy(&out).into_owned()
    }

    fn hex(c: u8) -> Option<u8> {
        match c {
            b'0'..=b'9' => Some(c - b'0'),
            b'a'..=b'f' => Some(c - b'a' + 10),
            b'A'..=b'F' => Some(c - b'A' + 10),
            _ => None,
        }
    }

    /// `file:///Users/...` 前面那个 `//` 去掉之后就是路径（macOS 上路径一定以 `/` 开头）
    fn decode(path: &str) -> &str {
        path.strip_prefix("//").unwrap_or(path)
    }

    #[cfg(test)]
    mod tests {
        use super::{decode, percent_decode};

        #[test]
        fn file_urls_become_paths() {
            assert_eq!(
                decode(&percent_decode(
                    "///System/Library/Desktop%20Pictures/Catalina%20Sunset.madesktop"
                )),
                "/System/Library/Desktop Pictures/Catalina Sunset.madesktop"
            );
            assert_eq!(percent_decode("%E4%B8%AD%E6%96%87"), "中文");
            assert_eq!(percent_decode("100%"), "100%");
        }

        /// 真机上的整条链路（Index.plist → 壁纸文件 → sips → JPEG）
        /// 打包机上没有用户的壁纸，所以默认不跑：`cargo test --lib wallpaper -- --ignored`
        #[test]
        #[ignore]
        fn real_wallpaper_becomes_a_jpeg() {
            let jpeg = super::super::thumbnail().expect("这台机器应该能取到壁纸");
            assert_eq!(&jpeg[..2], &[0xff, 0xd8], "应该是一张 JPEG");
            println!("壁纸缩略图 {} 字节", jpeg.len());
        }
    }
}
