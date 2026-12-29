//! macOS 上的窗口搬运：辅助功能（`AXUIElement`）读写窗口的位置和大小。
//!
//! 这里只做"读写某个窗口的矩形"和"列出有哪些窗口"，要搬哪些、搬到哪里由上层决定（见 [`super`]）。
//!
//! 几个系统行为值得记一笔：
//!
//! * 设位置/大小**都可能被 App 顶回来**（最小尺寸、吸附、正在全屏），所以每次设完都要读一遍，把实际的矩形
//!   返回给上层，判断成没成看返回值，不看返回值就得对着空气汇报"已铺满"；
//! * 全屏的窗口搬不动，也不该搬（系统把它挂在独立的空间上），列窗口时直接跳过；
//! * 有的 App 不响应辅助功能（没有窗口、或者自己实现了自定义窗口），这些 App 的窗口只是在列表里缺席，
//!   不是出错——权限没给的时候 `AXIsProcessTrusted` 会是假，那时所有调用都返回 `None`。
//!
//! 取窗口号用的是 `_AXUIElementGetWindow`：它是私有接口，但系统自带窗口管理的做法都一样，从 macOS 10.10
//! 到现在签名没变过。拿不到时退回"按枚举顺序编号"，同一次会话内仍然稳定，够用来记还原位置。

use std::ffi::c_void;
use std::ptr::NonNull;

use objc2_core_foundation::{CFNumber, CFRetained, CFString, CFType, CGPoint, CGSize};
use tracing::debug;

use super::{Frame, Snapshot, WindowRef};

// `AXUIElementRef` 是不透明句柄，下面一律当裸指针用（读写都只能经系统函数）。

/// `AXValueType`
const VALUE_CGPOINT: u32 = 1;
const VALUE_CGSIZE: u32 = 2;

/// `AXError`
const ERROR_SUCCESS: i32 = 0;

/// `CGWindowListOption`
const LIST_ALL: u32 = 0;

/// 辅助功能调用等太久会把采集线程拖住（App 卡住时尤其明显），每次请求最多等这么久
const MESSAGING_TIMEOUT: f32 = 0.5;

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFRelease(cf: *mut c_void);
    fn CFRetain(cf: *mut c_void) -> *mut c_void;
    fn CFArrayGetCount(array: *const c_void) -> isize;
    fn CFArrayGetValueAtIndex(array: *const c_void, index: isize) -> *const c_void;
    fn CFDictionaryGetValue(dict: *const c_void, key: *const c_void) -> *const c_void;
}

#[link(name = "CoreGraphics", kind = "framework")]
unsafe extern "C" {
    fn CGWindowListCopyWindowInfo(option: u32, relative_to: u32) -> *mut c_void;
}

#[link(name = "ApplicationServices", kind = "framework")]
unsafe extern "C" {
    fn AXUIElementCreateApplication(pid: i32) -> *mut c_void;
    fn AXUIElementCopyAttributeValue(element: *mut c_void, attribute: *const c_void, value: *mut *mut c_void) -> i32;
    fn AXUIElementSetAttributeValue(element: *mut c_void, attribute: *const c_void, value: *const c_void) -> i32;
    fn AXUIElementSetMessagingTimeout(element: *mut c_void, timeout: f32) -> i32;
    fn AXValueCreate(the_type: u32, value: *const c_void) -> *mut c_void;
    fn AXValueGetValue(value: *const c_void, the_type: u32, value: *mut c_void) -> u8;
    /// 私有：窗口元素对应的 `CGWindowID`
    fn _AXUIElementGetWindow(element: *mut c_void, out: *mut u32) -> i32;
}

/// 一个 Core Foundation 对象，离开作用域时释放
struct Object(NonNull<c_void>);

impl Object {
    /// 接管一个 +1 的引用（`Create` / `Copy` 系列函数的返回值）
    unsafe fn own(pointer: *mut c_void) -> Option<Self> {
        NonNull::new(pointer).map(Self)
    }

    fn raw(&self) -> *mut c_void {
        self.0.as_ptr()
    }

