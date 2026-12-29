//! 窗口搬运：把窗口挪到指定位置、搬之前记下原位、撤屏之后还回去。
//!
//! 虚拟屏（见 [`super::virtual_display`]）按控制端的尺寸造出来之后，上面的窗口还散在原处：不铺满就还是小窗居
//! 中，白造一块屏。这里做两件事：
//!
//! * **搬**（[`set_frame`]）：把窗口挪到目标矩形。系统不一定会照做（App 有最小尺寸、有贴边吸附、有的干脆不
//!   理），所以每次都把实际生效的矩形读回来，**调用方按返回值判断成没成**，不要假定设了就成；
//! * **记着还原**（[`Snapshot`]）：搬之前记下每个窗口的位置，会话结束、屏撤掉之后按记录还回去。记的是
//!   [`WindowRef`]（进程号 + 窗口号），没记窗口指针：中间 App 可能退出、窗口可能重建，还位时按窗口号重新找。
//!
//! 目标矩形怎么算（铺满哪块屏、装不下时怎么办）是纯逻辑，在 [`fit`] 里，可以脱离系统测。
//!
//! macOS 用辅助功能（`AXUIElement`）搬窗口，要「辅助功能」权限，和注入键鼠是同一个（见
//! [`super::macos::input_allowed`]）；没有权限时 [`available`] 为假，这里的所有调用返回 `None`，
//! 调用方据此降级成"只改分辨率、不铺满"。

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

use tracing::{debug, warn};

/// 一个窗口：进程号 + 窗口号（`CGWindowID`，同一进程内唯一，窗口关掉之后可能被复用）
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct WindowRef {
    pub pid: i32,
    pub id: u64,
}

/// 屏幕上的一个矩形（全局坐标，左上原点，单位点）
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Frame {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Frame {
    pub const fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            x,
            y,
            width,
            height,
        }
    }

    pub fn right(&self) -> f64 {
        self.x + self.width
    }

    pub fn bottom(&self) -> f64 {
        self.y + self.height
    }

    /// 四舍五入到整点：辅助功能返回的是点，带小数是浮点误差，不是真有半像素
    pub fn rounded(&self) -> Self {
        Self {
            x: self.x.round(),
            y: self.y.round(),
            width: self.width.round(),
            height: self.height.round(),
        }
    }

    /// 面积为零（窗口还没画出来、被折叠、或者读失败）
    pub fn is_empty(&self) -> bool {
        self.width < 1.0 || self.height < 1.0
    }

    /// 和另一个矩形差多少（两个方向里大的那个），用来判断"设进去了没有"
    pub fn distance(&self, other: &Self) -> f64 {
        (self.x - other.x)
            .abs()
            .max((self.y - other.y).abs())
            .max((self.width - other.width).abs())
            .max((self.height - other.height).abs())
    }
}

/// 搬窗口之前记下的位置，会话结束时还回去
///
/// 按 [`WindowRef`] 记，不按顺序记：两个窗口互换位置时，按顺序还位会还成对方的。同一个窗口记两次的话后记的
/// 覆盖先记的——搬第二次之前它已经在第一次的位置上了，还原目标应该是最初那个，所以 [`Snapshot::remember`]
/// 只在没记过时写入。
#[derive(Debug, Clone, Default)]
pub struct Snapshot {
    frames: HashMap<WindowRef, Frame>,
}

#[cfg_attr(not(test), allow(dead_code))]
impl Snapshot {
    pub fn new() -> Self {
        Self::default()
    }

    /// 记下一个窗口现在的位置；已经记过的保持最初那个
    pub fn remember(&mut self, window: WindowRef, frame: Frame) {
        if frame.is_empty() {
            return;
        }
        self.frames.entry(window).or_insert(frame);
    }

    pub fn len(&self) -> usize {
        self.frames.len()
    }

    pub fn is_empty(&self) -> bool {
        self.frames.is_empty()
    }

    pub fn get(&self, window: &WindowRef) -> Option<Frame> {
        self.frames.get(window).copied()
    }

    /// 还没还回去的窗口，按窗口号排序（测试和日志里顺序稳定）
    pub fn windows(&self) -> Vec<(WindowRef, Frame)> {
        let mut all: Vec<_> = self.frames.iter().map(|(w, f)| (*w, *f)).collect();
        all.sort_by_key(|(w, _)| (w.pid, w.id));
        all
    }

    /// 只留下这些窗口（会话里换了屏、窗口关了，都要把没用的去掉）
    pub fn retain(&mut self, keep: impl Fn(&WindowRef) -> bool) {
        self.frames.retain(|w, _| keep(w));
    }
}

/// 一块屏上能放窗口的区域
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Area {
    pub frame: Frame,
    /// 左边让出来的宽度（横着拿的手机，圆角在这边）
    pub left: f64,
    /// 顶上让出来的高度（菜单栏、灵动岛/刘海、控制端自己的工具栏压在画面上）
    pub top: f64,
    /// 右边让出来的宽度（横着拿的手机，圆角在这边）
    pub right: f64,
    /// 底下让出来的高度（程序坞、底部的主屏幕指示条、控制端底部工具栏）
    pub bottom: f64,
}

impl Area {
    pub fn new(frame: Frame) -> Self {
        Self {
            frame,
            left: 0.0,
            top: 0.0,
            right: 0.0,
            bottom: 0.0,
        }
    }

    /// 顶上、底下各让出多少（菜单栏、控制端压在上面的工具栏）
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn with_insets(self, top: f64, bottom: f64) -> Self {
        self.with_edges(self.left, top, self.right, bottom)
    }

    /// 四边各让出多少（点）：本机自己的（菜单栏、程序坞）和控制端报的（见 `qhand_proto::session`
    /// 的 `SafeArea`）合在一起，调用方先取每条边大的那个再传进来。负数当 0
    pub fn with_edges(mut self, left: f64, top: f64, right: f64, bottom: f64) -> Self {
        self.left = left.max(0.0);
        self.top = top.max(0.0);
        self.right = right.max(0.0);
        self.bottom = bottom.max(0.0);
        self
    }

    /// 真正能放窗口的矩形（让出来的边比屏本身还宽时收成 0，交给 [`fit`] 判 [`Fill::Skip`]）
    pub fn usable(&self) -> Frame {
        Frame {
            x: self.frame.x + self.left,
            y: self.frame.y + self.top,
            width: (self.frame.width - self.left - self.right).max(0.0),
            height: (self.frame.height - self.top - self.bottom).max(0.0),
        }
    }
}

/// 铺满的结论
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Fill {
    /// 直接放到这块区域
    Stretch(Frame),
    /// 窗口最小尺寸比区域大，装不下：按最小尺寸居中（宁可露到区域外，也别把窗口压成一条）
    Center(Frame),
    /// 区域太小、窗口也读不到尺寸，什么也不做
    Skip,
}

/// 算出某个窗口铺满这块区域该放哪儿（纯逻辑，见 [`super::layout`] 的模块说明）
///
/// 屏幕已经按控制端的比例造好了，所以这里是**直接拉伸**到区域大小，不再按窗口自己的比例缩放：窗口比例和屏幕
/// 不一样是常态（16:10 的窗口放在 19.5:9 的屏上），等比缩放只会在屏幕里面再留一圈黑边，等于白造屏。
///
/// `min_size` 是窗口的最小尺寸（辅助功能读 `AXMinSize`，读不到传 `None`）。装不下时居中、不拉伸——有的 App
/// 的最小尺寸比手机屏还大（大型 IDE、带侧边栏的编辑器），硬压会被系统顶回来，窗口一半在屏外，反而更难用。
pub fn fit(area: &Area, min_size: Option<(f64, f64)>) -> Fill {
    let target = area.usable();
    if target.is_empty() {
        return Fill::Skip;
    }
    match min_size {
        Some((w, h)) if w > target.width || h > target.height => {
            // 装不下：按最小尺寸摆，尽量居中（左边、上边留出一样多的空）
            let w = w.max(1.0);
            let h = h.max(1.0);
            Fill::Center(Frame {
                x: target.x + ((target.width - w) / 2.0).max(0.0),
                y: target.y + ((target.height - h) / 2.0).max(0.0),
                width: w,
                height: h,
            })
        }
        _ => Fill::Stretch(target.rounded()),
    }
}