    /// 借用成 `CFType` 看（查类型、读数字、读字符串都从这里进去）
    fn as_type(&self) -> Option<&CFType> {
        unsafe { Some(&*(self.0.as_ptr() as *const CFType)) }
    }
}

impl Drop for Object {
    fn drop(&mut self) {
        unsafe { CFRelease(self.0.as_ptr()) };
    }
}

fn attribute(name: &'static str) -> CFRetained<CFString> {
    CFString::from_static_str(name)
}

/// 读某个元素的属性，读不到就是 `None`（属性不支持、窗口刚关、App 不理人）
fn copy(element: &Object, name: &'static str) -> Option<Object> {
    let key = attribute(name);
    let mut value: *mut c_void = std::ptr::null_mut();
    let error = unsafe {
        AXUIElementCopyAttributeValue(element.raw(), key.as_ref() as *const CFString as *const c_void, &mut value)
    };
    if error != ERROR_SUCCESS {
        return None;
    }
    unsafe { Object::own(value) }
}

fn read_string(element: &Object, name: &'static str) -> Option<String> {
    let value = copy(element, name)?;
    let text = value.as_type()?.downcast_ref::<CFString>()?;
    Some(text.to_string())
}

fn read_bool(element: &Object, name: &'static str) -> Option<bool> {
    let value = copy(element, name)?;
    Some(
        value
            .as_type()?
            .downcast_ref::<objc2_core_foundation::CFBoolean>()?
            .as_bool(),
    )
}

/// 读窗口/元素的位置和尺寸（`AXPosition` + `AXSize`，显示器全局坐标）
fn read_frame(element: &Object) -> Option<Frame> {
    let position = copy(element, "AXPosition")?;
    let size = copy(element, "AXSize")?;
    let mut point = CGPoint::new(0.0, 0.0);
    let mut extent = CGSize::new(0.0, 0.0);
    let point_ok = unsafe {
        AXValueGetValue(position.raw(), VALUE_CGPOINT, &mut point as *mut CGPoint as *mut c_void) != 0
    };
    let size_ok =
        unsafe { AXValueGetValue(size.raw(), VALUE_CGSIZE, &mut extent as *mut CGSize as *mut c_void) != 0 };
    if !point_ok || !size_ok {
        return None;
    }
    Some(Frame::new(point.x, point.y, extent.width, extent.height))
}

/// 只读尺寸（窗口的 `AXSize`，不关心它在哪）
fn read_size(element: &Object) -> Option<(f64, f64)> {
    let size = copy(element, "AXSize")?;
    let mut extent = CGSize::new(0.0, 0.0);
    let ok = unsafe { AXValueGetValue(size.raw(), VALUE_CGSIZE, &mut extent as *mut CGSize as *mut c_void) != 0 };
    ok.then_some((extent.width, extent.height))
}

/// 写一个点/尺寸属性
fn write_frame_part(element: &Object, name: &'static str, kind: u32, x: f64, y: f64) -> bool {
    let boxed = unsafe {
        match kind {
            VALUE_CGPOINT => {
                let value = CGPoint::new(x, y);
                AXValueCreate(kind, &value as *const CGPoint as *const c_void)
            }
            _ => {
                let value = CGSize::new(x, y);
                AXValueCreate(kind, &value as *const CGSize as *const c_void)
            }
        }
    };
    let Some(value) = (unsafe { Object::own(boxed) }) else {
        return false;
    };
    let key = attribute(name);
    let error = unsafe {
        AXUIElementSetAttributeValue(element.raw(), key.as_ref() as *const CFString as *const c_void, value.raw())
    };
    error == ERROR_SUCCESS
}

fn set_position(element: &Object, x: f64, y: f64) -> bool {
    write_frame_part(element, "AXPosition", VALUE_CGPOINT, x, y)
}

fn set_size(element: &Object, width: f64, height: f64) -> bool {
    write_frame_part(element, "AXSize", VALUE_CGSIZE, width, height)
}

/// 一个 App 的辅助功能句柄
fn application(pid: i32) -> Option<Object> {
    let element = unsafe { Object::own(AXUIElementCreateApplication(pid)) }?;
    // 超时短一点：App 卡住时宁可这次搬不动，也别把调用线程挂在那儿
    unsafe { AXUIElementSetMessagingTimeout(element.raw(), MESSAGING_TIMEOUT) };
    Some(element)
}