/// 这个窗口现在是不是已经在目标位置上了（差不到 2 点就算在，免得每次会话都白搬一遍）
pub fn is_placed(current: &Frame, want: &Frame) -> bool {
    current.distance(want) < 2.0
}

/// 窗口露到区域外面多少点（四边里露得最多的那条），`0` 表示整个落在区域里
///
/// 铺满成不成不能只看"搬没搬到目标矩形"：最小尺寸比屏还大的窗口（大型 IDE、带侧边栏的编辑器）本来就被摆到
/// 区域外（见 [`fit`] 的 [`Fill::Center`]），这时位置和尺寸都对得上目标，窗口却有一截在屏外——控制端看到的
/// 是被裁掉的一块，不是铺满。所以成不成还要拿实际矩形跟区域再比一次。
pub fn spill(frame: &Frame, area: &Area) -> f64 {
    let usable = area.usable();
    if usable.is_empty() {
        return frame.width.max(frame.height).max(1.0);
    }
    (usable.x - frame.x)
        .max(frame.right() - usable.right())
        .max(usable.y - frame.y)
        .max(frame.bottom() - usable.bottom())
        .max(0.0)
}

/// 一个窗口没铺到位的原因
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MissKind {
    /// 系统没收下这次的设置（App 不响应辅助功能、窗口正在重建）
    Refused,
    /// 设进去了，但实际矩形和目标差得远（贴边吸附、最小尺寸把窗口顶回来）
    OffTarget,
    /// 设进去了、位置也对，但窗口比区域大，露到了屏外
    Overflows,
}

impl MissKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Refused => "refused",
            Self::OffTarget => "off-target",
            Self::Overflows => "overflows",
        }
    }
}

/// 一个没铺到位的窗口（日志里据此说清"谁、想要多大、实际多大、露出去多少"）
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Miss {
    pub window: WindowRef,
    pub want: Frame,
    /// 读回来的实际矩形；`None` 表示设置就没进去
    pub got: Option<Frame>,
    pub kind: MissKind,
    /// 实际矩形露到区域外多少点（[`MissKind::Refused`] 时按目标矩形算）
    pub spill: f64,
}

/// 铺满的结果：记下的原位 + 真搬过去的窗口 + 没搬成的
///
/// 调用方拿着它，会话结束交给 [`unfill`] 还回去。窗口中途被用户关掉、App 退出都没关系，还位时按窗口号重找，
/// 找不到就跳过。
#[derive(Debug, Clone, Default)]
pub struct Filled {
    taken: Snapshot,
    placed: Vec<WindowRef>,
    misses: Vec<Miss>,
}

impl Filled {
    pub fn snapshots(&self) -> &Snapshot {
        &self.taken
    }

    /// 真铺满到位的窗口数（[`Filled::misses`] 里的不算）
    pub fn placed(&self) -> &[WindowRef] {
        &self.placed
    }

    /// 没铺到位的窗口：它们要么没搬动，要么露在屏外
    pub fn misses(&self) -> &[Miss] {
        &self.misses
    }

    pub fn is_empty(&self) -> bool {
        self.placed.is_empty()
    }

    /// 接过更早那一次铺满记下的原位：同一个窗口以**最早**那个位置为准
    ///
    /// 屏换过尺寸（控制端改窗口大小、横竖屏切换）会再铺一次，那一次读到的"原位"其实是上一次铺完的位置；
    /// 直接拿它记着，撤屏时窗口就还原到了半路上（第一次铺满那一刻的位置，不是会话开始前的）。
    /// 调用方在换掉 [`CURRENT`] 之前用旧记录盖一遍
    pub fn adopt(&mut self, older: &Snapshot) {
        for (window, frame) in older.frames.iter() {
            self.taken.frames.insert(*window, *frame);
        }
    }
}

/// 把目标屏上的窗口都铺满这块区域
///
/// 只动**已经在这块屏上**的窗口（矩形和区域有交集）：别的屏上的窗口搬过来会把用户原来的桌面搅乱，
/// 而且那些窗口用户在控制端根本看不见。
///
/// 每个窗口搬之前记下原位；搬不动的（App 不响应、被系统顶回原尺寸）不算进去，还位时也不会去动它。
pub fn fill(area: &Area) -> Filled {
    let mut result = Filled::default();
    if !available() {
        return result;
    }
    let target = area.usable();
    for (window, _title) in all_windows() {
        let Some(current) = frame(window) else {
            continue;
        };
        // 不在本屏、或者已经收起来的窗口不管
        if current.is_empty() || !overlaps(&current, &target) {
            continue;
        }
        let fill = fit(area, min_size(window));
        let want = match fill {
            Fill::Stretch(rect) | Fill::Center(rect) => rect,
            Fill::Skip => continue,
        };
        if is_placed(&current, &want) {
            // 已经在这个位置了：不算"搬过"，会话结束也不用还原（还原反而会把它挪走）。
            // 但"在目标位置"不等于"铺满了"——装不下的窗口目标本身就在屏外，这种每次都要记一笔，
            // 否则日志里看不出它一直在露着
            let out = spill(&current, area);
            if out >= 2.0 {
                result.misses.push(Miss {
                    window,
                    want,
                    got: Some(current),
                    kind: MissKind::Overflows,
                    spill: out,
                });
            }
            continue;
        }
        result.taken.remember(window, current);
        match set_frame(window, want) {
            Some(actual) => {
                let off = actual.distance(&want);
                let out = spill(&actual, area);
                // 两条都要过：搬到了目标矩形（系统没顶回来），且整个落在区域里（没露到屏外）
                if off < 2.0 && out < 2.0 {
                    result.placed.push(window);
                } else {
                    // 搬是搬过了（原位已记，还原时挪得回去），但不算铺满
                    result.misses.push(Miss {
                        window,
                        want,
                        got: Some(actual),
                        kind: if off < 2.0 {
                            MissKind::Overflows
                        } else {
                            MissKind::OffTarget
                        },
                        spill: out,
                    });
                }
            }
            None => {
                // 系统没收下：窗口没动过，原位不用记（记了还原时反而去搬一个没搬过的窗口）
                result.taken.retain(|w| *w != window);
                result.misses.push(Miss {
                    window,
                    want,
                    got: None,
                    kind: MissKind::Refused,
                    spill: spill(&want, area),
                });
            }
        }
    }
    result
}

/// 两个矩形有没有重叠（面积大于零）
fn overlaps(a: &Frame, b: &Frame) -> bool {
    a.x < b.right() && b.x < a.right() && a.y < b.bottom() && b.y < a.bottom()
}

/// 现在铺着的那一份（[`fill_later`] 放进来的），撤屏时取出来还原
static CURRENT: Mutex<Option<Filled>> = Mutex::new(None);

/// 铺满的次序：连续几次铺满时，只有最后那次的记录算数，先完成的那些自己搬回去
static SEQUENCE: AtomicU64 = AtomicU64::new(0);