/// 数组的第 `index` 项（借用，不 +1）
fn array_item(array: &Object, index: isize) -> *const c_void {
    unsafe { CFArrayGetValueAtIndex(array.raw(), index) }
}

/// 数组长度
fn array_len(array: &Object) -> isize {
    unsafe { CFArrayGetCount(array.raw()) }
}

/// 这个 App 的窗口（`AXWindows` 里的每一项都是窗口元素）
fn windows_in(app: &Object) -> Vec<Object> {
    let Some(value) = copy(app, "AXWindows") else {
        return Vec::new();
    };
    let mut windows = Vec::with_capacity(array_len(&value).max(0) as usize);
    for index in 0..array_len(&value) {
        // 数组随时可能被 App 改（窗口开了关了），下标越界会拿到空指针
        let item = array_item(&value, index);
        if item.is_null() {
            continue;
        }
        // 元素是数组持有的，这里 +1 保住自己那份，作用域结束各自释放
        unsafe {
            CFRetain(item as *mut c_void);
            if let Some(window) = Object::own(item as *mut c_void) {
                windows.push(window)
            }
        }
    }
    windows
}

/// 窗口号；私有接口失败时用枚举顺序顶替（同一次会话里稳定）
fn window_id(window: &Object, index: usize) -> u64 {
    let mut id: u32 = 0;
    let error = unsafe { _AXUIElementGetWindow(window.raw(), &mut id) };
    if error == ERROR_SUCCESS && id != 0 {
        return u64::from(id);
    }
    // 高位标记一下，避免和真的窗口号撞上（真的窗口号从 1 开始、远小于这个数）
    1 << 62 | index as u64
}

fn is_standard_window(window: &Object) -> bool {
    // 标准窗口才有标题栏、才会被用户当成"窗口"；对话框、面板、悬浮窗搬了反而碍事
    read_string(window, "AXSubrole").as_deref() == Some("AXStandardWindow")
}

fn is_full_screen(window: &Object) -> bool {
    // 全屏的窗口挂在独立空间上，搬不动也不该搬
    read_bool(window, "AXFullScreen").unwrap_or(false)
}

fn is_minimized(window: &Object) -> bool {
    read_bool(window, "AXMinimized").unwrap_or(false)
}

/// 辅助功能权限有没有（和注入键鼠是同一个权限）
pub fn available() -> bool {
    crate::host::macos::input_allowed()
}

/// 这个 App 里能搬的窗口：`(窗口, 标题)`，顺序和系统给的一致
pub fn windows_of(pid: i32) -> Vec<(WindowRef, String)> {
    if !available() {
        return Vec::new();
    }
    let Some(app) = application(pid) else {
        return Vec::new();
    };
    let mut listed = Vec::new();
    for (index, window) in windows_in(&app).into_iter().enumerate() {
        if !is_standard_window(&window) || is_full_screen(&window) || is_minimized(&window) {
            continue;
        }
        let title = read_string(&window, "AXTitle").unwrap_or_default();
        listed.push((
            WindowRef {
                pid,
                id: window_id(&window, index),
            },
            title,
        ));
    }
    listed
}

/// 所有 App 能搬的窗口（被控端自己的窗口除外：托盘、确认框不该被搬）
pub fn all_windows() -> Vec<(WindowRef, String)> {
    if !available() {
        return Vec::new();
    }
    let me = std::process::id() as i32;
    let mut all = Vec::new();
    for pid in pids_with_windows() {
        if pid == me {
            continue;
        }
        all.extend(windows_of(pid));
    }
    all
}

/// 按窗口号找到窗口元素（窗口关了、App 退了都返回 `None`）
fn find(window: WindowRef) -> Option<Object> {
    if !available() {
        return None;
    }
    let app = application(window.pid)?;
    for (index, element) in windows_in(&app).into_iter().enumerate() {
        if window_id(&element, index) == window.id {
            return Some(element);
        }
    }
    None
}