/// 在后台把窗口铺满这块区域，结果留给 [`restore_later`] 还原
///
/// 铺满要一个个窗口去问系统（每个窗口一次跨进程调用，App 卡住时还要等超时），在管理线程上做会把轮询拖住，
/// 所以这里开一条线程。管理线程只管喊一声。
///
/// 连喊两次（改过尺寸、屏重建了）时，先那次的结果作废并搬回原位，只有最后一次的记录留着还原——不然撤屏时
/// 还原的是中间那一版，窗口会落在半路上。但"原位"始终取**最早**那一份（见 [`Filled::adopt`]）：
/// 第二次读到的位置已经是第一次铺完的位置了。
pub fn fill_later(area: Area) {
    if !available() {
        return;
    }
    let ticket = SEQUENCE.fetch_add(1, Ordering::SeqCst) + 1;
    let spawned = std::thread::Builder::new()
        .name("qhand-layout".into())
        .spawn(move || {
            let mut filled = fill(&area);
            if SEQUENCE.load(Ordering::SeqCst) != ticket {
                // 期间又喊了一次：这次搬的不算数，搬回去（下次铺满会重新记原位）
                restore(filled.snapshots());
                return;
            }
            report(&filled, &area);
            let mut slot = CURRENT.lock().unwrap_or_else(|e| e.into_inner());
            // 之前那一次铺满记下的原位才是最初那个，接管过来（见 [`Filled::adopt`]）。
            // 不能像以前那样"把旧记录的窗口搬回去"：那次搬的正是现在要铺的这批窗口，
            // 搬回去等于刚铺完又被自己打回原位——屏换了尺寸就再也不铺满了
            if let Some(old) = slot.as_ref() {
                filled.adopt(old.snapshots());
            }
            slot.replace(filled);
        });
    if let Err(e) = spawned {
        debug!(error = %e, "开不出铺满窗口的线程");
    }
}

/// 把这次铺满的结论写进日志：铺到位的报 debug，没到位的报 warn
///
/// 以前这里什么都不打，只在别处按"设进去了"记一条成功——窗口比屏还宽、露在屏外时日志照样是成功，事后查不出
/// 问题。现在逐条带上实际矩形和露出去的宽度，真机上一次会话就能看出是哪个窗口装不下。
fn report(filled: &Filled, area: &Area) {
    let usable = area.usable();
    if filled.misses().is_empty() {
        debug!(
            placed = filled.placed().len(),
            area_w = usable.width,
            area_h = usable.height,
            "窗口铺满"
        );
        return;
    }
    for miss in filled.misses() {
        warn!(
            window = ?miss.window,
            reason = miss.kind.as_str(),
            area_w = usable.width,
            area_h = usable.height,
            want = ?miss.want,
            got = ?miss.got,
            spill = miss.spill,
            "窗口没铺满：{}",
            match miss.kind {
                MissKind::Refused => "系统没有接受窗口设置",
                MissKind::OffTarget => "实际矩形和目标不一致",
                MissKind::Overflows => "窗口比可用区域大，露到屏外",
            }
        );
    }
    debug!(
        placed = filled.placed().len(),
        missed = filled.misses().len(),
        "窗口铺满（部分没到位）"
    );
}

/// 在后台把铺满的窗口还回原位（屏撤掉之后调用）
pub fn restore_later() {
    // 作废还在跑的铺满：它搬完发现自己过期了会自己搬回去
    SEQUENCE.fetch_add(1, Ordering::SeqCst);
    let taken = {
        let mut slot = CURRENT.lock().unwrap_or_else(|e| e.into_inner());
        slot.take()
    };
    let Some(taken) = taken else {
        return;
    };
    if taken.is_empty() {
        return;
    }
    let spawned = std::thread::Builder::new()
        .name("qhand-layout".into())
        .spawn(move || {
            let done = restore(taken.snapshots());
            debug!(done, "窗口还回原位");
        });
    if let Err(e) = spawned {
        debug!(error = %e, "开不出还原窗口的线程");
    }
}

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
pub use macos::{
    all_windows, available, frame, min_size, restore, set_frame,
};

/// 能不能搬窗口（macOS 上要辅助功能权限；别的平台还没做）
#[cfg(not(target_os = "macos"))]
pub fn available() -> bool {
    false
}

#[cfg(not(target_os = "macos"))]
pub fn all_windows() -> Vec<(WindowRef, String)> {
    Vec::new()
}

#[cfg(not(target_os = "macos"))]
pub fn frame(_window: WindowRef) -> Option<Frame> {
    None
}

#[cfg(not(target_os = "macos"))]
pub fn min_size(_window: WindowRef) -> Option<(f64, f64)> {
    None
}

#[cfg(not(target_os = "macos"))]
pub fn set_frame(_window: WindowRef, _frame: Frame) -> Option<Frame> {
    None
}

#[cfg(not(target_os = "macos"))]
pub fn restore(_snapshot: &Snapshot) -> usize {
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    fn area(w: f64, h: f64) -> Area {
        Area::new(Frame::new(0.0, 0.0, w, h))
    }

    #[test]
    fn stretches_into_the_whole_area() {
        // 竖屏手机屏：直接铺满，不按窗口自己的比例缩
        assert_eq!(
            fit(&area(540.0, 1170.0), None),
            Fill::Stretch(Frame::new(0.0, 0.0, 540.0, 1170.0))
        );
    }

    #[test]
    fn keeps_the_menu_bar_and_dock_out_of_the_way() {
        // 顶上让出菜单栏、底下让出程序坞
        let a = area(1000.0, 800.0).with_insets(37.0, 60.0);
        assert_eq!(
            fit(&a, None),
            Fill::Stretch(Frame::new(0.0, 37.0, 1000.0, 703.0))
        );
    }

    #[test]
    fn keeps_rounded_corners_out_of_the_way_too() {
        // 横着拿的手机：左右是圆角，顶上是灵动岛，底下是主屏幕指示条
        let a = area(1170.0, 540.0).with_edges(27.0, 16.0, 27.0, 11.0);
        assert_eq!(
            fit(&a, None),
            Fill::Stretch(Frame::new(27.0, 16.0, 1116.0, 513.0))
        );
    }

    #[test]
    fn rounds_to_whole_points() {
        let a = Area::new(Frame::new(0.4, 0.6, 540.4, 1169.6));
        match fit(&a, None) {
            Fill::Stretch(f) => {
                assert_eq!(f, Frame::new(0.0, 1.0, 540.0, 1170.0));
            }
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn centres_a_window_that_cannot_shrink_small_enough() {
        // 最小 700 宽的窗口放进 540 宽的屏：横向装不下（贴左边、不压成负的），纵向按居中摆
        let fill = fit(&area(540.0, 1170.0), Some((700.0, 500.0)));
        assert_eq!(
            fill,
            Fill::Center(Frame::new(0.0, 335.0, 700.0, 500.0))
        );
        // 居中时不会算出负的偏移（窗口比区域还大就贴左上角）
        let tall = fit(&area(540.0, 300.0), Some((600.0, 800.0)));
        assert_eq!(tall, Fill::Center(Frame::new(0.0, 0.0, 600.0, 800.0)));
    }

    #[test]
    fn skips_a_degenerate_area() {
        assert_eq!(fit(&area(0.0, 0.0), None), Fill::Skip);
    }

    #[test]
    fn a_snapshot_keeps_the_first_position() {
        let w = WindowRef { pid: 1, id: 2 };
        let mut s = Snapshot::new();
        s.remember(w, Frame::new(10.0, 10.0, 100.0, 100.0));
        // 搬过之后再记一次，还原目标还是最初那个
        s.remember(w, Frame::new(500.0, 500.0, 100.0, 100.0));
        assert_eq!(s.len(), 1);
        assert_eq!(s.get(&w), Some(Frame::new(10.0, 10.0, 100.0, 100.0)));
    }

    #[test]
    fn a_snapshot_ignores_empty_frames() {
        // 读失败、窗口还没画出来的记它没用，还原时反而会把窗口挪到奇怪的地方
        let mut s = Snapshot::new();
        s.remember(WindowRef { pid: 1, id: 2 }, Frame::default());
        assert!(s.is_empty());
    }

    #[test]
    fn a_snapshot_lists_windows_in_a_stable_order() {
        let mut s = Snapshot::new();
        s.remember(WindowRef { pid: 2, id: 9 }, Frame::new(0.0, 0.0, 10.0, 10.0));
        s.remember(WindowRef { pid: 1, id: 5 }, Frame::new(0.0, 0.0, 10.0, 10.0));
        s.remember(WindowRef { pid: 1, id: 3 }, Frame::new(0.0, 0.0, 10.0, 10.0));
        let order: Vec<_> = s.windows().iter().map(|(w, _)| (w.pid, w.id)).collect();
        assert_eq!(order, vec![(1, 3), (1, 5), (2, 9)]);
    }

    #[test]
    fn retain_drops_windows_that_are_gone() {
        let mut s = Snapshot::new();
        s.remember(WindowRef { pid: 1, id: 1 }, Frame::new(0.0, 0.0, 10.0, 10.0));
        s.remember(WindowRef { pid: 1, id: 2 }, Frame::new(0.0, 0.0, 10.0, 10.0));
        s.retain(|w| w.id == 2);
        assert_eq!(s.len(), 1);
        assert!(s.get(&WindowRef { pid: 1, id: 1 }).is_none());
    }

    /// 屏换过尺寸、再铺一遍：还原目标仍是**最早**那个位置
    ///
    /// 第二次铺满读到的"原位"其实是第一次铺完的位置，直接记着的话，撤屏时窗口就留在半路上
    #[test]
    fn a_second_fill_keeps_the_first_position() {
        let w = WindowRef { pid: 7, id: 11 };
        let before = Frame::new(120.0, 80.0, 900.0, 640.0);
        let filled_once = Frame::new(0.0, 37.0, 1179.0, 2400.0);
        let mut older = Snapshot::new();
        older.remember(w, before);
        let mut again = Snapshot::new();
        again.remember(w, filled_once);
        let mut newer = Filled {
            taken: again,
            placed: vec![w],
            ..Default::default()
        };
        newer.adopt(&older);
        assert_eq!(newer.snapshots().get(&w), Some(before));
    }

    #[test]
    fn placed_means_within_two_points() {
        let a = Frame::new(0.0, 0.0, 100.0, 100.0);
        assert!(is_placed(&a, &Frame::new(1.0, 1.0, 101.0, 101.0)));
        assert!(!is_placed(&a, &Frame::new(5.0, 0.0, 100.0, 100.0)));
    }

    #[test]
    fn spill_measures_how_far_a_window_hangs_out() {
        // 540×1170 的屏，顶上让出 24 点菜单栏
        let a = area(540.0, 1170.0).with_edges(0.0, 24.0, 0.0, 0.0);
        // 正好铺满：一点不露
        assert_eq!(spill(&Frame::new(0.0, 24.0, 540.0, 1146.0), &a), 0.0);
        // 右边露出去 360 点（最小宽度 900 的窗口放在 540 的屏上）
        assert_eq!(spill(&Frame::new(0.0, 24.0, 900.0, 1146.0), &a), 360.0);
        // 左右各露一点时取大的那条边
        assert_eq!(spill(&Frame::new(-30.0, 24.0, 640.0, 300.0), &a), 70.0);
        // 压到菜单栏底下也算露
        assert_eq!(spill(&Frame::new(0.0, 0.0, 540.0, 1146.0), &a), 24.0);
        // 浮点误差不算露（判定那边按 2 点容差，见 `fill`）
        assert!(spill(&Frame::new(-0.4, 24.4, 540.0, 1146.0), &a) < 2.0);
    }

    /// 最小尺寸比屏还大的窗口：目标矩形本身就在屏外，不能算铺满
    ///
    /// 这是真机上出过的那种情况——横屏切竖屏，700 点宽的最小窗口放进 540 点的屏，位置和尺寸都"搬到了"，
    /// 但窗口有一截在屏外，日志却报成功。
    #[test]
    fn a_window_too_big_for_the_area_is_reported_as_overflowing() {
        let a = area(540.0, 1170.0);
        let Fill::Center(want) = fit(&a, Some((700.0, 500.0))) else {
            panic!("装不下时应该按最小尺寸摆");
        };
        assert!(spill(&want, &a) > 0.0);
        // 装得下的窗口照旧算铺满
        let Fill::Stretch(ok) = fit(&a, Some((300.0, 200.0))) else {
            panic!("装得下就该直接拉伸");
        };
        assert_eq!(spill(&ok, &a), 0.0);
    }
}