/// 窗口现在的位置和大小
pub fn frame(window: WindowRef) -> Option<Frame> {
    read_frame(&find(window)?)
}

/// 窗口的最小尺寸（`AXMinSize`，App 没声明就是 `None`）
pub fn min_size(window: WindowRef) -> Option<(f64, f64)> {
    let element = find(window)?;
    let value = copy(&element, "AXMinSize")?;
    let mut extent = CGSize::new(0.0, 0.0);
    let ok = unsafe {
        AXValueGetValue(value.raw(), VALUE_CGSIZE, &mut extent as *mut CGSize as *mut c_void) != 0
    };
    ok.then_some((extent.width, extent.height))
}

/// 把窗口挪到目标矩形，返回**实际**生效的矩形（系统可能不照做，见模块说明）
///
/// 先改尺寸再改位置：反过来的话，窗口还在原尺寸上就位时可能被夹在屏幕边缘，之后再放大就跑到屏外去了。
pub fn set_frame(window: WindowRef, want: Frame) -> Option<Frame> {
    let element = find(window)?;
    let before = read_size(&element);
    let size_ok = set_size(&element, want.width, want.height);
    let position_ok = set_position(&element, want.x, want.y);
    let after = read_frame(&element);
    debug!(
        pid = window.pid,
        id = window.id,
        ?before,
        size_ok,
        position_ok,
        ?after,
        "窗口搬运"
    );
    after
}

/// 现在有窗口的 App（`CGWindowList` 里出现的进程号，去重）
///
/// 用窗口列表而不是运行中的 App 列表：没有窗口的 App（后台服务、菜单栏程序）根本不用问，少一圈 IPC。
fn pids_with_windows() -> Vec<i32> {
    let list = unsafe { Object::own(CGWindowListCopyWindowInfo(LIST_ALL, 0)) };
    let Some(list) = list else {
        return Vec::new();
    };
    let pid_key = attribute("kCGWindowOwnerPID");
    let layer_key = attribute("kCGWindowLayer");
    let mut pids: Vec<i32> = Vec::new();
    for index in 0..array_len(&list) {
        let info = array_item(&list, index);
        if info.is_null() {
            continue;
        }
        // 字典里的值是列表持有的，只借来看，不接管
        let field = |name: &CFRetained<CFString>| -> Option<i64> {
            let value = unsafe {
                CFDictionaryGetValue(info, name.as_ref() as *const CFString as *const c_void)
            };
            if value.is_null() {
                return None;
            }
            unsafe { (*(value as *const CFNumber)).as_i64() }
        };
        // 只认普通窗口层：菜单栏、程序坞、状态栏、输入法的候选窗都在别的层上
        if field(&layer_key) != Some(0) {
            continue;
        }
        let Some(pid) = field(&pid_key) else {
            continue;
        };
        let pid = pid as i32;
        if !pids.contains(&pid) {
            pids.push(pid);
        }
    }
    pids
}

/// 按记录把窗口还回去，返回还成功的个数
pub fn restore(snapshot: &Snapshot) -> usize {
    if !available() {
        return 0;
    }
    let mut done = 0;
    for (window, frame) in snapshot.windows() {
        match set_frame(window, frame) {
            // 差 2 点以内算还原（辅助功能读回来的值带小数）
            Some(actual) if actual.distance(&frame) < 2.0 => done += 1,
            Some(actual) => debug!(
                pid = window.pid,
                id = window.id,
                ?frame,
                ?actual,
                "还原没落到位"
            ),
            None => debug!(pid = window.pid, id = window.id, "窗口已经没了"),
        }
    }
    done
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fallback_ids_never_collide_with_real_window_ids() {
        // 私有接口拿不到窗口号时用高位标记顶替，不能和真窗口号撞上
        assert!(1u64 << 62 > u32::MAX as u64);
    }

    #[test]
    fn reading_attributes_of_a_dead_element_is_none() {
        // 进程号乱给的句柄：系统要么建不出元素，要么读不到属性，两条路都该是 None 而不是崩
        assert!(windows_of(-1).is_empty());
        assert!(frame(WindowRef { pid: -1, id: 1 }).is_none());
    }
}
