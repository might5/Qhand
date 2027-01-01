# 更新日志

格式：每个版本一节，标题写成 `## vX.Y.Z` 或 `## vX.Y.Z-rc.N`。
发布时 `.github/workflows/release.yml` 会把与 tag 同名的那一节插到 Release 说明的最前面，所以标题必须和 tag 完全一致。

## v1.0.2-rc.10 — 2027-01-01

这一版把攒着的四件活一起出：Dock 四颗功能键换成定下来的系统符号，局域网发现可选网卡广播，按过快捷操作里的「锁屏」之后 10 秒内不再自动解锁，电视端输入弹窗的点击与焦点收成一套并按 1080p 重排。

- **Dock 四颗图标换成系统符号**（`ios/Qhand/Session/SessionDock.swift`、`ios/Qhand/Session/OrbToolbar.swift`、`client/src/components/Icons.tsx`）：音画同步 `video.and.waveform` → `waveform.circle`（圆框波形，与音量用的 `speaker.wave.2` 分开，20pt 下不会读成同一颗）；重建画面 `arrow.triangle.2.circlepath.camera` → `arrow.counterclockwise`（逆时针，方向与刷新用的 `arrow.clockwise` 相反，避免读成刷新界面/重连）；高分辨率补屏 `sparkles` → `rectangle.grid.3x2`（3×2 像素格，替掉读起来像「优化/美化」的星群）；窗口满屏 `arrow.up.left.and.arrow.down.right` → `square.resize`（虚线框里双向斜箭头）。Dock 条与长按功能面板同名同形一起改（面板里原本是 `waveform.path` / `arrow.clockwise`，一并对齐）；桌面端 `IconRestart` 的 `data-sym` 与自绘 SVG 一起换成逆时针箭头，普通刷新 `IconRefresh` 不动。三颗自绘 `Dock*.imageset` 保留在 `Assets.xcassets` 里，`assetIcon` 仍返回 nil 走系统符号，要恢复只放开三行注释。
- **局域网发现可选网卡广播**（新增 `crates/qhand-link/src/discover/iface.rs`，`broadcast.rs`、`mod.rs`、`crates/qhand-mobile/src/lan.rs`、`client/src-tauri/src/{config,lan,lib}.rs`、`winsvc/ipc.rs`、`client/src/lib/api.ts`、`backend/tauri.ts`、`settings/LocalGroups.tsx`、`locales/{zh,en}.ts`）：列出本机网卡（名字、地址、能不能用），设置里选一块之后 UDP 广播的目的地址与 mDNS 公告的地址都只走它，对面不会拿到连不上的地址；收不受影响，哪块网卡上来的都收。默认仍是每块能用的网卡都发。「只发现别人」「关闭」两档不广播，不显示这一项；选过的那块不在了（拔了、关了、改名）照实标出来，暂时按所有网卡发，插回来就恢复。值落在 `config` 里，写盘后发现模块马上重开两条通道。
- **按过「锁屏」10 秒内不自动解锁**（`android/.../controller/RemoteSession.kt`、`ios/Qhand/Controller/RemoteSession.swift`、`client/src/lib/session.ts`）：自己按锁屏、又被存着的密码立刻掀开，这个键等于没用。三端同一套判定——记下按锁屏的时刻（`SELF_LOCK_WINDOW_MS = 10_000`），这段时间内报上来的锁屏当成本机自己按的，不自动解锁；手动点「解锁屏幕」照样能解。标记只看一次就作废，锁开了也清零，对方没能锁上时不至于把下一次真的锁屏也跳过。
- **电视端输入弹窗点击与焦点**（`android/.../ui/tv/TvActivity.kt`）：鼠标点弹窗里的键一直没反应——以前拆成 `clickOnCenter` + `pointerTap` + `focusable` 三段，鼠标按下时内层 `focusable` 先把这次 Press 拿去聚焦，外层 `detectTapGestures` 看不到落下。现在触摸、外接鼠标左键、遥控器确认键三条路都交给同一个 `clickable`，焦点框也从它的 `interactionSource` 读，不再自己挂两套焦点源。大屏按 1080p 重排：`Dialog` 默认 560dp 宽度上限是给手机竖屏的，改为占屏宽三分之二（上限 800dp）、内容居中、键和字大一档，竖向压住——1080p 电视只有 720dp 高；地址模式占满整行、长了自动缩一档字号，六位控制码按三位一组留缝。焦点框默认不画（弹窗一开焦点落在「1」上，一进来就白着一颗键，看着像只有那颗能点），鼠标或手指一碰就收起来，遥控器才画。
- **电视端补「解锁屏幕」入口**（`android/.../ui/session/TvSession.kt`）：主栏锁屏后出现，首次输入密码并记住之后自动解锁。
- **Android versionCode**：`1000210`（1×1000000 + 0×10000 + 2×100 + 10）。
- **本机验证**：`tsc --noEmit` 通过，`node --experimental-strip-types --test tests/*.test.ts` 189/189 通过，`check-design.mjs --strict` 与 `check-native-materials.mjs --strict` 均 error 0；`cargo check -p qhand-link`、`-p qhand-mobile`、`client/src-tauri` 通过；iOS 按 CI 同一条 xcodebuild Release 命令构建 `** BUILD SUCCEEDED **` 并装机 iPhone Air（安装序号 3040）。本机没有 JDK 与 Android SDK，Android 侧未本地编译，交 CI 验证。

## v1.0.2-rc.9 — 2027-01-01

这一版是界面手感的一轮集中打磨：Dock 与功能面板的排布、横屏配色、画面窗口描边、转屏过场、键盘让位都改了，桌面端同步了转屏与换尺寸的过场口径。

- **功能面板与 Dock**（`ios/Qhand/Session/OrbToolbar.swift`）：行高统一到 46pt（`rowHeight` + 每个 `Section` 的 `.listRowInsets` + `defaultMinListRowHeight`，行内容显式 `minHeight` 居中）；Dock 快捷键并入功能面板二级页（`OrbPage.dockKeys`）；Dock 长按拖动排序改为松手时一次 `items.move(...)`，带边缘自动滚动；竖屏面板加高。顶栏仍用系统 `NavigationStack + List(.insetGrouped)`，不自绘。
- **Dock 键位页说明文案取消**（`OrbToolbar.swift`、`ios/Shared/L10n.swift`）：不再显示说明块，中英文 `dock_keys_hint` 词条一并删除，只留 `dock_keys_title`。
- **横屏状态胶囊配色**（`SessionDock.swift` 的 `SessionStatusRail.cell(_:)`）：正常内容从主题色改白字，单位透明度 0.65 / 0.75，信号正常态也用白；低电量、低帧率、高延迟仍用告警色，未收到数据仍用淡灰，左右两侧统一。
- **画面窗口玻璃边**（`SessionController.swift`）：新增 `videoRim` + `rimStroke` + `rimGlow` + `rimGradient`，1pt 上亮下暗渐变描边、3pt 淡外晕，内沿 0.5pt、圆角 `windowRadius - 0.5`，随 `videoWindow.frame` 同步，`isUserInteractionEnabled = false` 不吃点击。
- **转屏过场不再固定 0.9 秒收场**（`SessionController.swift`、`ios/Qhand/Controller/VideoDecoder.swift`）：`TurnMotion.turnGiveUp` 由 0.9 抬到 4 秒，新增 `turnIdleGiveUp = 0.9`——有进展（尺寸变、有新帧、屏尺寸通知）就继续等，完全没动静才早退；`VideoDecoder` 新增 `onFrameSize`，用 `CVPixelBufferGetWidth/Height` 报真实上屏帧尺寸，画面比例改按 `renderedVideoSize ?? session.videoSize` 摆，被控端先报新尺寸还推旧尺寸帧时不会把旧帧拉成新比例。
- **键盘上推整块画面让开**（`SessionController.swift` 的 `computeKeyboardShift()`）：一律按 `windowRect()` 下沿推，`limit = view.bounds.height - keyboardHeight - 52`，位移上限为画面高度的 70%；不再按手指落点缩量，删掉落点记录与重推分支。
- **横竖屏玻璃亮暗不一致**（`SessionController.swift` 的 `ambientLayer`）：底色渐变原来写死竖向，横屏 Dock 贴右侧压在中段最暗档上。现在 `layout()` 按窗口宽高转置方向——横屏左→右、竖屏上→下，横屏左右两端对应竖屏上下两端，Dock 无论贴哪侧都落在亮段。
- **桌面端同步转屏 / 换尺寸过场**（`client/src/lib/session.ts`、`client/tests/session.test.ts`）：新增 `RESIZE_IDLE_MS = 900` 与 `resizeIdleTimer`，`turning` 去掉 Windows 例外，行为与 iOS 一个口径——对方一点动静都没有就早退，有新尺寸的画面进来就不早退。`npx tsc --noEmit` 通过，`node --experimental-strip-types --test tests/*.test.ts` 189/189 通过，`npx vite build` 成功。
- **Android versionCode**：`1000209`（1×1000000 + 0×10000 + 2×100 + 9）。
- **本机验证**：`check-design.mjs --strict`、`check-native-materials.mjs --strict` 均通过；`cargo check --release --offline`（`client/src-tauri`）通过；iOS 按 CI 同一条 xcodebuild 命令、全新派生目录 `build/dd_ci_rc9` 全量验证 `** BUILD SUCCEEDED **`。

## v1.0.2-rc.8 — 2027-01-01

修设置面板「被控行为」里逐个断开控制端点了没反应。

- **会话号改成字符串穿过界面**（`status.rs` 的 `Controlling.session_id`、`lib.rs` 的 `host_kick`、`api.ts` / `host-controllers.ts` / `LocalGroups.tsx`）：中转服务器给每条会话分配的是随机 64 位整数（`server/src/broker/relay.rs` 的 `add_session` 用的 `rng.random::<u64>()`），而 JS 的 number 只有 53 位精度，发到面板上时已经变成另一个号码，再传回来在会话表里找不到任何会话，`KickSession` 就静默什么都不做——现象是点行内「断开」完全没反应、两台控制端都还连着、控制端那边也没有断开提示。「全部断开」不传号码，所以一直是好的。现在号码按字符串发到界面、传回来再解析成 `u64`，号码不是数字时记一条 warn 后返回。
- **单测**：`status` 的断言改成 `sessionId` 是字符串，并新增一条「2^53+1 的号码穿到界面再解析回来仍是原值」。前端 `npm test` 187 条全过，`npm run tauri build` 本机构建通过。

## v1.0.2-rc.7 — 2026-12-31

继续修 iOS 出包的类型检查超时，功能仍与 rc.5 一致。

- **Dock 的 `body` 整条链降压**（`SessionDock.swift`）：rc.6 只是把玻璃留白拆出来，CI 的 Swift 6.3（Xcode 26.6）还是报同一处 `unable to type-check this expression in reasonable time`，位置挪到了 `.onAppear` 里的 `onPanel(true)`。这次把 8 个观察器的内联闭包全换成具名方法引用（`osChanged` / `panelChanged` / `framesChanged` / `demoTipChanged` / `demoStepChanged` / `featureOpenChanged` / `onAppearAction`），玻璃的 if/else 抽成 `@ViewBuilder var glassView`，`body` 里只剩引用名字，不再需要推断闭包签名。
- **本机按 CI 参数全量验证**：`-configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/dd_ci2` 且全新派生目录，`** BUILD SUCCEEDED **`。本机 Swift 6.4.4 比 CI 的 26.6 宽松，所以这次特意用同一条 xcodebuild 命令行、不用缓存复现。

## v1.0.2-rc.6 — 2026-12-31

只修 rc.5 出包时的两处编译问题，功能与 rc.5 完全一致。

- **Android 补 `LocalContentColor` 导入**（`PhoneSession.kt` 防窥那一行的图标颜色）：rc.5 里用了 `LocalContentColor.current` 却没导入，CI 报 `Unresolved reference`。本机没有 Java 运行时，`compileDebugKotlin` 跑不起来，这个错只能等 CI 暴露。
- **iOS Dock 玻璃留白拆成计算属性**（`SessionDock.swift` 的 `glassPadding`）：原来四边留白写成一个嵌套三元表达式直接塞给 `.padding`，CI 上 arm64 设备构建报 `unable to type-check this expression in reasonable time`。拆出来之后真机 SDK 的 Release 编译通过。

## v1.0.2-rc.5 — 2026-12-31

这一版把 iOS 会话界面的 Dock 补齐成一套完整的操作入口：每颗按钮点完都在画面层弹一条玻璃胶囊提示，文案写「按下去会发生什么」而不是当前状态；这排格子能滚、能长按拖着换位，气泡跟着按钮走。顺带把功能面板与入口按钮摆成共线同宽、圆形底只在按下和展开时出现，三端转屏过场压到 260 / 300ms、转屏兜底降到 0.9 秒，横屏状态药丸补上信号与码率。

### Dock 提示气泡（新增）

- **每颗按钮点完弹一条提示**（`ios/Qhand/Session/SessionDock.swift` 的 `showTip`、`SessionController.swift` 的 `showDockTip` / `DockTipBubble`）：Dock 的宿主只有 Dock 那么大，气泡画在它里面会被裁掉，所以由 Dock 把「文案 + 那颗格子的坐标」回报给会话控制器，在画面这一层单独挂一个小宿主来画。样式取会话页 toast 同一套：白字 `footnote`、玻璃胶囊、左右 14 / 上下 9，2 秒后自己淡掉。
- **离按钮 36pt**（`DockTip.gap`）：手指点完还压在按钮周围一圈，26pt 时字会被指尖挡住。
- **文案按动作写**（`tipText`、`targetOn`，`L10n` 的 `dock_tip_open` / `dock_tip_close` / `dock_tip_opening` 与 `dock_tip_mission_mac` 等）：开关类报「打开声音 / 关闭声音」，一次性的补成动作短语（打开键盘、切换显示器、请求解锁、整屏适配、打开调度中心 / 任务视图、打开强制退出 / 任务管理器），防窥要对方换好显示器才生效、中间那几秒报「正在打开」。目标状态在 `perform` **之前**算：麦克风、防窥这类要等对方回话才真的变，点完再读会读到旧值，把「打开」报成「关闭」。
- **气泡跟着按钮走**（`cellFrames`、`followTipIfNeeded`、`SessionController.placeDockTip`）：每颗格子在 Dock 的命名坐标里登记自己的位置，滚动、长按拖动换位、转屏后按最新位置重算；同一条文案再来一次只挪位置，不重新计时。
- **横屏让到画面那一侧**（`dockTipOrigin`）：竖屏 Dock 是横条，气泡浮在按钮上方居中；横屏 Dock 是竖条，气泡让到**靠画面中间**那一侧、与按钮中线对齐，否则会压住相邻的按钮。坐标一律夹在安全区内。
- **键盘与右端功能面板按钮不报气泡**：这两颗按下去本身就看得见（键盘弹出来、面板展开），再贴一条是噪音。
- **键位区末尾的「+」报「自定义键位 / 收起键位面板」**（`inlineTipID`）：它不在 `items` 里，位置自己量一份。

### Dock 交互

- **长按 0.45 秒后可拖动换位**（`reorderGesture`、`DockStore.save`）：跨过一整格才换一位（`reorderStep = cell + stripGap`），拖动中那颗放大 1.14、抬到最上层，被拖时这排不许同时滚；长按之后不动就抬手，仍是进键位面板；轻点照旧执行动作。每跨一格写回一次偏好，中途被系统手势打断也不会丢。
- **按钮间距 6 → 8**（`stripGap`）：挨着点不容易点错。
- **右端功能面板按钮加圆形底**（`DockPressStyle(circle:active:)`）：常态无底，按下白 22%，面板展开时常驻白 16%；展开时图标转 `Theme.accentText`。
- **防窥进 Dock**（`DockAction.privacy`、`SessionDock.isAvailable`）：要对方能开（驱动装齐、允许辅助功能）且不是只读会话才亮着；图标跟三端统一成眼睛语义。
- **多屏时「显示器」那颗带序号**（`displayOrdinal`）：一眼看出现在看的是第几块屏。
- **只读会话里整排变暗**（`session.viewOnly`）：键盘、键位、防窥、麦克风、解锁这些发不出去的，用键位面板同一档 `Theme.faint` 暗着。

### 功能面板（iOS）

- **排版收紧**（`OrbToolbar.swift`）：`.listSectionSpacing(10)`、`.environment(\.defaultMinListRowHeight, 36)`、`.contentMargins(.top, 0, for: .scrollContent)`，顶部那段空白归零；顶栏仍是系统导航栏，不自绘（自绘会在进出二级页时跳一下）。
- **「断开」挪到右上角并带文字**：原来压在列表最下面一段，得滚到底才够得着；只用「矩形 + 右箭头」那个图标容易被当成返回，改成显式 `HStack { 图标; Text(L.t("disconnect")) }`（`Label` + `.titleAndIcon` 在这里只显示图标）。
- **面板与入口按钮共线**（`panelPocket`、`panelWidth(_:)`）：竖屏面板右边缘与按钮右边沿在一条线上，横屏上方展开时底边与按钮下边沿在一条线上；宽度按屏幕短边统一，横竖屏同宽（Air 上约 330pt）。
- **横屏上提 14pt**：`.padding(.top, landscape ? -14 : 0)` 必须放在 `.clipShape(shape)` **内侧**，放外面内容会溢出面板边界。

### 转屏过场（三端）

- **时长统一**（iOS `TurnMotion`、Android `TurnTransition`、桌面 `--turn-out`）：进 260ms、出 300ms（原来 520ms，真机上「人都看清了还在糊」）、settle 200ms；转屏兜底 900ms（`turnGiveUp` / `TURN_TURN_GIVE_UP_MS`），连接场景仍是 8 秒——那时候底下本来就没画面，等被控端建屏是应该的。
- **收场只等「尺寸不再变」**（`settle` / `TURN_SETTLE_MS`）：原来还要求「这段时间没有新帧」，对方画面一直在动（视频、动画、光标闪）时那个条件永远不成立，过场只能一路吃到兜底才散；「新尺寸的画面真到了」已由帧数上涨单独保证。
- **翻 180° 不再停在挖孔那一侧**（`deviceTurned`）：横屏直接翻 180°、中途不经过竖屏时窗口尺寸不变，UIKit 不走 layout，补听 `UIDevice.orientationDidChangeNotification`，下一帧与 0.2 秒后各 `setNeedsLayout()` 一次。

### 状态药丸（iOS 横屏）

- **补信号图标与码率**（`SessionStatusRail`）：上段 `signal / clock / battery`，下段 `fps / rtt / bitrate`；延时超 150ms 时信号换 `wifi.exclamationmark`，码率 ≥ 1Mbps 用 Mbps 一位小数、否则 kbps；组内间距 −2、组间 8。

### 图标统一

- **防窥三端同一语义**：眼睛 = 看得见（关着），眼睛带斜线 = 对方那块屏黑着（`eye.slash.fill` / `VisibilityOff` / 新增的 `IconEyeSlash`）。
- **重建画面统一成 `IconRestart`**（`arrow.triangle.2.circlepath`），普通刷新 `IconRefresh` 不动。

### 其它

- **提示条关闭叉热区放大**（`SessionViews.swift`）：30pt 圆按 32pt 画、44pt 可点，叉不再难点。
- **仓库忽略本机派生数据**（`.gitignore` 的 `/build/`）：`-derivedDataPath build/dd_air` 生成的中间对象、模块缓存、索引与 `.app` 每次编译重生成，不入库。

## v1.0.2-rc.4 — 2026-12-30

这一版两件事。一是 rc.3 把「连上要不要把窗口铺满」做在了被控端（`config.toml` 加本机托盘菜单），口径不对：这件事该由**控制端**决定——控制端在设置里选「连接默认」，连上之后告诉对方要不要铺。整条挪过去，被控端只负责照做。二是 iOS 会话界面的一轮打磨：Dock 功能键精简后扩到 19 个、加号里点一下就加、按下有触感，横屏那两颗状态药丸跟着挖孔换侧，同时把三端的「资源库」拿掉。

### 变更

- **「连接默认」新增「让对方窗口铺满」**（三端都加，默认打开）：
  - iOS：设置 → 远程控制 → 让对方窗口铺满（`ios/Shared/SharedStore.swift` 的 `AppSettings.fillRemote`，`ios/Qhand/UI/SettingsView.swift` 的 `setFillRemote`）
  - 桌面控制台 / 网页版：设置 → 连接默认 → 让对方窗口铺满（`client/src/lib/conn-defaults.ts` 的 `ConnDefaults.fillWindows`，`components/settings/ConnGroup.tsx`）
  - Android：设置 → 视频 → 让对方窗口铺满（`android/.../data/Stores.kt` 的 `Settings.fillWindows`，`ui/phone/SettingsTab.kt`）
- **连上就按「连接默认」告诉对方一次**（`ios/Qhand/Controller/RemoteSession.swift` 的 `onConnected`、`client/src/lib/session.ts` 的 `pushFillWindows`、`android/.../controller/RemoteSession.kt` 的 `pushFill`）：走既有的 `ControllerMsg::FillWindows`（`#n(21)`，JSON `fillWindows`）。放在"连上"而不是握手里，是因为被控端每个新会话都会忘记上一次的说法（`forget_fill_choice`），重连之后必须重新说一次。
- **改这一项立刻作用于当前会话**：设置页里改完就调 `setFillWindows`，正连着的这台马上跟着铺满 / 还回原位，不用等下次连接。
- **被控端不再提供开关**（`client/src-tauri/src/tray.rs`、`lib.rs`、`client/src/components/settings/LocalGroups.tsx`）：撤掉托盘菜单里的「连接时铺满窗口」和控制台「被控行为」里那一项，免得两处都能设、口径打岔。
- **`config.toml` 的 `fill_windows` 降级为兜底默认**（`config.rs`、`host/virtual_display/mod.rs`）：只在对面没说时生效（控制端版本旧、或者不是 Qhand）。`FILL_SAID` 的语义从"控制端这次会话自己切的"改成"控制端连上时按它的连接默认说的"，`fill_wanted()` 仍然是它优先、兜底在后。
- **文案与注释同步**（`ios/Shared/L10n.swift`、`client/src/locales`、Android 的 `strings.xml`、`crates/qhand-proto/src/session.rs` 的 `FillWindows` 注释）：都写明这是控制端的「连接默认」，被控端的 `fill_windows` 只是兜底。

### iOS 会话界面

- **Dock 功能键精简后扩到 19 个**（`ios/Qhand/Session/SessionDock.swift` 的 `DockAction`）：`keyboard, sound, mic, avSync, fit, fitNow, adaptive, hidpi, fill, mission, lock, screenshot, forceQuit, unlock, rotate, display, files, rebuild, minimize`。替对方按系统组合键的那几项（调度中心 / 任务视图、锁屏、截屏、强制退出 / 任务管理器）在 Dock 上一律走 `keyCodes(os:)`，mac 与 Windows / Linux 各一套；手机当被控端时用不上的项在键位面板里灰着，Dock 上也不显示。
- **「＋」里点一下就加进 Dock**（`DockPalette`、`DockStore`）：功能键、单键、组合键、实时信息都在同一张面板里，点了加、再点拿掉，改完立刻生效。`QhandDockVersion` 升到 4，迁移时无条件补 `fill` 与 `mission`——Dock 配置跨设备共用，不按当前对方系统判断，手机被控端时那颗灰着的可以手动拿掉。
- **按钮间距与按下触感**（`stripGap`、新增 `DockHaptic`）：可滑动键位区的按钮间距 4 → 6，一排仍放得下，挨着点也不容易点错；按下即有轻触感——常驻一个 `.light` 的 `UIImpactFeedbackGenerator`，按 `prepare()` + `impactOccurred(intensity: 0.75)` 触发，挂在 `DockPressStyle` 的 `isPressed` 上，按下震、抬起不震。功能键、键位、`+`、右端面板按钮、面板里的候选格子、恢复默认、关闭叉全都有。
- **Dock 格子放大**（`SessionDock.cell`）：28 → 32，图标 15 → 19pt、键名 11 → 13pt、加号 14 → 18pt；`barHeight` 保持 44（与首页右上那颗系统「已连接」按钮实测等高），省下来的高度全还给画面。
- **键位面板的关闭叉和功能面板是同一颗**：30pt 圆、`xmark` 13pt semibold、同一层 `.orbGlass(Circle())`、同一条 `DockPressStyle`，点一下收面板；「恢复默认」也补了触感。
- **帧率与延时合并成一颗格子**（`DockItem.metric`、`DockMetric.live`）：不再各占一格，两行小字 `fps` / `ms` 挤在 32×32 里；常态 `Theme.accentText`，帧率 < 24 或延时 > 150 ms 时对应数字转 `Theme.warn`。老存档里 `metric: "fps"` / `"rtt"` 都归到这一颗。
- **横屏状态药丸只在挖孔那一侧**（`SessionStatusRail`、`SessionController.layoutStatusRail`）：两颗药丸与功能 Dock 永远分居两侧，侧别自己算 `dockOnLeft = landscape && !islandOnLeft`，不能拿左右安全区判断（iPhone Air 横屏左右安全区都是 68pt，对称）。横屏直接翻 180°、中途不经过竖屏时窗口尺寸不变，UIKit 不再走 layout，Dock 会留在原侧压住挖孔：补听 `UIDevice.orientationDidChangeNotification`，下一帧与 0.2 秒后各 `setNeedsLayout()` 一次，怎么转都不会跑到挖孔那边。
- **药丸按 iPhone Air 的实测口径对齐**：挖孔 125.34 × 36.67pt、距边 20pt（`islandInset` 11 → 20），两颗药丸远离挖孔那一头各内缩 6pt（新增 `railEndInset`，断口与挖孔之间 12pt 呼吸位不变）。胶囊文字放大——时钟 9 → 12pt、数字 10 → 13pt、单位 6 → 10pt，格子 30 × 28；多位数用 `minimumScaleFactor` 自动缩，`100% / 1000 fps / 999 ms` 也不会撑破。
- **模拟器自测宿主默认不出声**（`ios/Qhand/Core/DebugHost.swift`）：440 Hz 只在启动参数带 `-QhandHostSelfTestAudio 1` 时才推。
- **调试面板不再自己弹**（`SessionDock.launchPanel`）：`QHAND_DOCK_PANEL=keys` 只在 Xcode 调试且 `OS_ACTIVITY_DT_MODE` 存在时生效——`devicectl` 启动会继承 shell 环境变量，以前真机每进一次会话就自动弹面板。

### 资源库移除

- **iOS**（`SessionDock.swift`、`Controller/RemoteSession.swift`、`Core/Protocol.swift`、`Shared/Model.swift`、`Shared/L10n.swift`）：撤掉 `apps` / `launchApp` / `appIcon` 三条命令与 `apps` / `appIcon` 两个事件、`AppEntry` 及其解析、Dock 里那块就地展开的应用库，右端只剩一颗功能面板按钮。
- **桌面控制台 / 网页版**（`client/src`）：删掉 `components/AppsPanel.tsx` 与一级菜单「应用」入口，`lib/session.ts`、`lib/api.ts` 里的 `AppEntry`、图标请求队列、`launchApp` 一并清掉，两套文案与那段样式同步删除，测试 189 → 187 项。
- **被控端不动**：Rust 侧照常上报应用清单（`client/src-tauri/src/host/apps.rs` 未改），只是客户端不再展示；以后要做回来，协议这一头还在。

### 说明

- 三端「连接默认」的哲学不变：这里定的是**以后每次连接**怎么来；iOS 与桌面端改完会立即下发给当前会话。
- 被控端配置里的 `fill_windows` 还在（手改仍然有效），只是界面上不再暴露。

## v1.0.2-rc.3 — 2026-12-30

rc.2 之后的补丁，只有一件事：**连上之后要不要把本机窗口铺满虚拟屏，现在可以关**。以前是一律铺满——远程看到整块桌面是方便，但本机接了大屏、窗口本来就摆得开时，铺满反而把人家摆好的位置全打乱，断开才还回去。现在被控端的 `config.toml` 多一个 `fill_windows`（默认还开着，行为和以前一样），托盘菜单、控制台设置面板都能切；控制端在这次会话里也能自己切，新会话回到设置里的默认。

### 变更

- **被控端配置新增 `fill_windows`**（`client/src-tauri/src/config.rs`）：默认 `true`，即"连上就铺满"，和以前一样；改成 `false` 之后连上不动窗口，窗口留在原处。写进 `config.toml` 时带一段中英说明（`save_fill_windows`、`fill_windows_note`），走的是 `prevent_sleep` / `pause_awdl` 那一套。
- **铺满发生在屏稳下来那一刻，开关当场问一次**（`host/virtual_display/mod.rs`、`mac.rs`）：新增 `FILL_DEFAULT`（设置里的默认）与 `FILL_SAID`（控制端这次会话自己切的），`fill_wanted()` 合起来算；管理线程到"该铺了"那一步才问，关着就只把 `filled` 记上、不搬窗口。原来的行为、时机、让出的边（菜单栏 / 程序坞 / 刘海 / 控制端安全区）一点没变。
- **托盘菜单加「连接时铺满窗口」**（`client/src-tauri/src/tray.rs`、`lib.rs`）：勾选状态取自运行中的那份默认值（`fill_default()`，不读 `config::settings()`——那是进程启动时的快照）。勾掉时除了写配置，还顺手把**当前这次会话**已经铺满的窗口还回原位，点了就能看见效果，不用等下次连接。
- **控制台设置面板同一项**（`client/src/components/settings/LocalGroups.tsx`、`lib/api.ts`、`locales`）：被控行为里加「连接时铺满窗口」，和托盘菜单写的是同一个键（`apply_setting` 里同步 `set_fill_default`），只在 macOS 上显示（窗口搬运只有 macOS 有）。
- **协议新增 `ControllerMsg::FillWindows`**（`crates/qhand-proto/src/session.rs`，`#[n(21)]`，走 Control 通道）：控制端在当前会话里切「铺满 / 不铺满」，被控端收到就照新的意思做一次——开就重新铺，关就 `layout::restore_later()` 把窗口还回去。链路层补齐 `Command::FillWindows`（JSON `fillWindows`，给 iOS / Android / 网页版用）、`Request::FillWindows` 与各平台的处理（`qhand-mobile` 的 Android 被控端没有窗口可搬，忽略）。新会话开始时 `FILL_SAID` 清回 0，回到设置里的默认。
- **iOS 设置页加「让对方窗口铺满」**（`ios/Qhand/Core/Protocol.swift`、`Controller/RemoteSession.swift`、`UI/SettingsView.swift`、`Shared/L10n.swift`）：只覆盖当前这次连接（下次连接照被控端自己的设置），文案里写清了怎么改默认。

### 说明

- 铺满过的窗口原位仍记在 `host::layout` 里，断开、或者会话中关掉开关时都还回去；`fill_later` 的 `Filled::adopt` 保证重复铺满时"原位"始终是最早那一份，不会记成铺满后的位置。
- 大屏上嫌多余：托盘菜单里勾掉「连接时铺满窗口」即可（或在控制台设置里关），以后连接都不再动窗口。

## v1.0.2-rc.2 — 2026-12-30

rc.1 之后的第二个预发布版，主体是 iOS 控制端的会话界面：底部 Dock 重做成**屏幕底部正中的悬浮胶囊**（功能键当主体、系统快捷键收进自定义面板、应用库在 Dock 里就地展开，横屏也一样居中在底部），画面摆进一层看不见的固定窗口、可用区四边对称地算、键盘弹起不再把画面缩小，画面周围那几块留白改成跟着画面平均色走。Mac 被控端的应用清单改为只报 Dock 上的应用；iOS 打包脚本修掉广播扩展已删除后仍要签名的死结。

### 变更

- **iOS 会话 Dock 重做**（`ios/Qhand/Session/SessionDock.swift`，新增）：Dock 从 `SessionController` 里拆出来单独成文件。键位模型分成两类——`DockKey` 存一组 HID 键码（`["MetaLeft", "KeyC"]`，界面文案由 `KeyMap.label` 拼，中英切换不会对不上），`DockAction` 是 Qhand 自己的动作（键盘 / 声音 / 适应屏幕 / 旋转 / 显示器 / 文件 / 重启采集 / 回首页）。Dock 上现在放的是这些功能键（默认 4 个动作 + 一颗 Esc），以前那排全是发给对方的组合键，而 Dock 的用处本来就是操作这次会话，那些动作原先生长在悬浮菜单里、每次都要点球再点两层。系统快捷键按需从「＋」里加，候选来自 `DockPalette`：16 个单键（Esc / Tab / Enter / 方向键 / 翻页 / F2 / F5 …）加一批组合键，mac 上另有 ⌘Space 聚光灯、⌃↑ 调度中心、⌥⌘Esc 强制退出、⌃⌘Q 锁屏、⇧⌘5 截图工具、⇧⌘4 区域截图（非 mac 把修饰键换成 Ctrl）。键位存在 `DockStore`（UserDefaults，按被控端系统各存一份），换了系统才重排默认项；发送时修饰键先按、后松，跟真人按键一致，不然应用收到的是断开的组合键。
- **Dock 改为底部居中的悬浮胶囊，横屏同样**（`SessionController.swift`、`SessionDock.swift`）：Dock 不再铺满整宽、也不再在横屏转成贴右边的竖条。竖屏与横屏共用同一套规则——横排在屏幕底部正中，左右各留一道 `dockEdge` 再按 0.80 收一次宽度（420pt 宽的屏上胶囊本身约 257pt，跟参考图的比例一致），下沿距屏幕底 = Home 条 + 6pt 缝（约 40pt）。玻璃常态是 `Capsule()`（半径取半高，就是那颗浮着的药丸），只有键位面板展开时换成 `RoundedRectangle(cornerRadius: 36)`——那时玻璃长高一截，Capsule 的半径会跟着变成半宽，整块被裁成椭圆、面板边上会缺一块。横屏 Dock 挪回底部之后，可用区下边、悬浮球的可用区都跟着改成让开底部那一条；以前横屏是让右侧、竖屏让底部，两套规则算出来的位置对不上。
- **Dock 参与布局**（同上）：横竖屏都从可用区底部扣掉 Dock 那一条，被控端那块屏按新比例走，画面不会被 Dock 压住一截。宿主给 SwiftUI 的是一层透明容器（`UIHostingController` 的根视图默认不透明、还会自己吃手势），只把 Dock 自己的范围交出去。
- **打开键位面板不再推画面**（同上）：以前面板一开就按新高度重报一次分辨率，自适应分辨率开着时被控端那块屏跟着换宽高比、整个桌面重排一遍，看到的就是「画面被推开并抖一下」。现在只重摆 Dock 容器（玻璃向上长高覆盖画面），`availableRect()` 一点没变；面板本身浮在画面上，不从画面里再扣尺寸。
- **应用资源库接入 iOS**（`ios/Qhand/Core/Protocol.swift`、`Shared/Model.swift`、`Controller/RemoteSession.swift`、`Session/SessionDock.swift`）：补齐 `apps` / `launchApp` / `appIcon` 三条命令与 `apps` / `appIcon` 两个事件，`AppEntry` 与 Rust 的 `qhand_proto::session::AppEntry` 对齐，启动时 `id` 原样回传、不在客户端这边猜。清单只在一份都没有时去要，重连后失效；图标按格 `onAppear` 现取（同一 id 只问一次，回 `png = null` 的也记一笔，免得滚动时反复问同一个）。应用库在 Dock 条里**就地展开**：点右边的格子按钮，键位区整块换成应用图标，同一个高度 / 同一个宽度，不再另开面板、不再把玻璃顶高一截；容器用 Lazy，否则一展开就有上百格同时 `onAppear`，几百个图标请求一口气甩给被控端，对方来不及回、界面整排空块。取不到图标时只留一个淡淡的通用符号，不铺底色。
- **应用图标不再套方框**（`SessionDock.swift` 的 `appIconCell`）：去掉那层白色圆角底与 3pt 内缩，图标按 44×44 满格显示——应用图标本身已是圆角方块，套框看着像被裁掉了一圈；没图标时是 26pt 的 `app.fill`、白色 32% 不透明。
- **画面摆进一层看不见的固定窗口**（`SessionController.swift`）：画面容器改成一块看不见的矩形，画面永远铺满它（等比、多出来的裁到窗口外，四角给一档轻微圆角），尺寸只由 `windowRect()` 决定。以前画面直接摆在根视图上、尺寸靠「按视频比例放进可用区」算，被控端分辨率一动、安全区一晚到、Dock 一显隐，那块矩形就跟着抖，看到的是「突然缩一圈 / 位置乱跳」。
- **可用区四周对称地让**（同上）：只按一件事算——上边让开安全区、下边让开安全区 + Dock（竖屏）、左右让开安全区（横屏右侧再让 Dock）。以前竖屏是拿横屏矩形转 90° 反推（顶部扣两倍安全区），横屏扣上下安全区，两套算法算出的上下留白不一样，画面偏上、上方窄下方宽。
- **键盘弹起不再缩画面**（同上）：可用区不再减 `keyboardHeight`，画面不变形、不缩小，只按「输入焦点」往上推（用最近一次落在画面上的点判断输入框在哪，太久以前的点击不作数），必要时顶部移出屏幕。以前可用区变矮 → 等比缩放比率跟着变 → 一开键盘整幅画面缩一圈，远程桌面那种「字突然变小」就是这一行。
- **画面周围的环境底色**（`ios/Qhand/Controller/VideoDecoder.swift`、`SessionController.swift`）：解码侧每帧顺手取一次画面平均色（`CIAreaAverage` 缩到 1×1，`CIContext` 不开色彩管理，0.5 秒最多一次，画面一变环境色就狂跳会更难看），会话页拿它压暗后铺成上下渐变，垫在状态栏那一条与 Dock 背后——以前那是画布的死黑，现在玻璃自然就「取到画面的颜色」。
- **悬浮菜单回到完整快捷键清单**（`ios/Qhand/Session/OrbToolbar.swift`）：Dock 改放功能键之后，菜单里那段只显示「我加的几颗」，聚光灯、任务管理器这类就再也点不到了，现在恢复 `DockPalette` 整份清单。
- **被控端应用清单改为只报 Dock 上的应用**（`client/src-tauri/src/host/apps.rs`）：`list()` 优先取 `dock_apps()`——读 `com.apple.dock` 的 `persistent-apps`，每项的 `_CFURLString` 就是 `.app` 的位置，跳过非 `file-tile`、路径已不存在、不是 `.app` 的项；`file_url_to_path()` 负责 `file://` 前缀、百分号解码与去尾部 `/`。控制端资源库就那么大，把整台机器上几百个应用都倒过去翻起来比在手机上还费劲，用户自己摆进 Dock 的才是天天要点的那几个；Dock 读不到（非 macOS、plist 没权限、Dock 是空的）才退回扫 `/Applications`、`/System/Applications` 与 `~/Applications`。用 `/usr/bin/defaults` 读而不是自己解 plist：读的是当前登录用户的 Dock，域、缓存与二进制格式都由它处理。

- **iOS 打包脚本不再强求广播扩展**（`ios/scripts/build-ipa.sh`）：`codesign` 那一行原来无条件签 `Qhand.app/PlugIns/QhandBroadcast.appex`，可自签那版 `project.yml` 已经把这个扩展去掉了（免费账号拿不到 App Group），于是整个 iOS job 在 `BUILD SUCCEEDED` 之后挂在 `No such file or directory`。现在只在扩展确实被打出来时才签。

### 说明

- Android `versionCode` 按 rc 序号算出 **1000202**（1×1000000 + 0×10000 + 2×100 + 2），比 1.0.2-rc.1 的 1000201 大，可直接覆盖升级。
- 该 tag 含 `-rc`，`release.yml` 按预发布处理：`prerelease=true`，Release 不标 latest。
- 本机门禁：`tsc --noEmit` 通过、前端 189 个测试全过、`check-native-materials.mjs --strict` 与 `check-design.mjs --strict` 均 error 0，`cargo check --release --offline`（`client/src-tauri`）通过（仅 `glass.rs:1259` 一个既有的 unnecessary unsafe 警告）。前端门禁仍用官方 Node v22.12.0 跑，Marvis 内置 Node 加载 `rolldown` 原生模块会因 Team ID 不一致报错，与代码无关。
- iOS 侧以 Debug 真机构建验证（`Qhand.app` 产物时间晚于全部改动文件），本机无 Android SDK，Android 与各端打包仍由 CI 完成。
- 应用资源库的口径变了：桌面被控端的清单现在只列 Dock 上的应用，想让它出现在控制端资源库里，先把它拖进 Mac 的 Dock。

## v1.0.2-rc.1 — 2026-12-29

1.0.1 之后的第一个预发布版：控制端多了应用资源库（远程机器装了哪些应用、长什么样、点一下就在那边打开），macOS 被控端的虚拟屏改为按控制端的尺寸来建、把窗口搬上去铺满、会话结束后放回原位，重连时那一下画面拉升没有了；iOS 连接页改版，修掉断开后会话页退不出去的问题，品牌色换成新图标的橙色。

### 变更

- **应用资源库：协议**（`crates/qhand-proto/src/session.rs`）：新增 `AppEntry { id, name, path }`；`ControllerMsg::Apps`（`#[n(18)]`）要清单、`ControllerMsg::LaunchApp`（`#[n(19)]`）让被控端打开、`ControllerMsg::AppIcon`（`#[n(20)]`）单独取某个图标，均走 Control 通道；`HostMsg::Apps`（`#[n(31)]`）走 Control 回清单，`HostMsg::AppIcon { id, png }`（`#[n(32)]`）走 Bulk 回图——清单会随会话反复发送，图标是一锤子的大块数据，分两条通道才不会被大图卡住。链路层补齐 `Request::Apps` / `LaunchApp` / `AppIcon`、`Command::Apps` / `LaunchApp` / `AppIcon` 与 `SessionEvent::Apps` / `AppIcon`（PNG 走 base64，同壁纸的做法）；手机被控端不展示应用资源库，收到这三条请求直接忽略。
- **被控端应用清单与图标（macOS）**（`client/src-tauri/src/host/apps.rs`）：扫 `/Applications`、`/System/Applications` 与 `~/Applications`（向下 3 层、最多 600 个，按名排序去重），名字取 `.app` 的文件名——`Info.plist` 里的 `CFBundleName` 常是缩写，文件名反倒认得出来；认应用的键优先 `CFBundleIdentifier`，取不到退回路径；打开交给 `/usr/bin/open`，已在运行的应用切前台，不会起第二份。图标走 `NSWorkspace` 找应用再取图，出 128×128 PNG，超过 256 KB 或取不到就回 `None`（控制端用名字首字母顶着），`ICONS` 是 128 条上限的 LRU 缓存。
- **控制端应用页**（`client/src/components/AppsPanel.tsx`、`client/src/lib/session.ts`）：会话菜单「键盘与输入」之后新增「应用资源库」，右侧显示已读到的应用数量，只对桌面被控端显示（手机与电视没有应用清单可报）。页内带搜索框与重新读取；图标按需去要：`IntersectionObserver`（`rootMargin: 160px`）只给滚到眼前的行排队，最多 4 个并发、12 秒拿不到就放弃，重连和 `dispose()` 都会清掉队列与计时器。清单只在打开时和按刷新时各要一次，会话期间新装的应用刷新就能看到。
- **虚拟屏按控制端的尺寸来建**（`client/src-tauri/src/host/virtual_display/`）：`ControllerMsg::Viewport` 增加可选的 `SafeArea`（`#[cbor(default)]`，老控制端与老被控端照旧可用）——控制端报的是它**真正能画**的矩形（iOS 与安卓已扣掉状态栏、home 指示条与圆角，网页端是画布框），所以安全区通常是空的；窗口布局的可用区域改成四边（左/上/右/下），取本机让出的（菜单栏、程序坞）与控制端报的较大者。修掉两个中途换尺寸才暴露的问题：填充标记此前置上就不再清，尺寸原位变化后不再重新铺；第二次填充又把已经铺好的位置记成「窗口原来在哪」，还原时窗口会停在一半。
- **窗口搬到虚拟屏并铺满**（`client/src-tauri/src/host/layout.rs`、`host/macos.rs`）：按控制端尺寸建出来的屏，窗口不跟过去就还是散在桌面一角，控制端看到的大半是桌面底图。现在建屏稳定后（出生、拿到主屏位置、再静置一会儿——系统还在配置时就搬会被顶回来）把每个窗口移到铺满，会话结束放回原位；只动本来就在这块屏上的窗口，不把别的屏的窗口拉过来。每次移动都读回实际矩形核对：露到屏外的记 `overflows`、系统没收下的记 `refused`、被顶回来的记 `off-target`，不再把「搬到目标矩形」当成铺满。窗口按 id 而非元素句柄记录，每次重新查找——会话期间应用会退出、窗口会重建。搬窗口与还原各跑在独立线程，一个卡死的应用不会拖住监视循环。
- **重连不再拉伸**（`client/src-tauri/src/host/capture/mod.rs`、`host/virtual_display/mod.rs`）：此前会话一上来就按这块屏**旧的**模式打开采集，等虚拟屏热切完再重开一次，中间那一帧是「按旧尺寸采、按新尺寸摆」，重连时约 0.36 秒的画面拉升就是它。新增 `wanted_pixels()` 只读控制端要的尺寸、不推进「等尺寸稳定」的状态；打开采集前先比这块屏现在的像素，还没换过去就每 40 ms 看一眼、最多等 2 秒再照旧打开（等超时只记 warn，不阻塞会话），只对本进程建的虚拟屏生效，采本机屏时不等。
- **iOS 连接页**（`ios/Qhand/UI/ConnectView.swift`）：连接详情只留地址与延迟（打开时自动测一次，测不到显示破折号），去掉测量按钮与证书指纹；附近设备改成一台设备一张卡；修掉「添加设备后进不去会话」——表单交接的连接意图与收起动画抢跑，会话页被呈现在正在消失的表单上随后一起被拆掉，同时重置会话同步状态，避免过期的 `showingSession` 吞掉下一次会话；配对表单走同一条延迟连接路径。
- **iOS 断开后卡在会话页**（`ios/Qhand/Session/SessionController.swift`）：会话页是 `.fullScreen` 呈现，盖住根视图期间系统会把根视图移出窗口（`root.view.window == nil`），而 `SessionPresenter.apply` 恰好在入口检查这一点，于是「把会话页收回去」的分支永远走不到——断开后停在「会话已结束」，关闭按钮无效，只能划掉应用。现在从 scene 取根视图，不再要求它还在屏上，窗口检查挪进真正需要它的呈现路径。
- **iOS 品牌色**（`ios/Qhand/UI/Theme.swift`）：`c1/c2/c3`、`accent`、`accentText` 与首页品牌/焦点色改为新图标橙环的取色，`AccentColor` 同步为 `#F7A855`；警示色挪到琥珀，跟品牌色区分开。
- **iOS 自签安装**（`ios/project.yml`）：去掉 `application-groups` 授权与 `QhandBroadcast` 扩展，改用个人团队的自动签名并内置默认服务器与指纹——自签安装拿不到 App Group，带上只会让装机失败；分享页在确实存在 App Group 时才给广播按钮，否则说明为什么没有。

### 说明

- Android `versionCode` 按 rc 序号算出 **1000201**（1×1000000 + 0×10000 + 2×100 + 1），比 1.0.1 的 1000199 大，可直接覆盖升级。
- 该 tag 含 `-rc`，`release.yml` 按预发布处理：`prerelease=true`，Release 不标 latest。
- 本机门禁：`tsc --noEmit` 通过、前端 189 个测试全过、`check-native-materials.mjs --strict` 与 `check-design.mjs --strict` 均 exit 0、`cargo check --release --offline`（`client/src-tauri`）通过。前端测试须用官方 Node v22.12.0 跑，Marvis 内置 Node 加载 `rolldown` 原生模块会因 Team ID 不一致报错，与代码无关。
- 应用资源库只对桌面被控端开放：手机被控端收到请求即忽略，电视端与手机端界面不显示该入口。

## v1.0.1 — 2026-12-28

1.0.1 的第一个正式版，集成 rc.1 → rc.9 的全部修正。相对 rc.9 只动 Windows 安装包自身：安装程序与卸载程序的图标此前一直是 Tauri 的内置青绿图，装好后也不会自己刷新图标缓存，用户得手工删缓存才看得到新图标。

### 变更

- **安装程序与卸载程序图标**（`client/src-tauri/tauri.conf.json` 的 `bundle.windows.nsis`）：新增 `installerIcon` 与 `uninstallerIcon`，均指向 `icons/icon.ico`。此前两项未配置，`bundle.icon` 里的 `icon.ico` 只管主程序 `qhand.exe` 的资源，`setup.exe` 与 `uninstall.exe` 吃的是 Tauri 内置的默认图标——把 rc.9 的安装包解开逐档取 `RT_GROUP_ICON` 实测，主程序 7 档尺寸色相中位 31.1°（新橙环），安装程序与卸载程序只有 16/32/48 三档、色相中位落在 180–196°（青绿）。
- **安装后自动刷新图标缓存**（`client/src-tauri/windows/hooks.nsh`）：`NSIS_HOOK_POSTINSTALL` 末尾新增 `QhandRefreshIconCache`，复制完文件、装好服务之后发 `SHChangeNotify(SHCNE_UPDATEDIR, SHCNF_PATHW, $INSTDIR)` 通知安装目录，再发 `SHChangeNotify(SHCNE_ASSOCCHANGED)` 让 Explorer 清空并重建整个图标缓存，最后用 `ie4uinit.exe -ClearIconCache` 与 `-show` 兜底。Windows 的图标缓存按尺寸分档存在 `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db`，覆盖安装时 `qhand.exe` 换了图标资源但 Explorer 收不到通知就继续用旧的，才会出现「大图标是新图、小图标还是老图」；这些 .db 在 Explorer 运行时是锁着的，安装器里删不掉，所以不停 Explorer、也不删文件，靠广播让它自己重建。

### 说明

- Android `versionCode` 按正式版后缀 99 算出 **1000199**（1×1000000 + 0×10000 + 1×100 + 99），比 rc.9 的 1000109 大，可直接覆盖升级。
- 该 tag 不含 `-rc`，`release.yml` 按正式版处理：`prerelease=false`，Release 标记为 latest。
- 此前已刷过缓存的机器不需要再操作；从 rc.9 及更早版本覆盖安装的机器，装完图标即为新图。
- `Assets.car` 仍由 CI 的 `.github/scripts/make-mac-icon.sh` 编译（本机只有 CommandLineTools，`xcrun --find actool` 不可用）。

## v1.0.1-rc.9 — 2026-12-28

按苹果官方图标规范修正 iOS 与 macOS 图标的三类外观，并补齐 macOS 分层图标的色调（Tinted）标注。上一版三张主图的默认图带 alpha 通道、深色图自带不透明底、色调图主体半透明，均不符合 Xcode 图标准则。

### 变更

- **iOS 默认图标**（`AppIcon.appiconset/AppIcon.png`）：合成到 `#FDFDFE` 后导出为无 alpha 通道的 RGB PNG（`sips hasAlpha: no`）。官方要求默认图标完全不透明且不带 alpha 通道，否则上传 App Store 会以 ITMS-90717「Invalid App Store Icon — can't be transparent nor contain an alpha channel」拒审。圆角区域填入的底色与图内底色一致，系统再自行套用 squircle 遮罩，观感与上一版一致。
- **iOS 深色图标**（`AppIcon-Dark.png`）：改为透明背景，只保留前景主体，让系统深色底板透出——这是官方对 dark 外观的要求，上一版在透明圆角之外还画了一块 `#151518` 实色板，属于把系统该负责的背景画进了图里。
- **iOS 色调图标**（`AppIcon-Tinted.png`）：导出为灰度图（ColorSync 空间 `Gray`，`LA` 两通道），系统按亮度映射用户选定的色调。上一版虽是白＋alpha 的伪灰度，但主体 alpha 破碎，着色后图形斑驳。
- **反预乘抠图残留修正**：母版反预乘后主体 alpha 只有 0.85~0.99，四张图里 28.9% 的像素落在 128–254 区间。现在把 alpha≥128 抬到 255（保留 8 以下归零、其余作边缘抗锯齿），主体真正不透明：浅底不再发淡，深底不再留半透明斑驳。同时把不透明区颜色向抗锯齿边缘传播，消除边缘因反预乘放大的暗描边——这一步是深色外观边缘干净的成因。
- **macOS 分层图标**（`client/src-tauri/AppIcon.icon/icon.json`）：顶层 `fill` 改为 `fill-specializations`，`bg` 层同步补 `tinted` 项（`srgb:0.14902,0.14902,0.15294`），`glyph.png` 换成不透明主体。此前只有 default 与 dark 两组取值，系统拿不到色调外观的背景，只能自行推导。
- **Android 同步**（`mipmap-*/ic_launcher_foreground.png`、`drawable-*/tv_banner.png`）：`android/scripts/gen_icons.py` 以新的 `glyph.png` 为输入重跑，自适应图标前景与电视端横幅一并去掉半透明残留，跨端观感一致。
- **上一版遗留的三处改动一并入库**：`client/public/logo.png`（控制台 logo 换新图）、`web/src/login.rs`（登录页内联 logo 的 data URI 同步）、`android/app/src/main/res/drawable/ic_stat_qhand.xml`（通知小图标）。

### 说明

- 本机只有 CommandLineTools，`xcrun --find actool` 不可用，`Assets.car` 仍由 CI 的 `.github/scripts/make-mac-icon.sh` 编译；`icon.json` 的改动要等这次出包才算真正验证，`actool` 会校验 `fill-specializations` 的取值。
- 默认图主体占比 80.0%×79.3%，与上一版一致；dark、tinted 与 `glyph.png` 三者主体完全同源（同一母版、同一比例、同一居中方式），差别只在背景与色板。

## v1.0.1-rc.8 — 2026-12-28

全平台图标换成新画的橙黄断裂环。母版是一张 2048×2048 的透明 PNG，主体占画布约 68%，反预乘抠出主体后按各端既有的 C 档比例居中合成，浅底沿用原来的 squircle 遮罩与 `#FDFDFE`，深色底桌面走 `#000`、iOS 走 `#151518`。这一版只动图，运行时逻辑与上一版一致。

### 变更

- **桌面主图标**（`assets/icon.png`、`assets/icon-dark.png`）：主体在画布中占 80.0%×79.2%，与替换前的 80.0%×78.9% 基本对齐，视觉重量不变。`client/src-tauri/AppIcon.icon/Assets/glyph.png` 同步换成新主体，占 80.0%。
- **图标全套重出**（`client/src-tauri/icons/`，20 个文件）：本机 `@tauri-apps/cli` 的原生模块缺失，`npx tauri icon` 直接报 `MODULE_NOT_FOUND`，因此按 `tauri icon` 的同一规格自行生成——16 档 PNG、7 档尺寸的 ICO、完整 sizeset 的 ICNS，另外把 Windows 与 macOS 托盘图一并换掉。`tauri.conf.json` 里引用的 `32x32.png`、`128x128.png`、`128x128@2x.png`、`icon.icns`、`icon.ico` 全部在内，`tray.rs` 硬编码的 `tray.png`、`tray-mac.png` 也已就位。
- **iOS**（`ios/Qhand/Assets.xcassets/`）：`AppIcon`、`AppIcon-Dark`、`AppIcon-Tinted` 三张主图按 80.0%×79.2% 重出，`Logo.imageset/Logo.png` 保持 180×180、图案占 96.1%，启动页与关于页的观感跟主图标一致。
- **Android**（`android/app/src/main/res/`，13 个文件）：`android/scripts/gen_icons.py` 按 `FOREGROUND_RATIO=0.68` 重出五档 `ic_launcher_foreground.png` 与五档 `ic_launcher.png`，前景落在 66/108 安全区内；`drawable-nodpi/ic_logo.png` 与两档 `tv_banner.png`（320×180、640×360）同步更新，电视端启动器上的横幅也换了新图。
- **矢量源**（`assets/icon.svg`、`client/public/icon.svg`）：内嵌的 base64 PNG 与新的母版一致，Web 控制台 favicon 不再停留在旧图案上。

### 说明

- macOS 分层图标 `Assets.car` 需要 Xcode 26+ 的 `actool` 编译，本机只有 CommandLineTools（`xcrun --find actool` 失败），无法本地生成；`AppIcon.icon/Assets/glyph.png` 已经换好，CI 在出包时由 `.github/scripts/make-mac-icon.sh` 自动重编，产物落在 `client/src-tauri/mac-icon/Assets.car`。
- Android `versionCode` 随 rc 序号递增到 **1000108**（1×1000000 + 0×10000 + 1×100 + 8）。

## v1.0.1-rc.7 — 2026-12-27

桌面端控制台那条链路不再跟着窗口一起生灭：开窗之前就先连上，关窗之后还留十分钟，于是「我的设备」上的在线状态点在打开控制台的那一刻就是对的，不用再干等十几秒；电视端在收不到对方广播时可以手动输入局域网地址直连，悬浮菜单上的点击也不会再穿透到下面的画面。

### 变更

- **控制端链路常驻化**（`client/src-tauri/src/live.rs`，新增 199 行）：以前这条链路是控制台窗口的私有物——`console.rs:66` 要等第一次取 `console_url` 才 bind 监听，窗口一关 `crates/qhand-link/src/controller/mod.rs` 的 `impl Drop` 直接 `task.abort()`，下次开窗得从头连服务器、再问一遍在线状态（实测窗口 + WebKit 固定开销约 0.6 秒，冷 DNS 下首屏 `connected` 落在 2 秒之后）。现在链路跟着 App 进程走：`Live` 持有 `Arc<ControllerService>`，`open_console` 并行预热，窗口连上来时只是观察者；关窗后链路再留 `KEEP = 10 分钟`，这段时间里重开是现成的，一直没人用就回收，免得托盘里只剩个图标还一直连着中转服务器。
- **在线状态从轮询改成订阅**：`qhand-link/src/controller/mod.rs` 新增 `watch_presence` / `unwatch_presence` / `set_presence`（+134/-24），盯着的那几台由服务器推上线、下线；`crates/qhand-link/src/console.rs` 的 `Call::WatchPresence` / `Call::UnwatchPresence` 与 `Out::Presence` 对应（+208/-46），`client/src-tauri/src/console.rs` 把推送接到前端（+17/-6）。桌面端删掉 `PRESENCE_EVERY_MS = 12_000` 的轮询，`ConnectView.tsx` 的 `usePresence` 改为订阅，回答是服务最近知道的那一份——窗口刚打开、链路早就连着的时候，状态点在第一次渲染就是准的。
- **状态点三态**：`Record<string, boolean | null>`——`null` 表示还没确认，界面上不摆点；服务器连不上同样留白。「问不到」不再被渲染成「对方关机了」。`api.ts` 增加 `watchPresence` / `unwatchPresence` / `onPresence`，`styles.css` 与 `zh.ts` / `en.ts` 补对应样式与文案。
- **电视端手动输入局域网地址**：`LanAddr.kt` 新增（68 行，`parse`、`DEFAULT_PORT = 60000`、`MAX_LENGTH = 48`），`TvActivity.kt` 的控制码弹窗加 `AddMode { CODE, ADDR }` 双模式（+216/-33）：`tv_use_addr` / `tv_use_code` 切换、`typeAddr` 与 `type` 按模式分流、`.` 与 `:` 直接按、`connectAddr` 走直连；发现层一个设备都收不到时，「附近」页补上手动入口，失败按 `lanProblem()` 说清是地址不合法还是连不上；`strings.xml` 与 `values-zh/strings.xml` 各加 6 条文案。
- **电视端悬浮菜单点击不再穿透**：`RemoteView.kt`（+48/-5）与 `TvSession.kt`（+9/-3）修正菜单层的点击归属，点菜单不再落到下面的画面上。
- **中转服务器无需更新**：`server/src/broker/registry.rs`、`crates/qhand-mobile`、`ios/native` 本轮均未改动，移动端（iOS / Android 的控制端链路在进程启动时就建好）本来不受这个问题影响。

### 说明

- versionCode 1000107（1.0.1-rc.7）比 rc.6 的 1000106 大，可直接覆盖升级。
- 常驻链路靠 `Live::key` 比对身份：`config.toml` 里的控制台密钥若没写成磁盘，每次开窗会重建身份退回冷启动；`switch_services` 的重读路径在保存失败时可能重复写入密钥（上限 32 把），属遗留风险，本次未改。
- 本次未做真机端到端复测，先按构建产物验证首屏状态点与实际连接耗时。

## v1.0.1-rc.6 — 2026-12-27

局域网「附近」不再把本机自己列成"另一台设备"（Windows 机器级安装时最明显：被控端跑在 SYSTEM 服务里，界面进程解不开它的私钥，于是认不出自家广播），打开控制台首屏的在线状态点也不再空等十几秒；iOS「我的设备」卡片的状态点与 ⋯ 菜单换到和桌面端一致的位置。

### 变更

- **本机身份的公钥单独存一份明文**（`[host] pubkey`）：私钥仍是加密保存；同一台机器上解不开私钥的那个进程（Windows 服务模式下的界面）靠这份明文认出本机被控端的指纹。`config.rs` 新增 `HostSecurity::public`、`save_host_key` 一并写 `pubkey`、新增 `save_host_public`；`host/gate.rs` 遇到只有私钥的老配置时补写一份，私钥不动。
- **发现层按网卡地址滤掉本机的广播**：`crates/qhand-link/src/discover/mod.rs` 新增 `Inner::is_local` 与 `machine_ips()`（V4+V6、跳过回环与链路本地，结果缓存 30 秒以跟上插拔网卡），邻居上行和广播两条路径都滤；`client/src-tauri/src/lan.rs` 优先用明文公钥作本机身份，解不开私钥时不再退化成临时指纹。
- **「附近」列表不再摆出本机自己的存档**：`client/src/components/ConnectView.tsx` 的 `LanPanel` 取 `api.lan.me()`，`offline` 一并滤掉指纹或地址对上本机的条目，以前自连成功过的记录不会再把本机摆回来。
- **控制台首屏在线状态不再空等**：`client/src/lib/console.ts` 的 `look` 先 `waitOpen`（最多 5 秒）等 WS 握手完成再问；`usePresence` 在服务器连上的那一刻补问一次，状态点在打开控制台时就亮，不必等下一轮十几秒的轮询。
- **iOS「我的设备」卡片与桌面端对齐**：`ios/Qhand/UI/ConnectView.swift` 在线状态从名称行最右端移到封面左上角（半透明胶囊 + 圆点 + 白字），⋯ 菜单从封面右上角移到卡下名称行右端；`TileCaption` 改为带尾随插槽的泛型（设备卡传 `Menu`，局域网会话卡传 `EmptyView()`）。

### 说明

- versionCode 1000106（1.0.1-rc.6）比 rc.5 的 1000105 大，可直接覆盖升级。
- `[host] pubkey` 不保密：发现层广播出去的就是这把公钥；私钥未改存储方式，删掉 `key` 才会换身份。
- 电视端「附近」列表的自连问题同源，本次一并覆盖（被控端与界面同机不同账户的场景）。

## v1.0.1-rc.5 — 2026-12-26

全平台图标统一放大一圈：同样的画布上图形占比更高，Dock、桌面、任务栏、手机桌面与电视横屏入口都更容易辨认。图形内容与配色未变，只调放大比例。

### 变更

- **方形主图组 62% → 80%**：`assets/icon.png`、`client/src-tauri/icons/icon.png`、`icon.ico`、`icon.icns`、`Square*Logo`、`StoreLogo`、`128x128.png`、`32x32.png`、`64x64.png`、`128x128@2x.png` 同步放大，四角留白相应收窄。
- **macOS 分层图标 glyph 62% → 79.8%**：`AppIcon.icon/Assets/glyph.png` 随主图同步，浅色/深色外观保持一致观感。
- **Android 自适应前景层 61.1%×60.2% → 71.5%×71.1%**：`mipmap-*/ic_launcher_foreground.png` 各密度同步。前景可见区上限是 72/108，再放大就会被系统圆形遮罩切边，71.5% 已取到安全上限。
- **iOS 图标 84.4% → 96.1%**：`Assets.xcassets/Logo.imageset/Logo.png`；AppIcon 浅色/深色 1024 本就满版，保持 100%。
- **网页控制台 logo 84.4%×83.2% → 95.7%×94.5%**：`client/public/logo.png`，登录页与控制台顶栏同步。
- **菜单栏图标**：`tray.png` 87.5%×84.4% → 93.8%×90.6%，`tray-mac.png` 77.8%×77.8% → 94.4%×91.7%，在细长菜单栏里更醒目。
- **电视横幅标志占高 53% → 72%**：`drawable-xhdpi/tv_banner.png`、`drawable-xxhdpi/tv_banner.png` 重做，底色改为米白 `#F7F5EE`、文字用深色墨黑，横屏入口的图形不再显得偏小。
- **Android 通知小图标** `drawable/ic_stat_qhand.xml` 92% → 96%，状态栏小图更实。
- **内嵌位图同步**：`assets/icon.svg`、`client/public/icon.svg` 里的内嵌位图与 `assets/icon.png` 逐像素一致，避免矢量包装里藏着旧图。
- **`android/scripts/gen_icons.py` 重写为 Qhand 版**：弃用 Airhand 遗留的紫蓝渐变底与白色信号波，改为 Qhand glyph + 米白纸底，`FOREGROUND_RATIO=0.68`、`PAPER=#F7F5EE`，重跑结果幂等。

### 说明

- versionCode 1000105（1.0.1-rc.5 按 主×1000000 + 次×10000 + 修订×100 + rc 序号 算出），比 rc.4 的 1000104 大，可直接覆盖升级。
- 图形本身未改，无需重新授权；macOS 的 TCC 授权绑定证书身份，不受图标变化影响。

## v1.0.1-rc.4 — 2026-12-26

电视端外接键盘的 Esc 真正修好了：按 Esc 不再是安卓返回（不再弹「是否断开」），键盘的 Esc 直接送到对方电脑。

### 修复

- **rc.3 的判据还不够**：电视盒子会把外接键盘的 Esc 改写成「返回」再重新派发一遍，重发的事件里认不出原始设备（`KeyEvent.device` 为空或被标成虚拟设备），凡是基于 `event.device` 的键盘判断都会把键盘当成遥控器，Esc 于是落到本机返回键、弹出「是否断开」。
- **`KeyboardDevices.anyExternalKeyboard()`**：按键本身认不出设备时，退一步看机器上现在有没有插着能当键盘用的物理设备（遥控器、红外、手柄、摄像头不算）。电视上插着键盘，返回形的 Esc 就按键盘的 Esc 处理，发给对方；没插键盘时遥控器返回照常退出会话。

### 变更

- **按键路由日志落盘**：`SessionActivity.logKey` 除了 `Log.i`，同时追加到应用外部目录 `Android/data/app.qhand.android/files/qhand-key.log`（超过 128 KB 自动重开）。电视上 `/dev/log` 与 logcat 节点常常不存在，出问题时 `adb shell cat` 这个文件就能拿到现场：keyCode、设备名、是否虚拟、键盘类型、是否插着键盘、会话是否 Live、画面可否操作、有没有浮层、走了哪条路由。

### 说明

- Android versionCode 依版本号自动递增；已装 rc 版本的设备不会自动升级到同版本新资产，需手动覆盖安装。
- 现场复现与验证：对电视 `/dev/input/event5`（2.4G 键鼠）注入 ESC 稳定复现「是否断开」弹框；注入按键 158（返回）则不弹——同一把键盘两种键码表现不同，正是判定链路依赖设备信息所致。

## v1.0.1-rc.3 — 2026-12-26

电视端外接键盘的识别修好了：Esc 不再变成安卓返回（「是否断开」弹框），键盘按键不再落回本机弹菜单。

### 修复

- **键盘类型判据混用了两套常量**：`KeyEvent.device.keyboardType` 给的是 `InputDevice.KEYBOARD_TYPE_*`（NONE 0 / NON_ALPHABETIC 1 / ALPHABETIC 2），代码却拿 `Configuration.KEYBOARD_*`（NOKEYS 0 / QWERTY 1 / 12KEY 2）去比。一把 2.4G 键鼠（键盘类型 ALPHABETIC，值 2）因此被当成 12 键遥控器：电视上 Esc / 返回被判定「不是键盘发的」，落到本机返回键就成了「是否断开」弹框；其余按键也因 `keyboardsOnly` 被挡在 `RemoteView.hardwareKey` 外，落回 Compose 弹本机菜单。
- **新增 `KeyboardDevices`**：ALPHABETIC 直接认键盘，其余按设备名兜底——带 IR / KEYPAD / REMOTE / GAMEPAD 等字样的一律不算键盘，剩下的必须名字里真带 keyboard 才算（遥控器的返回照常退出会话）。
- **Esc 路由与硬件键转发统一用同一判据**：`SessionActivity.dispatchKeyEvent` 的 Esc 分支与 `RemoteView.hardwareKey` 的 `keyboardsOnly` 判断不再各写一套。

### 说明

- Android versionCode 依版本号自动递增；已装 rc 版本的设备不会自动升级到同版本新资产，需手动覆盖安装。
- 现场判定依据：`adb shell dumpsys input` 里 `Telink Xiaomi Wireless Keyboard and Mouse Combo 2` 的 `KeyboardType` 为 2（ALPHABETIC）。

## v1.0.1-rc.2 — 2026-12-26

电视端连上就按电视的屏适配，不用再手点一次「适配当前画面」；键盘 Esc 的路由带上现场日志。

### 变更

- **电视端自适应分辨率连上就生效**：会话进 Live 时补报一次 `adaptive`（`RemoteSession` 的 `pushAdaptive`）。之前只在设置变化后补发，首连那条握手里又没有它，被控端就把这个控制端当成「不跟窗口走」，报上去的尺寸白报，只能靠用户手点一次「适配当前画面」才建屏。
- **电视端画面区尺寸上报**：`TvSession` 的画面视图接上 `setViewportPx`，报给被控端的是量出来的画面区像素，不再是首连时整屏扣系统栏的近似值（手机端一直有这一下，电视端没有）。
- **Esc / 返回键路由日志**：`SessionActivity.dispatchKeyEvent` 对电视上的 Esc / 返回打一条 `qhand` 日志（是否 Live、画面可否操作、有没有浮层、键盘类型与设备），排查「按 Esc 变成了安卓返回」时一次定位。

### 说明

- Android versionCode 依版本号自动递增；已装 rc 版本的设备不会自动升级到同版本新资产，需手动覆盖安装。
- 电视端取现场日志：`adb logcat -s qhand`，按 Esc 前后各看一行。

## v1.0.0 — 2026-12-26

1.0.0 正式版。相较上一小节（rc.8）新增两处修复：移动端在线状态问得出来了，iOS 设备卡副行不再跟着状态染绿。

### 变更

- **移动端在线状态**：`crates/qhand-mobile` 补上 `look` 命令的解析与回包（`ctl.rs`），「我的设备」不再因为问不出状态而整片显示「未知」。
- **iOS 副行不再跟随状态染色**：设备名下面那行（控制码 · 系统 · 上次连接）固定用次级文字色；在线与否只由名称右侧的 `PresenceTag`（绿点 + 绿字）表达，不重复上色两边。

### 说明

- Android versionCode 依版本号自动递增；已装 rc 版本的设备不会自动升级到正式版同名资产，需手动覆盖安装。
- 1.0.0 之后的小改从 `1.0.1-rc.1` 起算，不再往 1.0.0 上追加 rc。

## v1.0.0-rc.8 — 2026-12-26

「我的设备」交给用户自己排，安卓各个版本各有一张封面，macOS 26 换上分层图标。

### 变更

- **iOS 设备顺序不再自动重排**：存档数组顺序即显示顺序，去掉按 `lastConnected` 的排序（`init`、`save`、连接成功三处）；连接成功改为原地改字段，格子不再因为「刚连过这台」跳到末尾。支持长按拖动排序，拖动时悬停格描边提示落点；卡片菜单从长按挪到右上角「⋯」，长按让给拖动。移除后撤销插回原本那一格。
- **在线状态补问**：从远程画面回主页、App 回前台、中转服务器刚连上各补问一轮，不必干等 12 秒一拍；问不出结果时标记「未知」，不冒充不在线。
- **安卓封面按系统版本选图**：从系统串解析版本号，安卓 12 / 13 / 14 / 15 各取一张自绘矢量壁纸（15 及以后归 15），12 以前或报不上版本走原渐变；回落顺序为真壁纸 → 会话画面 → 版本图 → 渐变。
- **macOS 26 分层图标**：新增 `AppIcon.icon`（背景 + 图形两层）与 `make-mac-icon.sh`，深色外观下不再是一块实心图标；不支持分层的老系统仍用原来的 icns。
- **过场方块底色**：`#16161c` 带 6 点蓝色偏移、压在深色遮罩上显紫，改为从品牌金推出的 `#191611`（相对亮度几乎不变），描边往品牌金偏一档。

### 说明

- Android versionCode 依版本号自动递增，本次 rc 序号 +1；已装旧 rc 的设备不会自动升级到同版本新资产，需手动覆盖安装。

## v1.0.0-rc.7 — 2026-12-26

「我的设备」卡片上的在线 / 不在线从副行文字挪到设备名最右端，一眼能扫到；iOS 与安卓同一处、同一套口径。

### 变更

- **在线状态挪到设备名右端**：iOS 的 `TileCaption` 名称行改成「名字 + 弹簧 + 标记」，安卓 `DeviceCard` 名称行改成 `Row`、名字 `weight(1f)` 占满剩余宽度，名字太长照旧截尾，标记用 `fixedSize` / 不被挤变形。
- **标记形态统一**：一颗 6pt 圆点 + 「在线 / 不在线」小字，在线取品牌绿（iOS `Home.good`、安卓 `Home.nearGreen`），不在线退成六成白 / 次要色，压在封面上也读得清。
- **副行不再重复状态**：控制码 · 系统 · 上次连接时间照旧，状态只留在名称右端一处。
- **读屏跟上位置变化**：iOS 卡片 `accessibilityLabel` 把状态补在名字之后（念作「名字、在线、控制码…」），标记本身 `accessibilityHidden`；安卓卡片没有合并语义，标记文字直接可读。

## v1.0.0-rc.6 — 2026-12-26

全平台换上重新绘制的应用图标：一枚浅色、一枚深色，图形是金黄发光的断裂圆环，全端都不带任何「AI 生成」水印。

### 变更

- **桌面 / 移动 / 电视图标统一换新**：`assets/icon.png`、`assets/icon-dark.png` 与 `assets/icon.svg` 重出，再按各端规范分发——macOS `icon.icns`、`128x128.png`、`128x128@2x.png`、`32x32.png`、`64x64.png`、Windows 商店图 10 张、Android `mipmap-*` 各密度 `ic_launcher.png` 与自适应前景 `ic_launcher_foreground.png`、iOS `AppIcon.png` 与深色外观变体 `AppIcon-Dark.png`、`Logo.imageset`。
- **Windows dock 栏（任务栏）图标用深色图去背景**：`icons/icon.ico` 七帧全部由深色图标抠出透明前景重排，四角 alpha 为 0，任务栏上是没有底板的彩环，不再顶着浅色方块。
- **macOS 菜单栏图标用深色图去背景画成模板图**：`icons/tray-mac.png` 为 36×36、按 18pt 渲染的纯黑 + alpha 模板图（RGB 全 0，alpha 软化阈值 0.30/0.70），系统随菜单栏明暗自动反色，无底板。
- **「关于」与「控制台」选项卡前的 Logo 换新**：`client/public/logo.png` 改成深色图标去背景后的透明底彩环（256×256，构图收紧到 84%），`Logo.tsx` 说明同步更新；18px 下仍能辨认圆环轮廓。
- **电视端横幅重出**：`tv_banner.png`（xhdpi / xxhdpi）按浅色主题重绘，只有品牌字样，无水印。
- **网页控制台登录页 Logo 同步**：`web/src/login.rs` 内联的 96px base64 图换成新图标（256 色量化，体积不涨）。
- 通知栏小图标 `ic_stat_qhand.xml` 改为取圆环轮廓的单色矢量（系统只保留 alpha 上色），`ic_launcher_background` 由 `#FFF0EEE8` 改为 `#FFFFFFFF`。

### 修复

- **Tauri `128x128@2x.png` 之前漏换**：`tauri.conf.json` 引的是 128×128@2x（256 像素），旧的重出脚本只写了 `256x256.png`，这个文件一直沿用上一版图标；现在按 `128x128@2x.png` 的名字直接出图。

## v1.0.0-rc.5 — 2026-12-26

局域网直连补上配对码和公钥记忆，「附近」连过的不再转眼就丢，「我的设备」多了在线 / 不在线。

### 修复

- **iOS 局域网直连的配对码交不回去**：直连没有控制码，配对码对话框要靠 `lanAddr` 才知道码该交给哪条会话，这个字段原来是私有的。现在 `RemoteSession` 的 `lanAddr` / `lanName` / `lanPeerId` 对外可读，握手也补上对方公钥（`hostKey`），直连时输完码能正常连上、对话框随之收起。
- **直连每连一次都要重输配对码**：新增 `LanKeyStore`，按 `IP:端口` 记下对方公钥——连接成功就把公钥存起来，下次点同一台直接握手，锁屏密码也才能落进钥匙串。
- **「附近」连过的设备过 20 秒就消失**：卡片跟着 Rust 发现层的过期一起没了，看着像对方下线。新增 `LanSeenStore`（桌面 `client/src/lib/lanSeen.ts`，iOS / Android 同名同字段），只收**连接成功过**的那几台，之后保留卡片并标「不在线」，要清掉得自己移除。

### 新增

- **「我的设备」显示在线 / 不在线**：新增只读 `Look` 协议（`ClientMsg::Look`(5) → `ServerMsg::Looked`(6)），服务器侧拿 `resume_token` 常量时间比对，只回答配对设备的在线与否，`registry.rs` 新增 `look()`；桌面控制台、iOS、Android 首页各每 12 秒问一次，结果标在设备卡上。三端都只在停在首页、且该设备既没在连接也不在连接中时才问，问到结果才显示，服务器超时或没有重连凭证就不显示。单次最多 32 个码，按 IP 走 `record_failure`，不给无凭证探测留口子。

### 变更

- 版本号进到 `1.0.0-rc.5`，Android `versionCode` 1000005，可直接覆盖安装 rc.4。

## v1.0.0-rc.4 — 2026-12-25

界面细节收拾 + 省电：iOS 首页不再每 2 秒空转一次，局域网发现层只在看得见「附近」时才收广播。

### 修复

- **macOS 菜单栏图标回到模板图**：rc.3 的彩色透明底图在菜单栏上看着还是偏「贴纸」，且不跟菜单栏明暗走。现在改回模板图（纯黑 + alpha，系统自动反色），尺寸做成 36×36 按 18pt 渲染，并按 18px 实际显示的效果提亮了右侧那段半透明过渡，不再看着像缺口。
- **macOS 托盘缺「接收文件到…」**：早期有、精简菜单时被去掉的一项。菜单里按状态显示——有待收文件时是「接收文件到…」，正在接收时变「取消接收文件」，其余时候不出现。
- **iOS 首页提示条压在标签栏上**：捏合的「2 列」提示条贴在系统标签栏上叠成一团，现在按 `UITabBar` 实际高度让开。
- **设备卡的真壁纸重开就丢**：iOS、Android、桌面控制台、Web 控制台各自把截取的壁纸落到本地（桌面端走 `papers.rs` 原子写），重新打开控制台或 App 还在。
- **iOS「附近」页**：设备改成系统列表行，连接不再是整宽的大号填充按钮。

### 变更

- **iOS 首页兜底轮询按状态调间隔**：`hostLive` 的兜底检查原来固定 2 秒一跳，现在只在本机正在共享（`isLive`，判据本身就是 6 秒内更新过）时用 2 秒，其余拉长到 6 秒——主刷新路径本来就是 Darwin 通知，静止时不必每 2 秒唤醒一次主线程；顺带给定时器加了 tolerance，让系统合并唤醒。
- **局域网发现改懒启动**：新增 `lanWatch` 命令，iOS 只在界面停在「附近」那一档时让发现层收广播，切走就退到 `Off`（mDNS 浏览、UDP 广播 socket 全部释放、设备表清空），ctl 重建后会按当前档位补发一次。发现层关掉之后周期唤醒也从 3 秒改成 1 小时，换档立刻恢复。仅 iOS 接入，Android 行为不变。
- 版本号进到 `1.0.0-rc.4`，Android `versionCode` 1000004，可直接覆盖安装 rc.3。

## v1.0.0-rc.3 — 2026-12-25

收尾品牌配色：全端换成新图标的那套金色，Mac 菜单栏图标不再只剩半圆。

### 修复

- **macOS 菜单栏图标只剩半圆**：rc.2 用的模板图（纯黑 + alpha）在菜单栏 18pt 的实际显示尺寸下，黄色圆环只剩一圈细线，看着像个残缺的半月，认不出是什么。现在 Mac 菜单栏改用与 Windows 托盘同一份图案——浅米色圆角底板 + 黄色圆环、四角透明，做成 18pt @4x（72×72，图案占 84%、四角 alpha=0），菜单栏按 18pt 高显示，和 Windows 托盘是同一个样子；不再是模板图，也就不跟菜单栏明暗反色。未连接时整体压到 45% 透明度，状态照样看得出。
- **Android TV 横幅**：`drawable-xhdpi` / `drawable-xxhdpi` 的 `tv_banner.png` 重出（320×180、640×360），四角 `#1C1C1C` 无白边，图标与文字中心差 1px。

### 变更

- **全端配色换成新品牌金**：旧蓝紫（`#7B5CFF` / `#4C7DFF` / `#12D3EE`）全部换成金（`#D99A2B` / `#F2C63A` / `#FBE89F`），accent `#E5B845`、warn `#F0923C`、good `#4FB98A`、bad `#F26574`，唯一底色 `#1C1C1C`；改动覆盖 macOS（`Theme.swift`）、Android（`Theme.kt`、`colors.xml`）、桌面控制台（`styles.css`、`glass.rs`）、Web 控制台与登录页（`login.rs`）。`--ok` 调到 `#9f5a0d` 以过 WCAG 2.2 AA。
- **桌面标题栏与设置「关于」、Web 登录页显示旧图**：这两处此前内联手绘的蓝紫渐变 SVG，现在都改成读新图标（`client/public/logo.png`，256×256）。
- 版本号进到 `1.0.0-rc.3`，Android `versionCode` 1000003，可直接覆盖安装 rc.2。

## v1.0.0-rc.2 — 2026-12-25

把 rc.1 漏掉的图标补全，让四个平台的图标真正出自同一张源图。

### 修复

- **Windows `icon.ico` 补回浅米色圆角底板**：rc.1 里的 ico 只剩黄色圆环、底板是透明的，任务栏和桌面上看起来是个光秃秃的黄圈，小尺寸（16/24px）几乎糊成一点。现在 7 个尺寸（16–256）都逐帧从 1024 源图缩放，底板、圆角、外角透明度与 macOS `icon.icns` 逐像素一致。
- **iOS `Logo.imageset/Logo.png`、Android TV 横幅 `tv_banner.png`、通知栏小图标 `ic_stat_qhand.xml`** 换成新图形（提交 `53c6026`）。

### 变更

- 版本号进到 `1.0.0-rc.2`，Android `versionCode` 1000002，可直接覆盖安装 rc.1。
- 自动更新模块里的仓库示例与测试常量从上游 `sqlpxc/airhand` 改成本仓库 `might5/Qhand`；README 中保留的对上游 Airhand 的署名与分支说明不变。

## v1.0.0-rc.1 — 2026-12-25

Qhand 从 Airhand 分出来独立发版：包标识、仓库、中转服务器全部换成 Qhand 自己的，版本基线从 1.0.0 起。

### 变更

- **换新图标**：浅米色圆角方块 + 黄色发光圆环，桌面（macOS / Windows / Linux）、iOS（含深色外观）、Android（含自适应图标与单色主题图标）一套出齐；macOS 菜单栏仍用纯黑 + alpha 的模板图，Windows 托盘用透明底彩色图。
- **中转服务器改为 `speedqhand.igeet.cn:4433`**：与旧的 `igeet.cn` 指向同一台机器，证书未换，指纹继续有效。
- **版本号进到 1.0.0**：Android 的 `versionCode` 由版本号算出（`1.0.0-rc.1` → 1000001），装了旧 rc 的设备可以直接覆盖升级。

### 修复

- **macOS 发布不再降级出 ad-hoc 包**：缺签名证书时直接失败，避免每次更新都要重新授权屏幕录制 / 辅助功能。

## v0.4.12-rc.38 — 2026-12-25

Windows 被控端取真壁纸再补一处覆盖：加入 Entra ID 的机器也能认出来。

### 修复

- **登录用户的 SID 认两种形状**：本地账户和域账户是 `S-1-5-21-…`，加入 Entra ID（Azure AD）的机器上是 `S-1-12-1-…`。rc.37 只认前一种，这类机器上仍然取不到壁纸。

## v0.4.12-rc.37 — 2026-12-25

Windows 被控端的「真壁纸」补上了：用系统服务安装时（默认安装方式）以前永远取不到对方的桌面，控制端卡片上一直是通用底图。（rc.36 的 Windows 构建没编译通过，本版修正后重新出包。）

### 修复

- **按登录用户取壁纸，不再读 SYSTEM 自己的配置**：Windows 被控端由系统服务以 SYSTEM 身份拉起，原来的实现读的是 SYSTEM 的 `%APPDATA%` 和 `HKCU`——`C:\Windows\system32\config\systemprofile` 下没有壁纸，SYSTEM 的「桌面」键里也没有 `WallPaper`，所以「转码壁纸 → 幻灯片缓存 → 注册表原图」三个来源整条都是空的，结果就一直是「这台电脑没有壁纸」。现在先从 `HKEY_USERS` 找出已登录的用户（坐在控制台的那个排最前，多用户同时登录时也对得上正在被控制的桌面），用它的 Roaming 目录和它已加载的配置单元读壁纸；当前身份仍留作兜底，仅当前用户安装（托盘进程就是用户本人）时行为不变。
- **`TranscodedImageCache` 不再按固定 24 字节头硬切**：这段内存里的头部长度各版本不一致，改成按图片签名（JPEG / PNG / WebP，BMP 额外核对保留字段）定位真正的起点，避免切错位置导致解码失败。顺带补了这几条路径的单元测试。
- 取不到时的日志说清了是哪一步、哪个文件不认——被控端上排查壁纸问题时不用再猜。

## v0.4.12-rc.35 — 2026-12-24

iOS 首页从"照着系统 App 的样子自己画"改成"直接交给系统画"：底部栏、分组头、加号、搜索全用系统控件，自绘的那几套一并删掉。

### 变更

- **iOS 底部栏换成系统 `TabView`**：原来那条栏是自绘的——胶囊玻璃底、固定 76pt 档宽、整排左对齐、栏外再挂一颗 58×58 的「＋」，注释里写着"照 iOS 26 照片 App 的标准标签栏做"。自绘拿不到系统标签栏的容器语义（无障碍分组、双击回顶、滚动收起、横屏适配），而且系统一动版式就得跟着描。现在两档「远程」「附近」直接交给系统 `TabView`，档位等分铺满，栏外观感、收起行为、读屏分组都由系统决定；原来栏外那颗「＋」迁进导航栏。切到「附近」时的刷新收口到 `onChange(of: tab)`，首次切档不再连刷两次。
- **设备网格有了分组头**：远程档第一张卡上方写「我的设备」，附近档写「发现的设备」。用的是 `LazyVGrid` 的 `Section` header，系统会把它排成横跨所有列的一整行、不占卡片格位，捏合换列时也不跟着跑。局域网会话卡不属于「我的设备」，留在分组之外；没有存盘设备时不摆空分组头。
- **「＋」改成设备网格里的最后一张卡**：导航栏那颗加号去掉，网格末尾补一张同版式的加号卡（16:9、同心圆角、一物理像素描边，中间一颗 `plus`）。它跟着网格流换行，列数一变自动走到新位置。导航栏原来那颗不只是加号——它是个菜单，里面挂着「远程控制添加」和「局域网添加」两条路径，所以菜单保留（图标换成 `ellipsis.circle`），只把加号本身挪进网格。远程档因此不再叠居中空态（网格末尾永远有加号卡），改成网格下一行小字说明；附近档的空态保持原样。
- **标签栏最右加系统搜索档**：设备多了靠它找。用 `Tab(value:role: .search)`，渲染成什么形态全交给系统（iOS 26 上它是脱离主胶囊的独立圆钮，iOS 27 系统又并回栏内），App 只声明语义。搜索页是系统 `List` + `Section`，按设备名、格式化控制码、原始码、纯数字子串本地过滤，点结果直接连，无结果用系统 `ContentUnavailableView.search`。`Tab` 与 `TabRole` 是 iOS 18 才有的 API，部署目标仍是 17.0，所以 iOS 17.x 走另一条轨：`.tabItem` 两档 + 导航栏 `.searchable`。
- **设备缩略图换成 SF Symbols**：原来每台设备按系统画一幅机型插画（自绘代码），现在按被控端系统取符号——iPhone / iPad / Apple TV / 笔记本 / 台式机，认不出的系统用显示器符号（SF Symbols 里没有 Android 设备符号）。真机的远程壁纸内容层保留，只把机型轮廓和渐变交给系统符号与语义色。
- **卡片形状换成系统同心圆角**：`TileShell` 的 `RoundedRectangle(cornerRadius: 18)` 换成 iOS 26 的 `ConcentricRectangle`（老系统仍走连续圆角），底色 `secondarySystemBackground`、描边 `.separator` 一物理像素，全部系统语义色，不再自带渐变。
- **设置页与配对 sheet 高度统一**：设置页一直是系统默认全高，配对 sheet 却挂着 `.medium`，两处并排看像两个来源。配对 sheet 里就三段表单、没有长列表也没有半屏依赖，改成系统默认全高；它一打开就唤起数字键盘，全高之后滚动空间反而更宽。
- **清掉自绘残留**：`AppMark`、`AppIconAsset`、`tabBarBackdrop`、`tabSelectGlass`、`glassCircleButton`、`glassCapsuleButton` 及其 iOS 侧死键一并删除，选择档的高亮从自绘染色胶囊换回系统标签栏。

### 修复

- **「附近」第一次进去看到的是上一轮的缓存列表**：刷新的 `onAppear` 挂在页面里，切档和页面重建各触发一次时会连刷两遍；收口到标签栏的 `onChange(of: tab)`，只在真的切到「附近」时报一次。
- **配对 sheet 的 `presentationDetents` 只删掉一处**：上一批以为两处都清了，实际视图体末尾那份还在，这次一并补删。

## v0.4.12-rc.34 — 2026-12-24

「附近」直连一台还没配对过的电脑，不再干等十秒只说一句"连接被关掉"：当场告诉你要配对码，输完就进去。码率滑轨整条换成一颗能拖的大按钮。

### 变更

- **码率滑轨改成分段大按钮式滑块**：槽照分段控件的形（35px 高、11px 圆角、凹槽底加一圈描边），槽里只摆一颗高亮圆角按钮写当前档位名，其余档位的名字按位置排在槽内。点一下落档、按住能拖、松手 9px 内吸回最近一档——既有分段按钮的一眼可读，也有滑块的连续手感。
- **档位由五档改六档**：省流 / 均衡 / 流畅 / 高清 / 原画 / 无限制。「原画」的封顶从 30 Mbps 收到 24 Mbps（局域网里够稳，也不会把对端上行打满），新加的「无限制」把封顶交给编码器，按网络能跑多高就跑多高。面板里那排预设小按钮删掉，滑轨本身就是那排按钮。

### 修复

- **「附近」连没配对过的设备，十秒后只报"连接被关掉"**：被控端拒绝时那份"要配对码"的理由跟着握手流一起没了，控制端这边只看到对方关门，还干等满十秒超时才报错；界面上同一件事又同时写在栏底、首页错误条和浮字上，报三次。现在控制端一边等流一边盯着连接有没有关，关了就先把理由那一帧收下来（给小半秒收尾），收不到就认定"对方一句话没说就关门"并翻成「需要配对码」，直接开配对码输入；被控端拒绝时也改成先把理由写完再关连接。结局只由发起点击的那一处说：从「附近」栏点的，原因只落在栏底下。

## v0.4.12-rc.27 — 2026-12-23

菜单再收一轮：声音的三件事收进同一页，剪贴板归到「键盘与输入」，被控端能一台一台地忘掉配对。

### 变更

- **「播放远程声音」「音画同步」「声音与同步」合并成一页**：一级不再把声音开关单独摆在主栏，只留一行「声音与同步」（右边写现在是「声音 开 · 已同步 · 麦克风」还是「声音 关」，图标跟着开没开变）。点进去是一条线：放不放声音 → 要不要和画面对齐 → 同步缓冲档位 → 麦克风 / 本机静音。以前「放不放声音」在主栏、「缓冲」在这一页、「播放对方的声音」这一页又重复一遍，同一件事三个地方都摸得到。
- **剪贴板并入「键盘与输入」**：一级去掉「剪贴板」那一行，双向同步开关和「以键盘输入方式发送剪贴板」都挪进键盘页下部，单独一节标题。剪贴板本来就是往对方机器里"打字"，和键盘是一类；一级那行在同步开着时右侧写「双向同步剪贴板」。Android / iOS 的键盘页本来就是这么分组，桌面端这次跟上。
- **被控端能看到「配对过的控制端」并逐个移除**：以前只有「全部忘掉」，一台不该再连的机器混在里面也只能全清。现在每台一行，写名称、配对时间，行尾一颗「移除」（右上角仍是「全部忘掉」）。移除只让那台下次连接重新输配对码，**不中断正在进行的会话** —— 正在控制它的那台要断，走「断开」。

## v0.4.12-rc.14 — 2026-12-22

首页再收一轮：入口只剩一行胶囊加一颗圆「+」，控制码和 IP 走同一个框，页面上的说明小字全部撤掉。

### 变更

- **「我的设备 / 同一局域网」改成两颗独立胶囊**：不再是共用一条底槽、左右滑动指示方向的分段控件，两颗各自整圈圆角、各亮各的，读起来是「两个入口」而不是「一个开关的两档」，也没有方向感。方向键左右仍可在两者间挪。
- **「+」改成圆形，单独排在两个胶囊右侧同一行**：34×34 正圆，和左边两颗胶囊同高、同一水平线；点开转 45° 变 `×`，再点收起。
- **「+」里能直接填 IP**：以前按下第一位数字就把输入行换成六格控制码，`192.168.1.5` 的「192」根本打不进去。现在数字先留在输入行里，敲满 6 位才原地展开成六格；带 `.` 或 `:` 的地址一律按局域网地址走（不走服务器），回车或点「连接」直接连。
- **首页文字精简到底**：标题大字、标题下的说明、「远程桌面，触手可及」底部装饰胶囊、各面板头部的提示小字全部去掉。一级标题只留给读屏（`.nt-sr`），设备搜索框照旧在设备多了才出现、自己靠右。

### 修复

- **「同一局域网」下面还有第二条地址输入行**：和顶部「+」里那一条重复，同一件事摆两遍反而不知道该填哪儿。删掉面板内那条手动地址行（输入框 + 连接按钮），手动地址只剩「+」一个入口；空态提示改成一句「可点右上角 + 手填地址」。

## v0.4.12-rc.13 — 2026-12-22

设备卡三点菜单里「解锁密码」那一路的两个毛病，加上 Windows 那边根本存不住密码的原因。

### 修复

- **Windows 记不住解锁密码（输入密码点保存，再打开还是没存）**：`credentials.json` 以前和 `config.toml` 一起放在安装目录，为所有用户安装时那是 `Program Files`，普通用户没有写权限，`unlock_store` 必然失败、界面只弹一句失败。现在 Windows 存到本用户可写的 `%APPDATA%\app.qhand.client\credentials.json`（和 `prefs.json` 同一个目录），新位置还没有文件时读一次安装目录的旧文件，写只写新位置 —— 和 `prefs.json` 当初那次是同一个坑。
- **菜单里展开输入区后整块位置乱跳**：首页 `.newtab` 自己是滚动容器，`autoFocus` 引起的隐式滚动会把整页往上带一下，菜单跟着位移 —— 手指还按在原处就已经不是那一行了，点下去既点不到、看着又像被下面的卡片抢走。两个展开区的输入框改成 `focus({ preventScroll: true })`；菜单被高度上限收住时，再把刚展开的输入区在菜单内部滚进可视区，不会出现「点了没反应」。
- **菜单开着时按在菜单上，卡片跟着下沉 1px**：`:active` 会沿祖先链传到整张卡，菜单跟着抖一下，看着像点在了卡片上。菜单开着时卡片不再下沉。

### 变更

- **菜单抬起整张卡**：三点按钮的 0.55 淡出（`opacity`）会自成层叠上下文，菜单的 `z-index: 30` 只在自己这一层里比高低，整层仍排在同排后面那张设备卡下面。打开菜单时把这张卡整体提到 40，三点按钮同时保持不透明。

## v0.4.12-rc.12 — 2026-12-22

首页那颗大卡片拆了：「连接到远程设备」标题右边多一颗 `+`，点开就是一行输入，地址和六位码都在里面填。滚轮也重做了一遍 —— 远程画面里那格滚轮不再整格砸过去。

### 变更

- **首页改成标题带 `+` 号**：上一个大卡片连同它里面的说明都去掉，标题行右侧一颗 `+`（`.nt-add`）。点开后在同一位置展开 `.nt-omni` 输入行：左边是地址框，右边是六格控制码（3+3 分组），回车就走。按钮展开时转 45° 变 `×`，再点收起。
- **输入行的收起规则**：Esc 先清地址，地址已空时整块收起；焦点离开且什么都没填时自动收起；上一次填错、需要重输的时候自动把输入行摆出来，不用再点一次。
- **滚轮按帧摊开**：控制端以前把一整格当一笔发出去，被控端按「连续事件」处理（触控板语义），所以远程里滚一下就是一屏。现在第一帧立刻发，之后 16ms 一帧、每帧最多 24 像素，一大笔最多 6 帧摊完，总量不变；断开连接时丢掉没发完的余量，发送也不再插队抢按键。
- **非 Tauri 打开时的启动底色**：浏览器里直接打开（`main.tsx` 的兜底分支）也补上底色淡出，不再先白一下再跳黑。

### 修复

- 补 2 个滚轮摊位规则的测试：总量守恒、帧数上限。

## v0.4.12-rc.11 — 2026-12-22

设备卡右侧那两个要悬停才冒出来的按钮，换成一颗三点菜单：这台电脑的参数都收进去。另外「连接默认」改完、下次开控制台又回默认值的那条路，根找到了 —— 不是没写，是写不进去还被静默吞掉。

### 变更

- **设备卡的三点菜单**：重命名、移除不再是两个悬停才出现的图标，收进一颗三点；菜单里新增「远程解锁密码」「复制控制码」「配对码」。菜单里点到空白处不会穿透成「点开这台电脑」，点击和回车都拦住。
- **三点菜单常显**：整块淡一档（`opacity: 0.55`），悬停 / 焦点进来提亮到 1 —— 不靠悬停才「发现得到」，也不抢设备名的位置。
- **配对码记在本机**：上次亲手输入、真的配上对的那串数字（六位、可以以 0 开头）在连上后随设备资料存下来。菜单里展开一行输入区就能补记，三个按钮「记下 / 复制 / 清除」，没记过时右侧显示「未记录」，复制与清除置灰。这只是留个底：连接时**不会**自动发出去，对方的重试次数有限，发一个过时的码只会把它耗掉。
- **远程解锁密码挪进设备卡**：和设置里「配对过的设备」是同一份（按对方公钥指纹存在本机凭据库），在设备卡上就能填、能清；还没连过这台电脑（没有对方公钥）时这一行置灰，悬停说明为什么记不了。
- **防窥模式改成一级开关**：原来要点进二级页，里面只有一颗开关。现在功能菜单里那一行本身就是开关，右边点了就切；状态与开不了的原因写在悬停提示里。

### 修复

- **「连接默认」改完，下次开控制台又回默认值**（为所有用户安装的 Windows 版尤其明显，升级一次也一样）：`prefs.json` 以前和 `config.toml` 一起放在安装目录，Program Files 下普通用户没有写权限，`prefs_set` 失败被 `writePref` 的 `.catch(() => {})` 静默吞掉，下次 `loadConnDefaults()` 读不到文件就整组回到默认。现在这些值写在本用户自己的可写目录：macOS 仍是 `~/Library/Application Support/app.qhand.client/prefs.json`（与 `config.toml` 同目录），Windows 改成 `%APPDATA%\app.qhand.client\prefs.json`。新位置还没有文件时读一次安装目录的旧文件，升级过来不至于白丢一次偏好；写只写新位置。

## v0.4.12-rc.10 — 2026-12-22

浅色外观这一遍补齐：上一版只把对话框底色和几处状态色改回主题变量，其余界面顺着查了一遍，把「深色下写死、浅色下照搬」的地方按两类收干净 —— 一类是白底上的深色（近黑的滑轨、看不见的转圈、过重的滚动条），一类是深底上的浅色主题值（画面里的解锁条和提示条被压成深红深绿）。

### 修复

- **画面上的解锁条、提示条在浅色外观下几乎看不见**：`.notice` 和 `.unlock-bar.ok/.bad` 被浅色那组规则改成 `--ok` / `--good` / `--bad`，可它们只出现在 `.stage` 里，底色仍是深色 `--pop` —— 深绿、深红压在近黑上只有 2.4:1。现在画面容器（`.stage` / `.popout` / `.tile-screen`）除了那几档中性面，把语义色和品牌色也一并换回深色那一套，文字跟着变量走就是深底上的亮字，那三条浅色覆盖删除。
- **中性状态条被一起压成红色**：`.error-box.soft`（连接中、等待这类提示）在深色主题里靠更高特异性把红色换成 `--text-2`，浅色那条 `!important` 会把它压成红色，和真错误条分不出来；解锁弹窗的锁形图标同理（深色下是中性灰，浅色下变红，与下面那句红说明重复）。
- **码率滑块在白面板上像一道黑杠**：`input[type=range]` 的轨色写死 `#3a3a3a`，滑钮那圈 4px 环也是同一个写死值。新增 `--range-track`（深 `#3a3a3a` / 浅 `#c7ccd4`），画面容器里再换回深色值，设置与画面上的画质面板各取各的。
- **小转圈在白底上只剩半圈**：`.spinner.tiny`（标题栏、服务器面板那几颗 13px 的转圈）轨道是 18% 的白，浅色下等于没有；只给 `.tiny` 补一档 16% 的黑，整颗 `.spinner` / `.large` 长在深底上（主按钮、画面遮罩）保持白轨道。
- **滚动条在浅色页面上过重**：滑块 `#4a4a4a` 挂在浅灰页面上是一道黑杠，浅色下换成 28% 的黑，和系统自己的浅色滚动条同一档密度。
- **解锁弹窗的关闭按钮偏淡**：`color: var(--sub, #a2a19c)` 里的 `--sub` 全仓库没有定义，实际一直取深色主题的次要文字色，浅色下白底上只有 2.4:1；改用 `--text-3`。
- **启动底色和页面底色差一档**：`index.html` 里 `#boot` 的浅色值还是 `#f7f7f8`，而 `--bg` 早已是 `#eef0f2`，启动淡出那一帧能看见从白跳到浅灰。
- **Windows 安装版关不掉局域网发现**：服务进程改档后，托盘自己那份设置没跟着换（详见 rc.9 之后那次提交）；本机缺 Windows SDK 无法交叉编译验证，等本包的 CI 产物在真机上实测。

## v0.4.12-rc.3 — 2026-12-21

浮在画面上那条信息栏整个不要了：功能入口只剩一颗按钮（窗口模式在标题栏，全屏 / 专注模式在画面右上），点开那张面板改成手机端一样的一级 / 二级，不再每点一项又浮出一个小弹窗。标题栏「在线」胶囊也不再写设备名 —— 谁都知道自己连的是哪台，名字留在悬停提示里。

### 变更

- **浮在画面上的信息栏整条取消**：`session-view` 里那条 `.toolbar`、收起 / 展开的两套位移规则、悬浮球吸附、`barShown` / `classicBar` 两个偏好项与设置里的「工具栏布局」一起退休。画面顶端不再被一条工具条占住，`--top-safe` 收回 52px（只给右上那颗按钮让位）。
- **功能入口只剩一颗按钮**：窗口模式在标题栏（原来「展开 / 收起工具栏」那颗），全屏 / 专注模式在画面右上（原来那颗「功能」）—— 两处点开的是同一张面板、同一个快捷键 ⌘M，菜单栏那一项也从「显示工具栏」改成「功能菜单」。
- **功能菜单照手机端排成一级 / 二级**：一级一行带箭头，画质、鼠标与触控、键盘与输入、声音与同步、显示模式各自点进二级，二级就在这张面板里换内容；返回箭头或 Esc 一次只退一级，点面板外面才整张收起。设备的实时数字（帧率、延迟、码率、通路）放在一级顶部两行，等于原来浮条上那一行的位置。
- **专注模式留一颗拖动抓手**：「功能」旁边并排一颗小抓手，按住是 Tauri 的原生拖动 —— 专注模式把标题栏也收起来了，画面上的按下又全都发给对方，没有这一颗窗口就没法挪。

### 修复

- **功能菜单里长功能名被截断**：菜单宽度原先写死 212px 且每行文字按等分拉伸，「隐藏工具栏（专注模式）」这类长名字会被省略号吃掉半截，读不出是什么。现在菜单按最长的一行文字撑开（上限 280px、窄窗口按视口收），每行文字按自身宽度排，图标、箭头、状态点的位置不变；菜单里那一项标题也换成短名「隐藏工具栏」，完整说明留在悬停提示里。
- **标题栏胶囊在宽窗口下带上码率**：码率是被控端压得狠不狠、画面为什么糊的第一手数字，窗口够宽（≥1240px）时跟帧率、延迟、通路一起写在「在线」上，窄了按原来的顺序先让位。点开胶囊仍然是完整的连接详情。
- **第一次连接那句提示改准了**：原话是「帧率、码率、编码、音画同步都在上面那颗『在线』胶囊里」，与胶囊实际显示的内容不符；现在写「帧率、延迟和通路写在上面那颗『在线』里，码率、分辨率、编码、音画同步点开那颗看」。
- **「在线」胶囊不再写设备名**：胶囊只留帧率、延迟、通路（窄窗口再依次让位），设备名挪进悬停提示 —— 名字最长、变化最少，占的却是这一行里最贵的位置。
- **两张弹开卡片的顶边不在同一条线上**：服务器详情挂在标题栏「在线」胶囊下面，`top: calc(100% + 8px)` 量的是胶囊底；「功能」面板挂在 `.session-view` 上，那 8px 量的是标题栏底。胶囊在标题栏里垂直居中，两者差了 `(--titlebar-h - 36px) / 2`（macOS 52px 标题栏上是 8px），换着点就一高一低。现在服务器详情按「胶囊居中偏移 + 胶囊高度 + 8px」定位，两边顶边落在同一个 y，Windows 的 40px 标题栏同样对齐；全屏 / 专注模式没有标题栏，也就没有这颗胶囊。
- **两张卡片高度统一成 372px**：功能面板改成和服务器详情同一个高度，换着点不会忽高忽低；条目多了在卡片内部自己滚，不把里面那几块实时数字挤扁。
- **服务器详情去掉重复的状态信息**：头部那颗绿色服务器图标 + 「中转服务器」大标题说的都是同一件事（这张卡片本来就是服务器详情），去掉后头一行只剩「绿点 · 服务器已连接」；功能菜单里每行右侧那颗小状态点（剪贴板同步、防窥模式等）也一并去掉，状态改由「自动 / 开 / 关」这样的文字值表达，不再靠一颗颜色点让用户猜。
- **出包不再产出 ad-hoc 签名**：打包时直接以 `Qhand Developer ID Installer (A1)` 签名（`--config` 覆盖 `signingIdentity`，临时钥匙串从 `Qhand-A1.p12` 导入后加入搜索列表），产物一次签好再替换 `/Applications`，不再出现「先装 ad-hoc 包、再补签」这种把 TCC 授权打断的中间态 —— 远程连接看不到画面就是这个原因。

## v0.4.12-rc.2 — 2026-12-21

这一版把窗口浮条上剩的那点实时信息也搬进了标题栏，浮条右边那排图标收成一颗「功能」菜单 —— 手机上早就这么排，桌面端跟上。信息只剩一个出口，浮条就不再为宽度互相让位。

### 新增

- **标题栏「在线」胶囊是唯一的实时信息面**：设备名、通路（直连 / 中转）、帧率、延迟、码率、分辨率、编码格式与软硬、音画同步，全在这颗胶囊的一行字里，点开就是连接详情里同一组数字。窄窗口按「延迟 → 设备名 → 通路」的顺序先收，收掉的那几项点开还在。
- **浮条右侧收成一颗「功能」按钮**：原先摊在条上的那排图标（画质、声音、键盘、视图切换、断开）收进一颗按钮的竖排菜单，按「功能开关 / 视图 / 断开确认」分三组，和手机端右上角那颗是同一套结构。
- **⌘M 打开功能菜单**：菜单开着时按一下收起；原生菜单栏也有一项「功能菜单…」（⇧⌘M）。
- **第一次连接时的一句提示**：告诉用户实时数据搬到了标题栏那颗「在线」上，点掉就不再出现。
- **设置 - 外观里新增「工具栏布局」**：默认「功能菜单」，可切回「经典平铺」（按钮直接排在浮条上，少点一下）。这一项只回退按钮的排布，实时信息仍然只有标题栏那一处。

### 变更

- **浮条上不再重复实时数字**：窗口模式的浮条只留设备名和按钮，`addr-stats`、那块量宽度用的不可见镜像、以及给它让位的 `useBarFit` 宽度博弈（约两百行）全部删掉 —— 胶囊已经承担了这件事，浮条不必再算谁该收起来。
- **全屏 / 专注模式下悬浮球是唯一的浮条入口**：悬浮球的可点区域扩到整块画面，不再需要把鼠标挤到屏幕边缘去碰一条热区；`useToolbarReveal` 与 `.hot-edge` 一并退休，弹出窗口那边也改用固定展开的标题栏。
- **安全区回到浮条实际高度**：浮条收起时画面顶部的提示列贴回画面顶部（`--top-safe` 收回 14px），不再为一条看不见的浮条留白。

### 修复

- **浮条在窄窗口下反复抖动**：原先靠测量每颗按钮的宽度决定收起谁，测量和布局互相影响，窗口刚好处在临界宽度时会来回跳；这套测量随 `useBarFit` 一起删掉，菜单浮在画面边上、不占这一行宽度，宽度不再是变量。
- **原生按钮命中区域里残留已删元素的选择器**：`lib/nativeBar.ts` 里判断「点的是不是网页浮层」时还列着 `.tb-mirror`、`.addr-mirror` 两个已经删掉的类，清掉。

### 说明

- 本次在 rc.1 基础上补齐改动，出全端包：macOS arm64、Windows x64、Android、iOS，以及中转服务器包与 Docker 镜像。

## v0.4.11 — 2026-12-21

### 新增

- **画质档从固定五档改成一条码率滑块**：0.5–30 Mbps 之间随便拖，最右端是「无限制」（发出去取协议上限 100 Mbps），五个档位是滑轨上的吸附点，拖到附近自动贴上去；帧率从画质档里拆出来单独一档（60 / 90 / 120），桌面端、安卓、iOS 三端口径一致。
- **电视端补上「连接默认」设置页**：首页右上角「设置」里新增一行，包含默认画质（同一条码率滑块 + 五档吸附）、帧率、编码格式；连上时就按它开始，会话里临时改的只对这次有效。
- **电视端补上「自适应分辨率」与「高分补屏」入口**：这两项以前只在手机设置页里，电视端等于完全没有入口，虚拟补屏只能用默认 1920×1080、也开不了 2 倍屏；现在放进「视频与画质」。
- **控制台的本机偏好落盘**：控制台窗口是隐私模式建的，`localStorage` 跟着窗口一起没，于是「连接默认」里的帧率 / 画质预设 / 编码格式、界面上的几个开关每次重开都回默认；现在改为落盘保存。

### 变更

- **删掉「按地址直连」**：填对方 IP + 端口那条路整条移除，它和经中转服务器协商后的打洞直连重复，而对方机器上要自己开好端口、放通防火墙才能用，实际收益不抵复杂度。经控制码 + 中转协商的直连不受影响。
- **macOS 的全屏改回自绘沉浸全屏**：rc.5 曾把控制台交给系统的全屏空间，代价是鼠标碰到屏幕顶端菜单栏连同标题栏滑下来盖住悬浮工具栏、碰到底端程序坞弹出来挡住画面底部；现在恢复为自绘全屏，四边不再被系统 chrome 侵入。
- **「连接默认」四端口径统一**：帧率、编码格式、默认防窥、选路偏好都是「连接默认」里独立的项，iOS 已补齐，四端连上时按同一套默认值开始。
- **电视菜单结构收敛**：去掉主栏顶部与右上角 × 重复的「关闭」行、二级页与标题返回箭头重复的返回行；「解锁屏幕」从「声音与音频」页移到「键盘与输入」页底部；电视上只剩一项的「音频」从「更多」折叠里提回主栏。

### 修复

- **macOS 端读光标在指针没动时白烧 CPU**：采集循环每 50ms 读一次系统光标形状，`NSCursor.currentSystemCursor()` 每次都给新对象、现备图像并算哈希，一次两百多微秒。现在先用 `NSEvent.mouseLocation()`（约 20µs）挡一道，指针没动且未到 1s 兜底周期就直接跳过，指针静止时这块从每秒 5ms 降到 0.3ms。
- **iOS 一打开就闪退**（rc.23 起）：给画质文案加「无限制」时，中英两张文案表里各多写了一条 `quality_custom`，重复键在解码时直接崩；删掉重复项后恢复正常。
- **首页「连接」按钮黑字压在深色玻璃上发闷**：`PrimaryButtonStyle` 早已改成系统玻璃底、不再用传入的 `fill` 上色，按钮文字统一改用首页正文色。
- **能用的编码格式被一次卡顿永久踢掉、画质越用越低**：不再因为连续失败几次就顺着 AV1 → HEVC → H.264 往下掉、也不再因控制端某次解不出来就把该格式从本机能力里永久剔除。
- **Windows 虚拟显示器换尺寸要重启驱动 / 换分辨率先黑一会儿**：驱动启用时读的是 `vdd_settings.xml`，以前只写当前尺寸加几个常见分辨率，换回用过的尺寸就找不到；现在尺寸表写全，并对换尺寸的过渡期补上占位画面。
- **macOS 点程序坞图标叫不回控制台、叫回来也连不上中转**：程序坞唤起以前只走到建窗口那一步，没走托盘「打开控制台」那条完整链路（含中转连接与状态恢复），两处一并修好。
- **用远程桌面（RDP）登录 Windows 时托盘里改不了中转服务器**：整台机器的被控端只在控制台会话（物理屏幕那次登录）里跑，现在 RDP 会话下也能改。
- **电视端键鼠三处问题**：菜单里没有光标、点不回，鼠标碰到悬浮球就卡（浮层不再吞掉指针）、外接键盘任意按键都误开本机菜单、键盘 Esc 被电视盒子报成「返回」而弹出断开确认框。
- **合盖远程看视频时进度条每隔一分钟自己冒出来**：被控端合盖用虚拟显示器时，防锁屏线程每分钟往 HID 塞一个鼠标移动事件，本机看来就是真的挪了鼠标；改为不产生用户态输入事件的心跳。
- **macOS 每次读「记住的解锁密码」都弹钥匙串授权框、点「始终允许」也不管用**：访问控制绑在代码签名身份上，分发自签名证书每次签名身份都在变，改为不依赖该绑定的读取方式。
- **连接过场动画上叠了好几层同一件事的提示**：等画面期间「球里那句正在连接」「叠加层转圈 + 还在等待画面」「重连提示」同时出现，现在只留一层。

### 说明

- 本次正式版在 rc.28 基础上出全端包：macOS arm64、Windows x64、Android、iOS，以及中转服务器包与 Docker 镜像。
- rc 系列的 tag 保留，正式版 tag 为 `v0.4.11`；`v0.4.11` 不含 rc.1 曾引入、rc.4 已移除的「按地址直连」。

## v0.4.11-rc.28 — 2026-12-21

### 优化

- **macOS 端读光标在指针没动时白烧 CPU**：采集循环每 50ms 读一次系统光标形状，`NSCursor.currentSystemCursor()` 每次都给一个新对象、现备一份图像，再建 bitmap context、走 vImage 转成 RGBA、算一遍哈希，读一次实测两百多微秒，20 次/秒 就是每秒 5ms、单路采集线程里稳定的一块开销。现在先用指针位置挡一道：`NSEvent.mouseLocation()`（约 20µs）没变就直接跳过，只有指针动过、或者到了 1s 的兜底周期才真正读光标比对。形状变了照旧立即上报，点按、切换窗口这类不移动指针就换形状的情形最长 1s 内也会补上；指针静止时这块从每秒 5ms 降到 0.3ms。

## v0.4.11-rc.27 — 2026-12-20

### 修复

- **首页「连接」按钮黑字压在深色玻璃上发闷**：`PrimaryButtonStyle` 早已改成系统玻璃底（`orbGlass`），不再用传入的 `fill` 上色，但首页控制码卡片和配对弹窗这两处调用仍在按桌面端那套「白金属底 + 黑字」传参，文字是 `Home.brandText`（#0B0B0C）。玻璃底铺在深色首页（#1C1C1C）上是半透明浅层，黑字压上去对比不足、发灰发闷。两处改用首页正文色 `Home.text`（#F1F0ED），连接中的 `ProgressView` 同步改色；`Home.brandText` 已无调用点，定义保留未删。

## v0.4.11-rc.26 — 2026-12-20

### 修复

- **iOS 一打开就闪退（rc.23 起，rc.16 正常）**：rc.23 给画质文案加「无限制」时，中英两张文案表里各多写了一条 `quality_custom`（原来那条是画质第 6 档的长说明「自定义 · 分辨率与码率已手动指定」）。Swift 的字典字面量不允许重复键，`L.zhTable` / `L.enTable` 是 `static let`，首次取文案的瞬间就会触发 `Dictionary literal contains duplicate keys` 崩溃 —— 表现就是刚打开 App 就退回桌面。删掉重复的那一条，设置页画质行的「自定义」改用已有的短文案 `quality_custom_short`。

## v0.4.11-rc.25 — 2026-12-20

### 修复

- **电视端敲一下键盘就弹出本机菜单，画面整块点不动**：电视会话把「确认 / 方向 / 菜单键」当遥控器键，按下就展开本机菜单（`TvSession` 的 `onPreviewKeyEvent`）。外接键盘的这几个键本该先发给对方，但转发要求窗口有焦点（`RemoteView.hardwareKey` 里的 `hasWindowFocus()`），而电视上画面这个内嵌视图不拿焦点、窗口焦点也常常没有（刚连上、切画面、菜单刚收起），转发直接落空，事件就落到 Compose 那一层，敲一下回车菜单自己弹出来。菜单展开期间整屏放出系统指针、全屏手势层吃掉所有左键，于是画面里点哪儿都是菜单、鼠标能随便移动对方却一动不动，只有右键还发得过去（走 `SessionActivity` 的按键通道）。
  - `SessionActivity`：电视上本机没有浮层（`DismissStack` 空）时不再要求窗口焦点，直接把按键交给对方（`hardwareKey(event, ignoreWindowFocus)`）。
  - `RemoteView.onKeyPreIme`：Ctrl / ⌘ 组合键在电视上同理放宽。
  - 遥控器的按键不受影响：`hardwareKey` 里照旧挡掉虚拟设备和没有字母键盘的设备，遥控器照样开本机菜单。
- **被控端光标隐藏时鼠标能自由移动、对方没反应**：防窥模式开着、被控端光标隐藏时，改发相对移动，而相对移动要求抓住外接鼠标（`requestPointerCapture`）。电视上画面这个内嵌视图不拿焦点、系统窗口刚回来的时候请求会被拒，抓不住就拿不到原始移动量，鼠标动了也没有东西发出去。现在请求被拒就退回发绝对位置（`captureDenied`），窗口重新拿到焦点后再试一次抓。

## v0.4.11-rc.24 — 2026-12-20

### 新功能

- **电视端补上「连接默认」**：电视设置页（首页右上角「设置」）新增一行「连接默认」，里面是默认画质（同一条码率滑块 + 五档吸附）、帧率（60 / 90 / 120）、编码格式（自动 + 按压缩率从高到低，本机解不了的会标注）、防窥模式、选路偏好。此前电视上没有手机那套设置页，这五项在电视上完全没法改，连接时只能吃代码里的内置默认值（`balanced` 档、`FPS_DEFAULT`、自动选路、防窥关）。
  - `ui/tv/TvActivity.kt`：新增 `TvConnDefaults`（整页）与 `TvSettingRow`（电视台风格行控件，焦点高亮沿用 `TvKey` 的白底黑字），`TvSettings` 里加入口行，右侧直接显示当前值（码率 · 帧率 · 选路）。整页占 `DismissStack` 最低层级，返回键先关对话框再退出。
  - 对话框直接复用手机端那一套（`RateDialog` 由 `private` 改为 `internal` 供电视端调用，帧率 / 编码 / 防窥 / 选路走 `ChoiceDialog`），写的是同一份 `Settings`，与手机端、桌面端、iOS 的「连接默认」完全同源，不存在两套默认值。
  - 改动只影响下次连接开始时的参数，不打断正在跑的会话；会话里在画质面板临时改的仍只对这次有效。

## v0.4.11-rc.23 — 2026-12-20

### 新功能

- **画质档从固定五档改成一条码率滑块（三端统一）**：0.5–30 Mbps 之间随便拖，最右端是「无限制」（发出去是协议上限 100 Mbps）；五个档位是滑轨上的吸附点，拖到档位附近（±0.15 Mbps）自动吸附，吸上哪档就连分辨率上限一起换，停在档位之间只改码率。
  - 三端同一套常量与换算：`RATE_MIN_KBPS = 500`、`RATE_MAX_KBPS = 30_000`、`RATE_UNLIMITED_KBPS = 100_000`、`RATE_SNAP_TOLERANCE_KBPS = 150`（桌面端 `client/src/lib/presets.ts`、安卓 `core/Model.kt`、iOS `Shared/Model.swift`）。
  - 桌面端：会话画质面板 `QualityPanel.tsx` 的预设按钮行换成滑块 + 五档吸附点（`.qp-rate`/`.qp-tick`），「连接默认」`ConnGroup.tsx` 同步换成滑块（`.conn-rate`）；`conn-defaults.ts` 的 `ConnDefaults` 新增 `bitrateKbps`（0 = 跟档位）。
  - 安卓：会话面板 `PhoneSession.kt` 的 `Quality` 换成滑块 + 吸附点；设置页 `SettingsTab.kt` 的画质项换成 `RateDialog`（同一套滑块）；`Settings` 新增 `bitrateKbps`（0 = 跟档位），`controller/RemoteSession.kt` 开局时自由值覆盖档位码率。
  - iOS：会话工具栏 `OrbToolbar.swift` 的 `presetRow` 换成 `rateRow`，设置页 `SettingsView.swift` 的画质 Picker 换成滑块；`AppSettings` 新增 `bitrateKbps`（0 = 跟档位），`Controller/RemoteSession.swift` 开局时自由值覆盖档位码率。
  - 「原画」这一档的码率改为无限制（原来固定 30 Mbps），描述同步改成「原始分辨率 · 码率无限制，局域网」。

### 修复

- **帧率没带单位**：三端帧率显示一律带 `fps`（桌面端 `settings.conn.fpsLevel` 与画质面板、安卓 `fps_value` 与 `strings`、iOS `fps_value` 与设置页 / 会话面板），不再只显示裸数字。
- **文档里的码率还是固定档**：`docs/usage.md` 与 `docs/usage.zh-CN.md` 的画质面板一段改成「码率滑块 0.5–30 Mbps、五档吸附、最右端无限制、帧率带 fps」。

## v0.4.11-rc.22 — 2026-12-20

### 新功能

- **「连接默认」补齐到 iOS，四端口径一致**：帧率、编码格式、默认防窥、选路偏好现在都是「连接默认」里独立的项，连上时就按它们开始；会话里临时改的只对这次有效。
  - iOS 设置页新增「帧率」（60 / 90 / 120）与「选路偏好」（自动（按时延挑）/ 优先直连 / 仅中转）；`AppSettings` 新增 `fps`、`route`，`Commands.connect` 带上 `route`，会话开局画质取设置里的帧率。
  - 帧率同时是对方虚拟显示器的刷新率，只保留 60 / 90 / 120 三档；改选路偏好只影响下次连接与重连，不打断当前会话。

### 修复

- **画质档的说明文字把帧率写死了**：五档描述原来标着 60 / 90 / 120 fps，帧率独立成一档之后会把「原画」误标成 120 fps。现在桌面端中英文案、安卓中英 `strings.xml`、iOS 中英 `L10n.swift` 只讲分辨率与码率（如「1440p · 16 Mbps，设计/看图」），帧率在帧率那一档和会话内面板单独显示。
- **iOS 换画质档会把帧率带回预设自带的那档**：`Preset.quality` 新增可选 `fps`，会话里换档沿用当前帧率；`Preset.match` 只比码率与分辨率上限（与桌面端 `matchPreset`、安卓 `Preset.match` 一致）。
- **文档里的画质档还是旧参数**：`docs/usage.md` 与 `docs/usage.zh-CN.md` 的画质面板一段改成「档位只决定分辨率与码率，帧率是单独一档（60 / 90 / 120）」。
- `PhoneSession.kt` 注释错字（「标准」改「均衡」）。

## v0.4.11-rc.21 — 2026-12-20

### 修复

- **一级菜单还有两个关闭**：rc.20 只把补位行收窄到主栏，可主栏本来就有右上角那颗 ×，于是顶上这条「关闭」与它并存。现在这一行整条去掉：收起菜单只走右上角 ×（鼠标已有指针、遥控器也走得到），二级页的返回仍只留标题左边箭头。
  - `android/.../ui/session/TvSession.kt`：`TvMenuPanel` 顶部的 `MenuListRow` 整段删除。
- **电视菜单里「音频」还压在一层折叠里**：电视上「屏幕按键」「手势说明」都不出现，「更多」展开后只剩「音频」一项，等于白点一次；菜单竖着空间本来就够。现在「音频」直接摆主栏（接在「键盘与输入」后面），一项都不剩时「更多」这一行连同展开一起消失。
  - `android/.../ui/session/PhoneSession.kt`：`MainMenu` 新增 `audioInMain`（默认关，手机端不变），`MoreMenu` 新增 `audio` 开关；电视打开菜单时传 `audioInMain = true`。

## v0.4.11-rc.20 — 2026-12-20

### 修复

- **二级菜单出现两个返回**：rc.18 为了「菜单里没有光标、点不到返回」在面板顶部补了一条返回行，rc.19 修好配色与光标后，二级页标题左边本来就有返回箭头，两条并存。现在这条补位行只在主栏出现（收起菜单）；二级页不再有，返回只留标题上那一个。
  - `android/.../ui/session/TvSession.kt`：`TvMenuPanel` 顶部的 `MenuListRow` 改成仅 `page == Page.MAIN` 时渲染（固定为关闭）。
- **「解锁屏幕」挂在「声音与音频」页里**：远程解锁要往对方那边输入密码，属于输入类动作，放在音频页里既不搭也不好找。现在移到「键盘与输入」页底部，声音页只留静音采集、音画同步与缓冲档位。
  - `android/.../ui/session/PhoneSession.kt`：解锁那一段从 `AudioCategoryPage` 抽成 `UnlockSection()`，改由 `KeyboardCategoryPage` 调用。

## v0.4.11-rc.19 — 2026-12-20

### 修复

- **电视上菜单一展开就是黑底黑字，根本读不出来**：面板底色原来是写死的深蓝黑常量，`Surface` 认不出它是主题色，`contentColorFor` 便原样退回根部的 `LocalContentColor`（Compose 默认黑）——于是面板里凡是没显式写颜色的文字（二级页标题、「视频与画面」里的分段名与编码格式这些）全成了黑字压深底。现在底色改用主题的 `surfaceContainerHigh` 并显式给 `contentColor`，底色、文字、图标一起由主题给，和手机端菜单同一套配色。
  - `android/.../ui/session/TvSession.kt`：`TvMenuPanel` 的 `Surface` 换成主题色 + 显式 `contentColor`，删掉 `TV_PANEL` 常量。
- **画质面板还留着分辨率和码率两排手调**：五档预设本来就带整套参数（帧率 / 码率 / 分辨率上限），再单列两排既能调出预设之外的组合、又把面板撑长。现在只留五档加一排帧率，分辨率与码率跟随档位（省流 / 流畅 / 标准 / 高清 / 原画）。
  - `android/.../ui/session/PhoneSession.kt`：`Quality` 去掉分辨率、码率两排 `QualitySeg`。
- **电视上按 Esc 就弹「是否断开」，键盘没法用**：有的电视盒子把键盘的 Esc 报成「返回」（`KEYCODE_BACK`），落到会话页的返回处理上就是断开确认框。现在电视端能操作的会话里，键盘的 Esc（真 `KEYCODE_ESCAPE`，或带字母键盘报上来的「返回」）一律当对方那边的 Esc 发过去；菜单、浮层开着时不动，遥控器的返回照旧退出会话，只看模式也不接管。
  - `android/.../ui/session/SessionActivity.kt`：`dispatchKeyEvent` 在鼠标右键转换之后先处理 Esc，新增 `fromLetterKeyboard()`。

## v0.4.11-rc.18 — 2026-12-20

### 修复

- **电视上接鼠标，菜单里没有光标、点不回、鼠标碰到球就卡**：电视没有触摸屏，键鼠是唯一操作手段，但悬浮球与菜单是 Compose 画的本机浮层，鼠标 hover 全落在底下的画面视图上——那边为了同时画对方的光标，一有鼠标就把系统指针换成「隐藏」，于是菜单里光标不可见、只能盲点；更要紧的是画面在「对方光标隐藏 / 锁了鼠标」时会抓住外接鼠标（pointer capture），抓住之后事件全部进 `onCapturedPointerEvent`（原始移动量），本机浮层收不到任何点击，菜单和返回就此点不动。现在：球的窗口范围交给 `RemoteView.pointerUiArea`，指针落在球上照常显示箭头；菜单展开期间整屏放系统指针，并且不再抓鼠标（收起后按需抓回去），菜单里既有光标也能点。
  - `android/.../ui/session/RemoteView.kt`：新增 `pointerUiArea` / `showSystemPointer` / `overUi()`，`onResolvePointerIcon` 只在「画面内且不在浮层上」时藏指针；`updateCapture()` 在浮层展开期间不抓鼠标，`showSystemPointer` 变化时立刻重算抓取状态。
  - `android/.../ui/session/PhoneSession.kt`：`MenuHandle` 新增 `onBounds`，球（offset / size 之内层）用 `onGloballyPositioned` 报出窗口坐标。
  - `android/.../ui/session/TvSession.kt`：把球的范围传给画面视图，菜单开合联动 `showSystemPointer`。
- **电视菜单展开后没有像样的返回入口**：主栏只有右上角一颗小 ×、二级页只有标题上的小箭头，鼠标在菜单里又没有光标，实际点不到。菜单面板最上面补一条「关闭 / 返回」：主栏上是收起菜单（等于再点一下球），二级页上退回主栏，鼠标、遥控器都够得着。
  - `android/.../ui/session/TvSession.kt`：`TvMenuPanel` 顶部加 `MenuListRow`（`Icons.Outlined.Close` / `Icons.AutoMirrored.Outlined.ArrowBack`）。
- **电视上没有「自适应分辨率」和「高分补屏」**：这两项的手机入口在设置页，电视端没有设置页，等于完全没有入口，虚拟补屏只能用默认 1920×1080、也没法开 2 倍屏。现在放进「视频与画面」页最上面两行，改了立刻重报尺寸（`QhandApp.updateSettings` 已有的 `pushAdaptive()` / `hidpiChanged()`）。
  - `android/.../ui/session/PhoneSession.kt`：`VideoCategoryPage` 加 `viewportToggles` 参数（默认关，手机端不变）。
  - `android/.../ui/session/TvSession.kt`：电视打开该页时传 `true`。

## v0.4.11-rc.12 — 2026-12-19

### 修复

- **合盖远程看视频时，进度条每隔一分钟自己冒出来**：被控端合着盖子用虚拟显示器时，防锁屏线程每分钟「碰一下本机」——这一下原来是塞一个鼠标移动事件进 HID，在本机看来跟真的挪了鼠标一样，全屏播放器一收到就把控制条勾出来（用户看到的就是没人碰它、进度条自己弹）。现在先只发 `IOPMAssertionDeclareUserActivity`：它把空闲计时归零，却是一个事件都不产生的系统调用，本机前台程序收不到任何东西；只有声明没成，或者屏已经锁上（锁屏之后声明不再重置空闲计时，还得靠鼠标事件）时才退回动光标。间隔也从 60 秒放宽到 240 秒——屏保默认空闲 10 分钟，仍有余量，被本机察觉的机会少四分之三。
  - `client/src-tauri/src/host/power.rs`：`wake_display()` 改为返回 `bool`（这次是否真的当作本机有人声明过；Windows 恒 `true`，macOS 上合盖无屏 `false`、两秒内重复 `true`、真声明成功与否按系统调用结果），`keep_running()` 按它的返回值和 `macos::screen_locked()` 分流：未锁屏只声明不动光标，已锁屏或声明失败才 `nudge_cursor()`；`KEEP_UNLOCKED_EVERY` 60s → 240s；`nudge_cursor()` 与常量的注释写明它是最后手段、副作用是勾出播放器控制条。

## v0.4.11-rc.11 — 2026-12-19

### 修复

- **能用的编码格式被一次卡顿永久踢掉，画质越用越低**：以前只要编码器连续失败几次，就会顺着 AV1 → HEVC → H.264 往下掉；控制端这边一旦哪个格式解不出来，还会把它从本机能力表里永久划掉——之后哪怕重连一次，也再不会用回那个格式。结果是偶尔卡一下、全程降到 H.264，得重启客户端才回得来。现在两头都改：
  - `client/src-tauri/src/host/pipeline.rs`：加 `produced` 标记和 `KEEP_CODEC_RETRIES`（3）——格式只要**编出过一帧**，之后卡住就只按同格式重建编码器，连着重建 3 次还起不来才降档；「累计失败就降档」那条路加了 `!produced` 前置条件。只有「建起来一帧都没出过」才走 AV1 → HEVC → H.264。
  - `client/src/lib/session.ts`：会话级 `deadCodecs` 记「这次连接里解不出来的格式」，`hello`（含断线重连）时清空；`onUndecodable` 不再改本机能力表，选码统一走 `decoders()`，排除的只是本连接里证实解不出来的那些。
  - `client/src/lib/video.ts`：解码判定从 2 秒 / 10 帧放宽到 4 秒 / 20 帧，首帧慢一点的大分辨率不再被误判成解不出来。
  - `client/tests/session.test.ts`：沙箱补 `deadCodecs`，新增覆盖重连后重新试回原格式。
- **Windows 虚拟显示器换尺寸时要重启一遍驱动**：驱动启用时读的是 `vdd_settings.xml`，以前每次只写当前这一个尺寸加几个常见分辨率，控制端换回上次用过的尺寸时驱动认不出来，就得重启设备重来一遍（中间黑一下）。现在把上次列过的尺寸带上（上限 48 个，超出的按「最近用过」淘汰），控制端换回这些尺寸当场热切。
  - `client/src-tauri/src/host/virtual_display/device.rs`：`settings_xml` 加 `known` 参数与 `MAX_LISTED`（48），`write_settings` 先把旧文件里列着的尺寸读出来（`listed` / `number`）再写；新增测试 `settings_keep_the_sizes_the_controller_used`。
  - `client/src-tauri/src/host/virtual_display/manager.rs` / `topology.rs`：新增 `virtual_size()`；屏已经走到要的尺寸（刚重启过驱动、或者 Windows 跟着换了模式）时立刻认下「实际生效」并 `bump()`，热切成功后同样立刻 `bump()`，控制端不用等 2 秒那一轮才发现尺寸变了，过场收得更快。

## v0.4.11-rc.10 — 2026-12-19

### 修复

- **点程序坞图标打开的控制台连不上中转服务器**：rc.9 接上了「点程序坞图标叫回控制台」，但只走到建窗口那一步（`open_console`），没走托盘「打开控制台」那条完整的路（`set_mode` → `switch_services`）——控制端服务（连中转服务器的那一半）还停着，窗口起来后一直显示连不上，得再回托盘点一次「打开控制台」才好。现在点图标和托盘菜单走同一条路：该启的服务先启起来，再开窗口。控制台本来就开着时不做多余动作（`switch_services` 只在模式真变了才启停）。
  - `client/src-tauri/src/lib.rs`：`RunEvent::Reopen` 分支从 `open_console(app)` 改为 `set_mode(app, Mode::Controller)`，注释写清两者的区别。

## v0.4.11-rc.9 — 2026-12-19

### 修复

- **Windows 换分辨率时先黑一会儿**：虚拟显示器驱动装好之后自适应分辨率能用了，但 Windows 那边换尺寸比 macOS 慢一大截——macOS 换的是虚拟屏的形状（下一帧就是新桌面），Windows 走的是 `ChangeDisplaySettingsExW` 热切：显示器先脱开再重新同步，桌面重排、采集链重建，头几帧往往还是黑的。而过场（那颗转着的球加上糊住的旧画面）在新尺寸第一帧上屏之后只再等 450ms 就散，正好散在这段黑上，用户看到的就是「调了半天、动画一闪就没了、然后黑一下」。现在按平台分档：Windows 上第一帧之后再等 1500ms 才散，整段过场至少亮 900ms（换得飞快时球也不会一闪就没），兜底从 8 秒放宽到 12 秒（被控端要等尺寸稳定 1 秒、躲过 1.5 秒冷却才热切，连着拖几下窗口就可能超过 8 秒）。macOS 仍是 450ms / 8 秒，一点没动。
  - `client/src/lib/session.ts`：新增 `RESIZE_SETTLE_WINDOWS_MS`（1500）、`RESIZE_MIN_MS` / `RESIZE_MIN_WINDOWS_MS`（260 / 900）、`RESIZE_GIVE_UP_WINDOWS_MS`（12s），以及 `hostIsWindows` / `resizeSettleMs` / `resizeMinMs` / `resizeGiveUpMs`；`showResizeHint`、`rebuildCaptureHint` 记下过场挂上的时刻（`resizeHintAt`），`onPainted` 按「同一尺寸稳满的时长」和「过场至少亮满」取长来收场。
  - `client/tests/session.test.ts`：沙箱里的 `window.setTimeout` 顺手记下延时（`delays`），新增两条——Windows 上第一帧之后等 1500ms，macOS 上仍是 450ms。
- **macOS 上点程序坞里的图标没反应，只能回菜单栏开控制台**：控制台开着但被最小化、藏在别的桌面空间、或者被别的窗口整片盖住时，点程序坞里的 Qhand 图标，系统走的是 `applicationShouldHandleReopen`，而这里没人接这一条——图标明明在，点下去什么都不发生。现在接上了：点图标就当「要控制台」，窗口还在就抬到最前，没了就重新开一个（和菜单栏里点「打开控制台」走同一条路，见 `open_console`）。平时仍只有菜单栏图标，控制台打开时才出现在程序坞里。
  - `client/src-tauri/src/lib.rs`：`app.run` 的事件匹配新增 macOS 的 `RunEvent::Reopen { .. } => open_console(app)`。
- **用远程桌面（RDP）登录 Windows 时，托盘里改不了中转服务器**：- **用远程桌面（RDP）登录 Windows 时，托盘里改不了中转服务器**：整台电脑的被控端只在控制台会话（物理屏幕前那个会话）里运行，托盘经命名管道找它，而管道按会话分开、服务只接受同一个会话的托盘（日志 `rejected a tray from another session`），所以 RDP 登录时在控制台里点保存只会看到「the Qhand service isn't reachable from this session」，保存设备同样存不下来。现在新增命令行 `qhand.exe --set-server <host:port> [--fingerprint <指纹>]`（以管理员身份运行）：直接写 `config.toml` 的 `server`、`server_fp`，服务在跑就停下来再启动，被控端按新的地址重新连上（正在进行的远程控制会断开，托盘留在原处）；服务没在跑、或者这台只是为当前用户安装时只改文件，下次启动生效。地址、指纹沿用控制台的检查规则（`config::ServerChoice::new`），写不进去时明说要用管理员运行。那条错误提示也改成告诉用户怎么办（到本机控制台会话里改，或者用这条命令）。
  - `client/src-tauri/src/winsvc/mod.rs`：模块说明的命令行表格补一行；`cli()` 新增 `--set-server` 分支（`set_server`：解析参数、检查地址与指纹、`config::set_server` 写盘、`restart_service_for_settings` 重启服务；退出码 0 改好了、1 参数不对 / 写不进文件 / 重启失败）。
  - `client/src-tauri/src/lib.rs`：`set_server_config` 连不上服务时的提示补上这条命令。
  - `docs/usage.md`、`docs/usage.zh-CN.md` 的「中转服务器」，`docs/architecture.md`、`docs/architecture.zh-CN.md` 的命令行表格与托盘/被控端管道说明，都写清 RDP 登录下的限制和这条命令。

## v0.4.11-rc.7 — 2026-12-18

### 修复

- **连接一直不成功时，过场动画上被叠了好几层同一件事的提示**：等画面的这段时间里，屏幕上同时有「球里那句正在连接 / 正在等待画面」、「叠加层再一个转圈 + 一句『还在等待画面…』」、等十来秒后又追加的一段长文案（「画面一直没来：被控端可能已锁屏、退出，或者采集被系统挡了…」），再加上顶部那列提示条（解锁失败、对方没有可采集的显示器）压在球上——同一件事被说三遍，人还以为连接早就失败了。更糟的是 iOS 与桌面端到点只是**把过场撤掉**，底下剩一块黑屏，既不说清也不断开。现在三端统一：
  - 等待期间屏幕上只留过场那颗球和它下面一句状态，同一时刻只有一条；提示条、诊断长文案、失败原因、重试次数都等第一帧真的上屏之后再摆（那时候才是用户能动手处理的）。
  - **真等不到就停掉这次连接**：iOS 新增连接看门狗（`AppModel.connectTimeout`，20 秒，从开始连起算，第一帧上屏或进入明确的失败 / 离线就撤表）；桌面端把原来的「首帧 8 秒兜底」从撤过场改成断开会话并上报新的 `connectTimeout`，由断开卡片给「重新连接」；Android 手机端在 `SessionStatus` 里同样到点 `session.close()`，给一次提示 + 「重试」按钮。超时判定与提示只触发一次。
  - **不再中途换说法**：删掉「等久了换成『还在适配，稍等…』」那一档（iOS `TurnMotion.lingerAfter`、Android `TurnOrb` 的 `slow`、桌面 `RESIZE_SLOW_MS` / `resizingSlow`），过场中间只留一句；「等太久就把盖层撤掉留一块黑屏」的两条路径（iOS `TurnMotion.giveUpAfter`、Android `TURN_GIVE_UP_MS` 的首次连接等待）一并去掉。
  - iOS `SessionOverlay` 只管「对方离线 / 失败 / 结束」，`SessionController` 在等画面期间连提示条一起隐藏；桌面端删掉球下那两条小字（上次断开原因、第几次重试）并在 `waitingFrame` 期间收起顶部提示列；Android 过场盖着时整列提示不摆，电视端因为换屏过场不常驻，`SessionStatus` 仍给一句状态。
  - 新增 `connect_timeout` 文案（中英文，三端齐备）；`client/tests/session.test.ts` 里那条「只挂慢与放弃两档」的断言按新设计同步为一档。

## v0.4.11-rc.6 — 2026-12-18

### 变更

- **macOS 的全屏回退为自绘沉浸全屏**：rc.5 把控制台交给系统的全屏空间，换来的是「鼠标碰到屏幕顶端，菜单栏连同标题栏滑下来盖住悬浮工具栏；碰到底端，程序坞弹出来挡住画面底部」——在全屏空间里能藏起菜单栏，程序坞不听。这一版把 macOS 改回自己撑出一个比屏幕大一圈的窗口，**全屏期间菜单栏与程序坞都不出现**，鼠标碰到屏幕上下边缘也不会把它们勾出来，画面四边始终是画面本身。
  - `client/src-tauri/src/fullscreen.rs` 的 macOS 分支按自绘方案重写：窗口比屏幕四周各大 24pt（`OVERSCAN`，躲开 macOS 27 上控制台窗口那圈约 16pt 的圆角），给 `TaoWindow` 加 `constrainFrameRect:toScreen:`（`allow_offscreen`）允许上边伸出屏幕，网页用 `inset_webview(24)` 在窗口里往里缩同样多、正好和屏幕一样大，再垫一层不接收鼠标、不进窗口菜单的黑底无边框窗口（`backstop`）挡住露出来的边；用 `NSApplicationPresentationOptions` 的 HideDock | HideMenuBar 藏系统 UI，退出时按进入前存下的原值（`SAVED`）恢复。进出全屏的入口收敛到 `set`，当前是否全屏记在 `ACTIVE` 原子变量里，由 `immersive()` 读出来给别处判断。
  - 红绿灯（窗口左上角三个按钮）：全屏期间不摆回、也不 `setHidden(false)`，`lib.rs` 里 `traffic_lights_now` 的闸改成 `fullscreen::immersive() || 窗口 styleMask 含 FullScreen`；退出全屏时恢复原 frame 并恢复按钮，随后 `settle_traffic_lights` 按 8/8/16/32/56/80/120/160/240ms 重放一次摆回设计位置（x=19 / y=29，标题栏容器 43pt），避免和窗口还原的动作打架把按钮切掉。
  - 全屏状态仍由后端上报：`report_fullscreen` 在窗口 `Resized` / `ScaleFactorChanged` 里先看 `fullscreen::immersive()`，判断变了就发 `window-fullscreen`；控制台在全屏里被关掉时，`on_console_destroyed` 调 `fullscreen::reset(app)` 把显示选项和窗口状态收回去，不留一个藏起来的菜单栏。
  - `sync_notch` 继续把刘海高度写进 `--fullscreen-top`，网页内容放在它下面；`menu.rs`、`App.tsx`、`tauri.ts`、`SessionView.tsx`（`KEEP_NEAR` 的说明）以及 `docs/usage.md`、`docs/usage.zh-CN.md` 里讲全屏的那句描述与注释同步改成自绘方案。
  - **取舍**：窗口的摆放、圆角、刘海、标题栏容器高度、红绿灯位置都要自己跟系统对齐（这一版已按 macOS 27 实测值对齐），换来全屏期间上下边缘不弹菜单栏和程序坞。Windows / Linux 的自绘全屏路径不变。

## v0.4.11-rc.5 — 2026-12-18

### 变更

- **macOS 的全屏改用系统的全屏空间**：以前是自己撑出一个"比屏幕还大一圈"的窗口——四周外扩 24pt 躲窗口圆角、垫一层黑底挡住露出来的边、用 `NSApplicationPresentationOptions` 藏菜单栏和程序坞、手动把三个红绿灯藏起来，再给网页内缩 24pt。这套做法要跟系统一样一样对齐：圆角、刘海、标题栏容器高度、红绿灯位置、多显示器、调度中心里的窗口列表，一处没对上就是画面被切一块（这一版之前"窗口拉满、红绿灯被切掉"就是窗口顶比屏幕顶高 24pt、按钮又摆回窗口顶端 19pt 导致的）。现在控制台窗口直接进系统的全屏空间（`set_fullscreen(true)`），窗口怎么摆、菜单栏和标题栏怎么收、退出后回到哪个位置，全部交回 AppKit。
  - `client/src-tauri/src/fullscreen.rs` 的 macOS 分支只剩两件事：切系统全屏，以及告诉网页刘海那一条有多高（`--fullscreen-top`，内容放到它下面）。`OVERSCAN`、垫底黑窗口、`allow_offscreen`（给 `TaoWindow` 加 `constrainFrameRect:toScreen:`）、`inset_webview`、`reset` 都删掉了；控制台在全屏里被关掉时由系统收走那个空间，不再需要手动恢复显示选项。
  - 全屏状态改成由后端上报：`lib.rs` 新增 `report_fullscreen`，在窗口 `Resized` / `ScaleFactorChanged` 里读一次 `styleMask` 的 `FullScreen`，和上次不同就发 `window-fullscreen`（带上"现在是不是全屏"）。点绿色按钮、用菜单里的「进入全屏幕」都不经过界面，以前界面只监听得见"退出"，进全屏时自绘的标题栏还画着、和系统的标题栏重复一条；现在进出两个方向都走这一条通道，界面把两条栏一起收起来，同时按刘海留边。`traffic_lights_now` 也不再在系统全屏期间把红绿灯摆回窗口顶端。
  - Windows / Linux 不变：那两个平台的无边框窗口要自己全屏（`set_fullscreen` 加暂停窗口边缘的拖动改大小），前端仍按窗口尺寸变化判断有没有退出全屏。为此判断"本机是什么系统"抽到 `client/src/lib/os.ts`——backend 一开头就要用它，放进 `platform.ts` 会和 `api.ts` 互引成环。
  - **取舍**：系统全屏里鼠标碰到屏幕顶端，菜单栏会连同窗口标题栏滑下来盖住悬浮工具栏；碰到底端，程序坞会弹出来挡住画面底部。在全屏空间里能藏起菜单栏，但程序坞不听（macOS 27 上窗口代理回答 HideDock、直接设 App 的显示选项、再加 DisableProcessSwitching，碰到底端照样弹出）。换来的是窗口行为全部由系统负责：退出全屏回到原来的位置大小、多显示器、调度中心、切到别的程序都正常。

### 修复

- **macOS 上每次读「记住的解锁密码」都弹钥匙串授权框，点「始终允许」也不管用**：根因是钥匙串条目的访问控制绑在应用的代码签名身份上，而分发包用的是自签名证书（`spctl` 判 rejected、没有 TeamIdentifier），条目又是上一次签名时建的，securityd 每次解密都对不上可信应用，于是同一个进程两分半内被连问两次。现在不再用系统钥匙串：解锁密码加密存在 `config.toml` 旁边的 `credentials.json` 里——密钥由本机标识（macOS `kern.uuid`、Linux `/etc/machine-id`）经 HKDF-SHA256 派生，密码用 AES-256-GCM 加密、AAD 绑被控端公钥，Windows 那条路照旧交给 DPAPI；目录 700、文件 600，先写临时文件再改名。
  - 新增 `client/src-tauri/src/credentials/`（`mod.rs` 库存取、`machine.rs` 机器标识、`legacy.rs` 搬家、`commands.rs` 四个命令的门面），删掉 `src/keychain.rs`；`unlock_store` / `unlock_load` / `unlock_has` / `unlock_forget` 的名字与参数不变，前端逻辑零改动，`unlock_has` 依旧不取明文。
  - **老数据一次性搬家**：库里没有这一条时才去老凭据库读（macOS 上这一次还会弹最后一次授权框），读到了写进新库再把旧条目删掉；写失败就留着，下次接着搬。换机器、机器标识变了、文件被改过导致解不开时，当成「没记住」并清掉那一条，让用户再输一遍，界面不会一直显示「已保存」。
  - **安全级别如实降一档**：从「钥匙串 ACL 绑定签名身份」降到「文件 600 + 加密，密钥跟着本机标识走」，与 `config.toml` 里身份私钥同档——本机同一个账户下的程序能解开，但换台机器、被拷走的备份都解不开。认得文件里的 `version`，读到新版本写的文件就报错、不覆盖。
  - `keyring` 依赖留一个版本专供搬家（`legacy.rs`），下个版本就能删；加密复用依赖树里已有的 `ring`（HKDF + AES-256-GCM），没有新引 `aes-gcm` / `hkdf`。设置页那两句文案（中英）改成「本机加密存储」，`docs/` 里讲凭据库的四处说法同步改正。

## v0.4.11-rc.4 — 2026-12-17

### 变更

- **删掉「按地址直连」**：填对方 IP + 端口那条路整条移除——它和经中转服务器协商后的打洞直连重复，而对方机器上要自己开好 `[direct].port`、放通防火墙、再对着系统把控制码和配对码捋一遍才可能连上，实际用不上。现在只剩一条路：经服务器交换地址，能打洞就走直连，打不通走中转。随之移除的：
  - 后端：`crates/qhand-link/src/direct/manual.rs` 整个文件（`ManualTarget`、`ManualCreds`、`ManualGate`、指数退避与锁定），`DirectHub` 的 `set_manual` / `manual_addrs` / `arrive_manual`，`host` 里的 `manual_gate` 与 `ManualAccept`，`net.rs` 里 `manual_addrs` 与固定端口那条连接路径；`direct::bind` 不再有「固定本地端口」这个参数与回退分支，端口一律由系统分配（打洞不依赖固定端口）。
  - 配置：`[direct]` 段整个去掉（`accept` / `port` 两项都没有了），打洞本来就是默认行为；`SettingsSnapshot`、设备列表、状态里的 `direct_addrs` 一并去掉。
  - 设置页：控制器那边不再有「对方地址」输入与「直连」方式切换，被控端那边不再有「允许按地址直连」开关和端口行；前端 `Session`、`Recent`、`SavedDevice`、`ConnectOptions` 里的 `direct` / `address` 字段清掉，`forgetDevice` 只按控制码认设备。
  - Windows 服务模式：`ToAgent::SetDirect` 与命名管道里的直连分支删除。

### 新增

- **本机偏好落盘，关掉控制台再开还在**：控制台窗口是隐私模式建的，`localStorage` 跟着窗口一起没，所以「连接默认」里的帧率 / 画质预设 / 编码格式、界面上的那几个开关、悬浮球拖到的位置，以前每次重开都回到默认。现在桌面版把这些写进 `config.toml` 旁边的 `prefs.json`（建窗时由后端注入 `window.__QHAND_PREFS__`，前端照旧同步读，首帧之前就有值，不用等异步 `invoke`；改一项调 `prefs_set` 整份重写），网页版没有这条通道，仍走 `localStorage`。

## v0.4.11-rc.3 — 2026-12-17

### 修复

- **按地址直连时根本没有地方填控制码，对方不记得本机就只能报「缺少控制码」**：直连分支以前只画「对方地址」和「配对码」两栏，六格控制码只在「控制码」方式下才渲染，而且 `connect()` 里写死 `openSession("", …)`——码既没地方输、也没往后端送。后端 `direct/manual.rs` 的 `ManualCreds::resolve` 在对方记着本机公钥时走 `ManualAuth::Known`（不用码），不记得时要求「控制码 + 配对码」，于是这条路只有碰巧对方记着才走得通。现在六格控制码抽成一个 `codeField` 两种方式共用（粘贴、退格、方向键那套处理只留一份），直连的填写顺序是 对方地址 → 控制码 → 配对码，`connect()` 改成把 `code` 一起传下去；「连接」按钮的可用条件仍只按地址判断，码留空照样能点。
- **直连设备被误当成经中转的会话记下来**：`actions.ts` 里保存会话（`sessionRef`、`rememberSession`）用了原始 `code`，直连时会把码一起写进设备列表，之后再点这台设备就变成按控制码经中转连。改成直连会话的 `code` 记空，`findDevice` 也按空码去找地址匹配的那一台。

### 变更

- 「控制码」下方多一句说明（中英各一套）：对方已经记着本机时可以空着。

## v0.4.11-rc.2 — 2026-12-17

### 修复

- **按地址直连的端口每次都变，路由器映射根本配不住**：直连用的也是 QUIC endpoint，以前一律 `bind((Unspecified, 0))`，端口由系统临时分配——重启一次换一个，只能每次去路由器上重新映射。现在 `[direct]` 多一个 `port`（默认 `4433`），`qhand-link` 的 `direct::bind` 先按这个固定端口绑，绑不上（被别的程序占了）才回退系统分配并打一条 warn；`LinkConfig` 新增 `direct_port`，被控端建 endpoint 时带上它，所以设置页列出、对方要填的都是同一个端口。`port = 0` 保留老行为。
- **连上之前根本看不到端口号**：端口以前只从被控端 endpoint 的 `local_addr()` 里来，而地址列表只在「允许按地址直连」开着、被控端在跑的时候才有——想在路由器上先做映射，手上没有任何数字可用。现在端口是配置项，设置页常驻显示、可直接改，不用等连上或等被控端在跑。
- **改了「允许按地址直连」必须重启才生效，Windows 上还常常点了「仍然开启」也打不开**：这一项以前只在被控端启动时读一次（`host::run` 拿一个 bool），`apply_setting` 里也没有它的分支，所以面板上拨开了、配置文件也写了，实际那个 `ManualAccept` 还是关着的，只能重启——而重启前地址列表必然为空，看起来就是「怎么点都打不开」。Windows 还有一种更彻底的情况：为所有用户安装时 `config.toml` 在程序目录里，托盘进程没有写权限，`settings_set` 写文件直接失败、开关当场弹回去。现在三处一起改：
  - `host::run` 改成接一个 `watch::Receiver<bool>`，`ManualAccept::enabled` 换成 `AtomicBool`、新增 `set_enabled`，`DirectHub` 加 `set_manual`——配置一变，被控端在跑着的时候直接开/关，不重启、不断已有会话，地址列表同步刷新。
  - `config::apply_direct()` 由 `apply_setting` 里新增的 `direct_accept` / `direct_port` 分支调用：开关立刻生效；端口变了重建一次 link（被控端重连一次，好让新端口真的用上）。
  - Windows 服务模式下面板改这两项改走命名管道（`ToAgent::SetDirect`），由服务里的被控端写文件并马上应用，托盘不再自己去写程序目录。

### 变更

- **设置页的直连一段**：端口变成可编辑的一行（1024–65535，回车或点「保存端口」生效），下面的说明从「要重启被控端才生效」改成「开关马上生效」，并点明路由器只需给这个端口做一次 UDP 映射。

## v0.4.10-rc.15 — 2026-12-16

### 修复

- **托盘「设置…」第一次点，窗口闪一下就只剩红绿灯，得再点一次才出来**：这只小窗口以前要等前端那句异步 `take_pending_settings` 回来，才知道自己是「只改设置」的那只——可窗口在那之前早就显示了，第一帧就是空控制台；等标记回来界面切成「只改设置」时面板又还没挂上，于是露出一只只有红绿灯的空壳，再点一次托盘（走 `menu` 事件）面板才补上来。现在分三处堵住：建窗时把 `settings_only` 直接注入成 `window.__QHAND_SETTINGS_ONLY__`，`store` 初始化就按它摆好第一帧（面板同时直接展开，不再绕 `settingsSignal` 转一手）；这只窗口建出来先 `visible(false)`，等网页首帧（`console_ready`）再显示，露出来就是最终画面；另外挂一条 1.5 秒的兜底显示，网页万一没上报首帧也不会把窗口永远藏着。控制台仍是一建好就显示。
- **设置窗口的红绿灯几乎贴住面板上边**：这只窗口没有标签栏，顶上只有一条留给拖动的空白（`.settings-grip`）。空白从 40px 加到 56px，并给设置窗口单独一组红绿灯位置（`TRAFFIC_LIGHT_INSET_SETTINGS`，圆心 28px），正好居中在这条空白的正中，上下都留出余量。
- **小窗口里点「打开控制台」可能不换尺寸**：`take_pending_settings` 以前顺手把 `settings_only` 也 swap 成 false，界面已经按设置窗口渲染、后端却记成普通窗口，`promote_settings_window` 便不再动手。现在这个标志只由窗口关闭（`on_console_destroyed`）和换回控制台两处重置。

### 变更

- **Windows 上从托盘打开的设置页去掉了背后那块底板**：窗口在 Windows 上本来是透明 + DWM 材质，而 `.settings-layer.in-window` 又给整窗铺了一层 `--bg` 实色，于是面板外多出一圈同色、没有任何内容的边，看着像「先开了一只空窗口再把设置塞进去」。现在 Windows 上一律不铺底板（`html.os-win .settings-layer.in-window` 透明），只留设置面板自己浮着。

## v0.4.10-rc.14 — 2026-12-16

### 修复

- **「解锁密码」「忘记」「清除」这几个按钮上的字看不见了**（本次反馈的位置）：设备行密码区那几个胶囊按钮用的是 `.chip-btn.accent`，底色 `var(--brand)` 在深色主题下是白金属渐变（`#faf9f6 → #dedcd6`），而文字色还写死着 `color: #fff` —— 白字压白底，对比度只有 1.05:1，等于没写。现在改用 `--on-brand`（近黑），白金属底上 18.7:1；图标和 hover 态同样改成 `--on-brand`，并补上禁用态（不再靠 `opacity: 0.55` 把字一起淡掉，改成实心灰底 + `--text-3`）。全仓排查后，同一成因的按钮只有这一处。
- **浅色主题下头像块和过场球里的字会整块消失**：`.avatar`（#171717）、`.turn-orb`（#16161c）这类容器底色是写死的深灰、不随主题变，文字色却跟着主题走。深色主题下侥幸能读，切到浅色主题 `--text` 变成近黑，就成了深底深字（1.05:1）。新增 `--on-dark` / `--on-dark-2` 两个 token（语义是「容器恒深、字恒浅」，两套主题共用同一组值），`.avatar`、`.turn-orb` 以及球内的尺寸、标签、进度文字统一改用它们。

### 变更

- **守则检查器补了两道拦网**：`check-design.mjs` 新增「品牌底文字」与「固定深底文字」两项检查。前者把凡是自己铺 `var(--brand*)` 底的规则，按 brand 两端较差的一端算文字对比度、AA 不达标即失败；后者拦「底色写死成深灰、文字却用 `--text*`」的规则（浅色主题下必然翻车），已给浅色主题单独铺底色的选择器（如 `.orb`）自动排除。两项都进了 `--strict` 的退出条件。

## v0.4.10-rc.13 — 2026-12-16

### 修复

- **托盘「设置…」只是想改设置，却先甩出一整只控制台**：这条入口以前一律先 `open_console()` 把控制台叫到前面，再在它上面展开设置面板——改一项设置得先绕开一整只控制台，关掉面板之后控制台还留在那儿，等于点一下设置反而多了一个窗口要收。现在分两种情况：控制台本来就开着，仍然是在控制台里展开面板（和 Command+, 一致）；控制台没开着，只开一只放得下设置面板的小窗口（1000×740，只画面板，不画标签栏和连接页），关掉面板（×、Esc、红绿灯）就直接关窗，不会再退回控制台。后端用 `AppState::settings_only` 记住「这一次的窗口只是为了改设置」，`take_pending_settings` 的返回值从布尔改成 `"settings-only"` / `"console"`。
- **小窗口开着时点「打开控制台」不能没反应**：这只小窗口和普通控制台用的是同一个窗口 label，所以从托盘点「打开控制台」时得把它换回来。现在 `promote_settings_window()` 先把窗口放回控制台尺寸、居中，再发 `settings-only-changed(false)` 让界面收起面板、露出标签栏和连接页。

## v0.4.10-rc.12 — 2026-12-16

### 修复

- **打开「我的设备」就弹钥匙串授权框**：设置面板那段 effect 为了在密码框旁标出「已存密码」，逐台设备调 `loadPassword()` 去取明文，而取明文要走 `kSecReturnData`，钥匙串按 ACL 当场询问授权，设备多就连着弹几次框。现在后端新增 `unlock_has` 命令，macOS 侧用 `ItemSearchOptions` 只取属性（`load_attributes(true)`、`load_data(false)`、`load_refs(false)`、`limit(1)`），`SecItemCopyMatching` 返回 -25300 就当作没存过，全程不碰密码内容、不触发授权提示；Windows / Linux 侧复用 `load()` 判断有无。前端 `unlock.ts` 多出 `passwordStored()`，设置面板改用它——只看存没存过，不再顺带取明文。
- **点了「始终允许」下次出新包还是弹**：条目本身没问题，是分区列表认不出新包。A1 自签证书没有 TeamIdentifier，partition list 只能按 cdhash 记人，历史 6 条 cdhash 全对应旧包，本次的包一换 cdhash 就失配，旧授权对新包无效，于是照问不误。这一版从源头不再去要明文，弹窗自然不再出现；后续若要彻底消掉 cdhash 失配，得换带 TeamIdentifier 的签名。

## v0.4.10-rc.11 — 2026-12-16

### 新增

- **托盘菜单直达设置**：托盘菜单多了「设置…」，点了把控制台叫出来并停在设置面板上；控制台已经开着就直接跳过去。改一项设置不用再「开控制台 → 找齿轮」。被控端不跟着模式启停，点它不会断开正在连着本机的控制端。
- **「谁在控制本机」直接写出控制端地址**：设置面板那一栏原来只把 IP 塞在悬停提示里，现在紧跟在电脑名后面常显（等宽字，太长省略），和手机端「共享本机」页的写法一致。IPv4 经服务器的 IPv6 套接字看过来是 `::ffff:192.168.1.20` 这种映射写法，按 IPv4 写出来；真的 IPv6 照原样。

### 修复

- **更新装好后没把自己拉起来**：换包本身是成功的，挂在 `after_exit` 脚本的 `open` 那一下——刚换过 App，LaunchServices 有时还没认出新包，`open` 失败就再没人拉，于是更新完成、进程全没了（rc.10 在本机撞上的就是这个）。现在 `open` 失败等两秒重试、最多三次；`open` 返回成功也不代表新版本站得住（起来后自己退出同样返回成功），3 秒后回看一眼进程，没起来就直接跑包里的可执行文件兜底。全程记在 `~/Library/Logs/Qhand/update.log`，兜底那一份的输出在同目录的 `launch.log`，下次能直接看到退出原因。

## v0.4.10-rc.10 — 2026-12-16

### 新增

- **双栈打洞、连接路径可选**：控制端连上来之后画面走直连还是中转，以前只能等它自己挑，出了问题也看不出为什么。这一版把候选地址按 IPv4 / IPv6 分开报，两条栈并行打洞、择优取用，握手时把每一轮的探测结果带回来（`HostMsg::PathReport`，`RouteStats` 里记 state / round / 两侧观测到的地址族 / 两条路径的耗时）。控制端多了三档选路偏好——自动、优先直连、仅中转（`RoutePolicy`，存「连接默认」里，只影响此后发起的连接与重连，不打断当前会话）；会话里连接按钮旁出路径标记，点开看每一轮探测和延迟对比，直连不稳自动退回中转。
- **网页控制台的设置面板同步这套偏好**：网页版不单独实现，直接吃 `client/dist` 的构建产物，选路偏好与桌面端一致。

### 修复

- **量不到布局尺寸时把 NaN 当成尺寸报给被控端**：`measureViewport` 原来用 `w <= 0 || h <= 0` 判断「没量到」，没上页面时读到的是 `NaN`，`NaN <= 0` 为假，NaN 就一路报给被控端去建屏。改成 `!(w > 0) || !(h > 0)`，量不到就交给 `measureWindow` 兜底。
- **首连时「自适应分辨率」开关比尺寸先到**：尺寸要过一帧级的安静期才发，开关却当场发，被控端先按默认 1080p 建屏、收到尺寸再重建一次，画面会跳一下。现在开关搭在首报尺寸之后发。
- **`pushViewport` 的 `force` 把测量零头也放了过去**：`force` 本意只放行「尺寸一点没变」的重报，实现在 `hysteresis` 之内的零头同样放行，与注释相反，分辨率会在窗口尺寸与画面尺寸之间来回跳。收成只认完全相同。
- **网页版设置面板一直挂着「正在读取设置…」**：那句加载提示的判断只看「没读到」，而网页版根本没有本机设置这一份（`api.settings` 为空），永远读不到，于是常驻。改成有这份设置却没读到才提示，并在网页版的「连接默认」里补一句：这里的直连指中转服务器与被控端之间直连，浏览器到服务器这一跳始终经过服务器。

## v0.4.10-rc.6 — 2026-12-15

### 新增

- **「谁在控制本机」四端可见、可以单独断开**：被控端此前只有"断开所有控制端"一条路，看不到到底是谁连着自己。现在被控端会话多了一条按会话断开的命令通道（`HostCmd::KickSession`，Windows 服务里的被控端经 `winsvc/ipc.rs` 同样接通），只断指定那一个：不换密钥、其它控制端照常连着、不用重连。界面三套都改成醒目状态卡——桌面控制台设置面板「被控行为」第一排、Android 与 iOS 的「共享本机」页：有人控制时整块转警示色，逐行列出控制端电脑名与 IP、安全码，每行各带「断开」；多于一个时另给「全部断开」（仍走原来的 `kickAll`，换密钥、全部下线）；没人控制时只留一句空闲文案。名单只取端到端握手确认过的会话，服务器看到但未认证的连接不显示。

- **托盘显示配对码，点一下复制**：托盘菜单里控制码下面多一行配对码，点它直接复制；被控端还没起来时这一行改为说明"被控端启动后显示"。

### 变更

- **控制码、配对码统一由被控端状态给出**：设置面板不再自己推算，打开时向 Rust 取一次，之后跟着 `host-codes-changed` 走——换了控制码、配对码变了，面板上的码跟着变。
- **设置面板改成画面正中悬浮层，托盘精简到 5 项**：`SettingsHost` 常驻挂载，修掉全屏/专注模式下 `Cmd+,` 打开设置没反应；浮层居中、`×` 与 Esc 关闭、遮罩只吞点击不关闭；分组按作用域标注本机/远程/共用；托盘 926 行减到 455 行，只留状态行、控制码、权限告警、控制台、退出；控制台里的「切换为被控端」入口移除。

### 修复

- **权限查询重复跨进程唤醒**：被控端连着控制端时，同一份屏幕与辅助功能授权被两个 2 秒循环各查一遍（实测一分钟 `TCCAccessRequest` 59 次、`SMAppService` 28 次）。现在权限查询合并成一份 5 秒快照复用，登录项轮询从中拆出来单独 30 秒一次，合盖远程时不再白拦着 CPU 睡深。

## v0.4.10-rc.3 — 2026-12-13

### 变更

- **工具条改回网页实色，其余玻璃保留**：原生玻璃工具条在 8GB 机器上与网页层逐帧对位，弹出收起仍有观感代价，这次只关工具条这一条（`glass.rs` 的 `mac::NATIVE_BARS` 与 `nativeBar.ts` 的 `NATIVE_BARS` 成对置 false），会话浮条、沉浸工具条、弹出窗口顶栏回到网页实色面板；标签栏玻璃、标题栏原生按钮、玻璃悬浮球三条链路的开关不动。后端同时把标题栏按钮的门控拆出来（新增 `mac::NATIVE_TITLE_BUTTONS`，`glass_title_buttons_sync` 改看它），多屏总览、收起、设置、新建标签四颗按钮不再被工具条开关连带关掉。
- **工具条图标统一成玻璃那套造型**：工具条回到网页渲染后，图标仍是手绘 SVG，与标题栏那排原生 SF Symbol 摆在一起造型对不上。现在 `Icons.tsx` 里 43 个带 `data-sym` 的图标全部按对应的 SF Symbol 造型重绘（含盾牌、电源、滑杆、麦克风、出框箭头等形状细节），网页渲染与原生渲染看到的是同一套轮廓；品牌图标（Apple / Windows / Android / Linux）与 Windows 窗控没有对应符号，仍保留原手绘造型。

### 修复

- **工具条弹出时先闪一版旧实色、再变成玻璃**：上一版为压住弹出卡顿，在 0.2s 滑入动画期间直接跳过原生同步，于是动画全程网页那条实色工具条先滑进来，等动画停稳才切成原生层。现在过渡期间照常逐帧跟随；`glass_bar_sync` 改为返回内容视图是否本次新建，前端只有在新建那一帧才补发一次内容，动画期间不再每帧重推内容，既不闪旧版也不会把主线程打满。

## v0.4.10-rc.1 — 2026-12-13

### 修复

- **工具条的电源按钮又变成橙色了**：电源按钮挂的是 `.tb-btn.on`，而 `.tb-btn.on svg { color: var(--hot) }` 是给「正在共享」这类状态位用的强调色，于是电源按钮一进菜单展开态就被橙色顶掉红色。现在电源按钮单独用 `.tb-btn.power` 类，红色 `--danger` 恒定，菜单展开态（`.on`）和悬停（反白红底）都不再被 `--hot` 覆盖。
- **原生工具条的图标发灰发暗、看不清**：图标是 SF Symbol 的 hierarchical 渲染，次要层被系统压到 50% 不透明度，用次级文字色去着色，主层只有 5.5:1、次要层掉到 2.8:1。现在图标单独用一档 `--icon`（深色外观纯白、浅色外观 #17171a，工具条下的文字仍是 `--text-2`），原生侧再兜一层可读性下限（`glass.rs` 的 `icon_contrast_floor`：深色外观最暗通道不低于 235/255、浅色外观最亮通道不高于 24/255，只往更清楚的方向推）。检查脚本把 `--icon` 纳入对比度组合。
- **点开后的菜单不需要玻璃**：弹层不再挂原生材质（`Popover.tsx` 去掉 `useNativeGlass` 与 `.native`），改成系统的「关于本机」那种实底面板——整块 `--pop` 铺满、1px 常规描边、一层中性投影，没有任何透光。
- **专注模式下悬浮球消失、再也叫不回工具栏，只能关窗口**：原生那颗球由 `orb_sync` 摆位，而收球（`visible=false`）挂在 `onToggle` 的 effect 清理函数上——父组件每次重渲染都传一个新箭头函数，于是每来一帧统计球就被藏一次，回写位置的 layout effect 又不会跟着跑，球再也不出来。回调改走 ref、effect 只依赖挂载，清理函数只在真正卸载时收球。

### 变更

- **工具条与标签栏的图标补齐 SF Symbol**：原生玻璃层只能画 SF Symbol，此前 `IconSettings`、`IconServer`、`IconSearch`、`IconInfo`、`IconHistory`、`IconCopy`、`IconPencil`、`IconArrowRight`、`IconSwap`、`IconKeyboard`、`IconType`、`IconVolume`、`IconVolumeOff`、`IconMic`、`IconMicOff`、`IconBolt`、`IconCpu`、`IconTouch`、`IconTrackpad` 只有手绘 SVG，走到原生工具条时只能退回网页渲染。现在这些图标都带上 `data-sym`（gearshape / server.rack / magnifyingglass / info.circle / clock.arrow.circlepath / doc.on.doc / pencil / arrow.right / arrow.left.arrow.right / keyboard / textformat / speaker.wave.2 / speaker.slash / mic / mic.slash / bolt / cpu / hand.tap / rectangle.and.hand.point.up.left），标签栏的 `IconPlus` / `IconGrid` / `IconClose` / `IconWarn` 也补上，新增按钮一律按这个约定走。
- **标题栏/标签栏的图标按钮改成玻璃底**：多屏总览（`.title-btn.grid`）、工具栏显示/收起（`.title-btn`）、新建标签（`.tab-add`）、关闭标签（`.tab-close`）原来悬停时铺一块 `--surface-3` 实色，现在是 macOS 工具栏那种圆角玻璃底——常态一层极淡的半透明层 + 1px 细外描边 + 上沿 1px 高光内描边，悬停整体提亮一档，开启态（`.on` / `aria-pressed="true"`）底色再高一档且描边更清楚，按下时高光换成一道浅内阴影（凹面）。材质收在 `:root` 的 `--glass-btn` 一组变量里，深浅色各一套；按项目规范不用 `backdrop-filter`，降低透明度 / 提高对比 / Windows 高对比三种情况下退回实底或系统按钮面。
- 品牌图标（Apple / Windows / Android / Linux）与 Windows 专用窗控保留手绘 SVG：前者没有对应 SF Symbol，后者只在 Windows 平台出现。

## v0.4.6-rc.11 — 2026-12-07

### 修复

- **桌面端首次连接不按窗口建屏、要切一下自适应分辨率才对齐**：连上之后除了重报窗口尺寸，把「自适应分辨率」开关也一并报一次。以前这个开关只在画质设置变化时跟着发，首次连接画质没变就不发，被控端（macOS 补屏）不知道控制端开着它，一直按默认 1080p 建屏，得在画质面板里切成手动再切回自动才按窗口对齐。

## v0.4.6-rc.7 — 2026-12-06

### 新增

- **安卓横竖屏切换加过渡动画**：转屏瞬间画面先收暗再展开（alpha 0.08→1、缩放 0.972→1），中央浮出一枚轨道 orb —— 内外两圈弧环反向旋转，中间是目标方向图标，下方一行「适配中」，不再硬切。
- **安卓远端锁屏时给出解锁入口**：对方屏幕锁着时底部浮出品牌蓝实心胶囊「对方的屏幕锁着 / 解锁」，一点即发解锁请求；发失败那条提示也换成实心「重试」按钮；对端解锁后胶囊自动收起，不再一直挂着。
- **桌面端解锁提示条移到画面顶部**：对方屏幕锁着时的「解锁」条从画面下方挪到顶部，和连接、分辨率那些提示排成一条竖列，不再压在画面上；右侧加了 ✕，关掉后本次连接内不再出现。锁屏时主动提示并给实心解锁按钮，失败只有被拒绝或超时才给「重试」，对端并未真的锁着时不再催。
- **iOS 会话状态条增加独立解锁行**：解锁提示单独占一行，玻璃底加胶囊按钮，与桌面端同一套状态规则。
- **桌面端转屏过场图标按目标方向指**：过场球中心的图标改成跟着本次目标分辨率走，往横屏切就指横屏，与安卓、iOS 的转屏过场一致。

## v0.4.6-rc.6 — 2026-12-05

### 修复

- **移动端横屏悬浮菜单改回多排**：iOS 会话状态条展开后回到「信息行 + 按钮行」两排，按钮恢复竖排图标加小字、状态条最宽回到 560，不再在 iPad / 横屏把统计、图标按钮挤进同一条；安卓状态 HUD 恢复 FlowRow 多排折行，不再单行横滑把后面几项藏到屏幕外。
- **竖屏连上来字只有横屏三分之一大**：被控端 macOS 建虚拟屏时，点宽不够就退回 1 倍、点数直接取上报像素，1260×2328 的竖屏因此变成 1260 点的桌面。现在点宽不够会按比例把点宽抬到 HiDPI 门槛（长宽比不变），竖屏 1260×2328 → 点数 716×1322、帧缓冲 1432×2644，字回到和横屏一个量级。
- **HiDPI 门槛从 1000 点下探到 716 点**：逐档建虚拟屏实测，点宽 716/718/720/760/800/1260 系统都给 HiDPI，710/700/690/680/640/603 全部退回 1 倍（旧值来自当年只试过的 800 与 1000 两档）。
- **抬完超 4K 的极端长条屏仍退回 1 倍**：不抬门槛会让长边超过 4096 像素时，宁可字小也不给手机一块硬解不动的屏。

## v0.4.6-rc.4 — 2026-12-05

### 变更

- **iOS 会话信息栏宽屏并成一行**：状态点、设备名、运行统计与按钮排在同一条里——按钮只留图标、设备名按剩余宽度让位，一行装不下先收起分辨率与直连/中转，再退回「信息行 + 按钮行」的两行形态，绝不换行、绝不把状态条顶出屏幕；状态条最宽由 560 提到 900，iPad 与横屏不再白占一行。
- **安卓状态 HUD 改成单行横滑**：九项信息不再用 FlowRow 折成两三行，与 iOS、网页端同一策略（超宽横向滑动、不折行）。
- **移动端去掉「自动旋转」开关**：方向完全交给系统方向锁判断，工具栏的旋转按钮按下时临时把支持方向压到目标方向、随后恢复。

### 修复

- **竖屏可用区左右让开机身 R 角**：上报给被控端的可用区左右再各收 `min(12, 视图宽×3%)`，圆角屏竖屏时画面左右不再被机身圆角切掉。
- **补屏虚拟显示器 HiDPI 画面发糊**：模式选择改为先按点数 + 像素精确匹配、找不到才退回只按点数；显示器序列号按规格（宽、高、HiDPI）派生，避免旧序列号把 1 倍模式表套到新屏上；点数不足 1000 时按 1 倍建屏、点数取上报像素（一像素对一像素，不放大插值）；单边上限由 2560 提到 2880。
- **连接中卡片改用桌面端同一套中性卡面**：去掉品牌渐变底与紫色柔光，圆角、描边与投影对齐桌面端 `.nt-card`。

## v0.4.6-rc.1 — 2026-12-04

### 新增

- **被控端屏幕分辨率自适应**：macOS 被控端补屏用的那块虚拟显示器不再固定 1920×1080，改成按控制端报上来的屏幕尺寸建——以第一个连上来的控制端为准，之后连上来的不再改动；第一个断开了，自然轮到还连着的下一个。控制端尺寸要稳定 0.8 秒才换（拖窗口、转屏幕时不会一直重建），等比缩到长边不超过 2560、短边不小于 720。
- **菜单栏「自适应分辨率」开关**：开着一律按控制端尺寸建屏，关掉就回到默认 1920×1080，切换马上生效并写进 `config.toml` 的 `adaptive_resolution`（模板里没有，默认开）。
- **控制端上报视口尺寸**：iOS / 安卓连上之后各报一次本机屏幕的物理像素尺寸（横着报），走新的 `ControllerMsg::Viewport`（协议字段 `viewport`，编号 15；`w`/`h` 为 0 表示报不出可靠尺寸，被控端照默认建）。

## v0.4.5 — 2026-12-03

### 新增

- **三端首页统一到同一份定稿**：控制码卡在上、「我的设备」在下，列宽与间距同一套数值；底色统一取 `#1C1C1C`（去掉蓝灰渐变与光晕）；控制码标题与提示移到卡外左对齐，焦点格改用品牌三色渐变（`#7B5CFF → #4C7DFF → #12D3EE`）描边加柔光；底部装饰胶囊（左侧脉波 + 「远程桌面，触手可及」）iOS / 安卓 / 桌面端到齐。
- **设备缩略图重画成「机身 + 系统标志性壁纸」**：按系统画出手机（iOS 灵动岛 / 安卓打孔）、笔记本（Mac 带底座）、显示器（Windows / Linux / 未知）的真实外形，屏幕内填该系统辨识度最高的壁纸渐变，带白色细描边与投影；iOS `DeviceThumb`、安卓 `Canvas`、桌面端 SVG 三端同一套比例。
- **iOS 声音面板独立**：播放对方的声音、音画同步、同步缓冲档位收进点喇叭打开的面板，顺序与网页端一致；画质面板只剩预设与编码器。
- **iOS 首页状态与设置合成一颗药丸**：左状态点 + 文案、右齿轮，同一块液态玻璃与描边；粘贴按钮改为自绘胶囊玻璃（`PasteButton` 仅作点击载体）。
- **iOS 远程会话卡与「我的设备」统一图标并加品牌高亮**：图标由 `DeviceIcon` 换成 `DeviceThumb`，活跃会话卡叠品牌渐变底 + 渐变描边 + 投影，标题后加绿色在线圆点。

### 变更

- **四端会话信息栏同一套口径**：编码只用 `AV1` / `H265` / `H264` 短拼写，软硬解压成 `H/W`（橙色高亮）/ `S/W`；设备名按文字自适应、不再固定占比；窄屏优先牺牲分辨率而不是编码标识；控制码本身不再显示，但帧率、延迟、码率、分辨率、直连/中转等运行信息全部保留。
- **各级菜单 / 弹窗 / 二级页收进同一套 `#1C1C1C` 暖中性灰色板**，靠明暗、透明度与描边分层；登录卡与设备卡统一卡面（白光渐变 + 1px 白 6% 描边）；底部 dock 心电图图标改文字色，品牌彩色只留在当前步骤的焦点格与装饰处。
- **桌面端首页去掉画质预设选择入口**，默认画质预设的值与已存设备记录的画质不变。
- **「断开 / 退出」图标四端统一为「离开这台机器」**：iOS `rectangle.portrait.and.arrow.right`、安卓手机与电视 `Icons.AutoMirrored.Outlined.Logout`；安卓「会话已结束」状态页仍用断链图标以区分主动退出。

### 修复

- **会话信息栏统计项上下没对齐**：网页端 `.addr-stats` 漏了 `align-items: center`，默认 `stretch` 会把每一项拉到容器高度（由 22px 的编码标签撑开），普通文字只有约 14px 行高，于是从拉伸盒子的顶部开始排 —— 整排 fps / 延迟 / 码率 / 分辨率比编码标签浮起约 4px，看上去就像没在胶囊里上下居中。补上居中后逐项量测：每项文字中心与胶囊中心的偏差由 −3.83px 归零。
- **分辨率只有一串数字看不出是什么**：四端（网页 `SessionView`、iOS `OrbToolbar`、安卓手机 `PhoneSession`、电视 `TvSession`）都在分辨率后补上 `px` 单位，显示为 `1440×810 px`。
- **网页版手机浏览器横向溢出**：状态条与工具栏改为按元素自身宽度判断（容器查询）、工具栏允许折行、地址栏统计区保底 64px，竖屏窄屏只留 `fps` + 延迟；全屏 / 专注模式下画质面板与下拉菜单越界修复（量测真实位置后整体推回窗口，左右各留 8px，高度上限改用 `visualViewport`），8 个视口 × 3 种模式越界场景归零。
- **iOS 顶栏长设备名挤掉统计区**：设备名最多占条宽 46%，条宽按屏宽计算下限，窄于 460pt 只保留 `fps` 与延迟。
- **控制码焦点格不再整格发蓝**：改为 2pt 品牌三色渐变描边 + 外发光，格内仍为输入槽底色，三端一致。
- **iOS 静音 / 无包静默期彻底停声卡**：抖动缓冲连续 1.5 秒无新包即 `setPlayer(nil)` → `engine.stop()` + `setActive(false)`，下一个 Opus 包到达时重接并 `start()`；消除对端不说话时每秒 83 次空转唤醒导致的发热。麦克风开着（同一引擎在采集）时不挂起，避免对面断音；音画同步按既有 500 ms 新鲜度窗口回落本地时钟，画面不卡不堆积。
- **iOS 首页纵向间距放宽一档**：区块间距 20 → 28，卡片内 padding 与行距同步放大，顶部补 4pt、底部 84pt 给 dock 留位；状态文案统一为「在线 / 连接中… / 离线」。

### 说明

- macOS arm64 与 iOS 产物由 CI 构建；rc 系列中 macOS arm64 job 曾因 macOS runner 容量不足被取消，其余 job 均通过，本正式版重出全端包。
- 本机只有 Command Line Tools、没有 Xcode，iOS 侧仅做 `xcrun swiftc -parse` 语法校验，真机编译与产物以 CI 为准。

## v0.4.5-rc.11 — 2026-12-03

### 变更

- **iOS 远程会话卡图标与「我的设备」统一，并加上品牌色高亮**（`ios/Qhand/UI/ConnectView.swift`，`liveCard(_:)`）：卡片左侧图标由通用的 `DeviceIcon`（纯符号）换成 `DeviceThumb`（拟物机身，size 46），与会话下方「我的设备」列表里同一台机器显示同一枚图标，不再一处写实一处抽象。
- 卡片排版同步微调：图标与文字间距 12→13、文字两行间距 2→4，标题后增加 6pt 绿色在线圆点（`Home.good`），右侧箭头改用 `.footnote.weight(.semibold)` + `Home.text3`，视觉层级更清晰。
- **正在进行的会话卡加上品牌渐变高亮**：`Home.item` 底色 + brand1(18%)→brand3(10%) 渐变叠加 + 1.2pt brand1(85%)→brand3(55%) 渐变描边 + brand1 26% 投影（radius 14, y 4），让活跃会话在当前设备列表中一眼可辨。
- 新增 `liveOs(_:)` 兜底：会话刚接通、对端尚未上报 `hostOs` 时，回落到「我的设备」里该控制码记录过的系统类型，避免图标退化成通用样式。

## v0.4.5-rc.10 — 2026-12-03

### 变更

- **iOS 静音期把声卡彻底停掉，不再每秒 83 次空转唤醒**（`ios/Qhand/Controller/Audio.swift`，`AudioPlayer`）：原来对端不说话时（或按下喇叭静音后仍有包在路上、麦克风开着）引擎照旧按 12 ms 的 IO 缓冲拉回调，只是往缓冲区写静音——手机照样发热。现在抖动缓冲连续 1.5 秒没有新音频包，就 `AudioIO.shared.setPlayer(nil)` → `engine.stop()` + `AVAudioSession.setActive(false)`，声卡与音频硬件彻底不工作、CPU 不再被这块唤醒；下一个 Opus 包到达时在解码队列里把回调重新接上并 `start()`，抖动缓冲按既有跳跃规则重新对齐，不会播出静音前的旧音频。
- 挂起用的回调存成属性（`sink`），`release()` 里同时复位挂起标志，避免旧播放器把引擎又接回来；挂起/恢复各打一条日志（`audio: silent for 1.5s, pausing the engine` / `audio: packets are back, resuming the engine`）。
- **麦克风开着时不挂起**：同一个 `AVAudioEngine` 同时承担采集，停引擎会让对方那边断音，所以 `AudioIO` 新增 `micActive`（`tap` 改由 `renderLock` 保护，可从渲染线程安全读取），挂起前先看它，录着麦克风就作废本次挂起、保持原样。
- 喇叭按钮（`session.setAudio(false)`）本来就是彻底停：`stopAudio()` → `AudioPlayer.release()` → `setPlayer(nil)`，引擎停、session 失活、看门狗定时器一并停掉，本次没有改动这条路径，只是把「静音状态下也不许间隔唤醒」这条口径补齐到无包静默期。

### 说明

- 音画同步不受影响：`AvSync` 的音频时钟本来就有 500 ms 新鲜度窗口，静音挂起后自动回落到按本地时钟排画面，画面不卡、不排队堆积。
- 本机只有 Command Line Tools、没有 Xcode，iOS 侧只做了 `xcrun swiftc -parse`（通过），真机编译与产物以 CI 为准。

## v0.4.5-rc.7 — 2026-12-03

### 变更

- **会话信息栏「前面空着、后面显示不全」四端一起修。** 根因不是某一端写错，而是四端都在窄屏下按「先砍内容」处理，砍掉的恰好是编码软硬标识：iOS 设备名固定占状态条 46% 宽度、Web 窄屏直接 `display:none` 掉编码标、安卓把软硬解拆成独立一项且写中文、电视端整条信息没有限宽。
  - **iOS**（`ios/Qhand/Session/OrbToolbar.swift`）：设备名不再固定 `max(72, width*0.46)`，改为按文字自然宽度自适应（`nameWidth`，上限状态条四成且不小于 64pt），短名只占自己那点宽度，统计区紧跟其后；信息顺序重排为 fps → 延迟 → 码率 → 编码软硬标识 →（不挤时）分辨率 / 直连中转，**窄屏也保留编码标识**，仍然横滑兜底、不换行、不顶出状态条；窄屏字号 12 → 11.5、项间距 9 → 7。
  - **Web / 桌面端**（`client/src/styles.css`）：`@container addr (max-width:560px)` 里原本 `.addr .tag { display: none }` 把编码标识整块藏了，现在取消，改成先牺牲分辨率（`.stat-res`），更窄（460px 以下已有规则）再牺牲码率与直连/中转；`.addr-stats` 由 `flex:1 1 auto` + `justify-content: safe flex-end` 改为 `flex:0 1 auto` + `flex-start`，统计紧随设备名，剩余空白交给新增的 `.addr::after` 在尾部吸收，不再整体贴右留一大片空档。不裁切、不横向滚动。
  - **安卓手机**（`PhoneSession.kt` StatsHud）：软硬解原来是独立一项、文案是中文「硬件 / 软件」，与其它三端不一致，改为并入编码项：`H265 H/W`（硬解，`Home.warn` 橙）/ `H264 S/W`（软解，次要色），中文项去掉，`HudItem` 增加 `AnnotatedString` 重载。
  - **安卓电视**（`TvSession.kt` InfoBar）：设备名单独成块、限宽 240dp 单行省略，不再把整行信息挤到看不见，编码软硬标识与其它端同色同写法，单行不换行。
- **iOS 首页状态与设置合成一颗药丸**（`ios/Qhand/UI/ConnectView.swift`）：原来「状态胶囊 + 旁边一颗独立齿轮圆钮」占两处位置、看着是两件东西，现在收成一整颗胶囊——左 7pt 状态点（连接中转 `ProgressView`）+ 文案，右齿轮（点击打开设置），同一块液态玻璃 `GlassSurface(Capsule())`、同一道描边，齿轮不再自带圆底。
- **iOS 首页粘贴按钮改成胶囊玻璃**：系统 `PasteButton` 画不出玻璃，改为自绘外观（图标 + `connect_paste` 文案、52pt 高、胶囊玻璃 + 描边），`PasteButton` 降到 `.tint(.clear)` + `opacity(0.02)` 只作点击载体铺满整颗药丸。
- **iOS 首页纵向间距整体放宽一档**：区块间距 20 → 28，卡片内 padding 与行距同步放大（`setupCard` 20/14、`codeCard` 22/18、`codeSection` 14/6、`devices` 14、设备行 16），顶部补 4pt，底部 84pt 给底部 dock 留位。
- iOS 状态文案统一为「在线 / 连接中… / 离线」（英文 `Online / Connecting… / Offline`，`ios/Shared/L10n.swift`）。

### 说明

- 上一版 rc.6 的安卓 job 失败与本仓库代码无关：Gradle 拉 `kotlin-reflect:2.0.20` 等依赖时 Maven Central 返回 `429 Too Many Requests`，iOS / macOS / Windows 与服务端 job 均 success；本次重跑继续出安卓包。
- 帧率、延时、码率、分辨率、直连/中转这些字段本身的显示阈值没动，只调整了挤压顺序；网页 `tsc --noEmit` 通过、`styles.css` 经 postcss 解析通过；iOS 全量 `swiftc -parse` 通过；安卓本机无 JDK / Android SDK，只做静态自查，出包以 CI 为准。

## v0.4.5-rc.6 — 2026-12-03

### 变更

- **会话信息栏的「编码方式」改成极简写法**。编码名只用 `AV1` / `H265` / `H264` 三种短拼写（原来网页与 iOS 写 `H.265 / HEVC`、安卓写 `H.265 / HEVC`），软硬解码压成标识：硬解 `H/W`、软解 `S/W`，中间一个空格，例如 `H265 H/W`、`H264 S/W`。**硬解的 `H/W` 用橙色高亮**（网页 `--ok`、iOS `Home.warn`、安卓 `Home.warn`，三端同一支暖橙），`S/W` 用次要文字色。网页 `client/src/lib/presets.ts` 的 `CODEC_LABEL` 与 `SessionView.tsx` 的编码 `.tag`（删除「硬件编码 / 软件编码」这类中文长文案）、iOS `Codec.label` 与 `OrbToolbar` 状态条、安卓 `Codec.label` 与手机端主菜单头 / 电视端信息条，四端同一规则。
- iOS、安卓的编码项优先显示被控端报上来的**实际**编码（`session.encoder.codec`），还没收到编码器上报时（连接中）回落设置里的格式，此时不猜软硬，只显示编码名。

### 说明

- 帧率、延时、码率、分辨率、直连/中转等其余字段的显示与阈值一概没动；设备名封顶（窄于 460pt 时只留 fps 与延迟）也没动。
- 编码项从「H.265 / HEVC · 硬件编码」缩到「H265 H/W」，状态条宽度更宽松，不换行、不溢出；网页 `.tag-text` 原有的省略号兜底保持不变。
- 网页 `tsc --noEmit` 通过；iOS `swiftc -parse` 全量通过；安卓本机无 JDK / Android SDK，只做了 import、括号配平与 `Home.warn` 成员引用自查，出包以 CI 为准。

## v0.4.5-rc.5 — 2026-12-03

### 修复

- **会话信息栏把「除控制码以外」的运行信息捡回来**。rc.4 为了不显示控制码，把整条统计区一起删了，结果帧率、码率、延迟、直连/中转、音画同步、分辨率、编码格式全都没了，出问题看不出原因。现在按上一版行为恢复这些字段，**只**去掉控制码本身（安全码 / 六位数字码），断开 / 重连 / 连接中这类状态文字照旧保留。四端同步：网页会话栏与独立窗口、iOS 状态条（设备名最多占 46% 宽、统计区可横滑，窄于 460pt 只留 fps 与延迟）、安卓手机主菜单头、电视端信息条。
- **控制码焦点格不再整格发蓝**。六格里当前这一格原来是满框蓝色填充，看着像被选中的按钮；现在只在描边上做文章——2pt 品牌三色渐变描边加外发光，格子里仍是输入槽底色。网页 `.code-box:focus`、iOS `CodeBoxes`、安卓 `CodeInput` 三处一致。

### 变更

- **登录卡与设备卡统一成同一套卡面**。设备行用的白光渐变（white 5.5% → 2% 叠在 `#1C1C1C` 上，配 1px 白 6% 描边）现在也是登录卡、控制码卡、设置卡、空态卡、进行中会话卡的底面；原来登录卡是偏蓝的实色 `#252A36`，和设备行摆在一起像两块不同产品的卡。iOS 新增 `Home.cardFill`（`Card(fill:)` 直接传它）并删掉没人引用的 `Home.hero` 灰蓝渐变；安卓新增 `Home.cardBrush` 并把 `Home.card` 收成中性灰 `#232323`。
- **各级菜单 / 弹窗 / 二级页收进同一套 `#1C1C1C` 色板**，靠明暗、透明度与描边分层，不再出现 `#252A36`、`#20242F`、`#1B1F2B`、`#0B0D14` 这类偏蓝的独立色。网页的 `.modal` / `.overlay-card` / `.popout-bar` / `--pop` / 舞台底色，安卓的 M3 深浅配色整串（背景、surface 各级、outline、primaryContainer）与键盘键条，iOS 的 `Theme.*` 文字与状态色一并改成暖中性灰。
- **底部 dock 的心电图图标改成文字色**。原来走品牌紫→蓝→青渐变，和旁边那句标语不搭；现在和文字同为 `Home.text2` / `--text-2` 的单色，三端一致。品牌彩色只留在「当前这一步」的控制码焦点格。

### 说明

- iOS 状态条这次补了分辨率，但音画同步延迟仍只在网页与安卓显示——iOS 会话侧没有暴露这个数值（上一版也没有），不新增埋点。
- 网页 `tsc --noEmit` 通过；本机 `vite build` 因 rolldown 原生二进制签名问题跑不起来，出包以 CI 为准。iOS 用 `swiftc -parse` 全量通过。安卓本机无 JDK，只做了括号配平、import 与 `Home` 成员引用自查。

## v0.4.5-rc.4 — 2026-12-02

### 新增 / 变更

- **三端首页按同一份定稿重排**。iOS、安卓手机、桌面端网页的新建连接页统一成上下排版：上面一张控制码卡，下面「我的设备」，列宽与间距同一套数值，不再分叉。
- **首页底色统一取定稿截图上的 `#1C1C1C`**。原先桌面端是深蓝灰加一层自中部散开的蓝灰光晕、iOS 是 `#171B26` 加顶部径向光，现在三端都改成同一种纯色，不带渐变也不带光晕；桌面端 `styles.css` 的 `--bg` 一并改掉，其它页面跟着走同一个底。
- **控制码区结构对齐移动端**。标题与提示文字移到卡片之外、卡片上方左对齐，卡片里只剩六个控制码格和粘贴 / 连接按钮；焦点格改用品牌三色渐变（`#7B5CFF → #4C7DFF → #12D3EE`）描边加同色柔光，光标也用同一渐变，和 iOS 的焦点格一致。光标仍停在第 3 格后留出的那点空隙上。
- **设备缩略图重画成「机身 + 系统标志性壁纸」**。原来是一个圆角小方块里塞系统标志，现在按系统画出手机（iOS 灵动岛 / 安卓打孔）、笔记本（Mac 带底座）、显示器（Windows / Linux / 未知）的真实外形，屏幕里填该系统最具辨识度的壁纸渐变，带白色细描边与投影。iOS 走 SwiftUI `DeviceThumb`，安卓走 `Canvas` 的 `DeviceThumb`，桌面端走 SVG 的 `DeviceThumb`，三端同一套比例。
- **桌面端首页去掉画质预设选择**。新建连接页不再出现「省流 / 均衡 / 流畅 / 高清」那排按钮及其说明，默认画质预设的值本身没有改，只是首页不再提供选择入口；已存设备下那行仍会显示它当初用的画质。
- **底部液态玻璃装饰条三端到齐**。一根细胶囊，左边脉波图标（品牌渐变描边）、右边「远程桌面，触手可及」，玻璃材质沿用现有规格；它只是装饰，不接任何点击，也不进无障碍焦点。内容区底部留白按胶囊高度重新留过，最后一张设备卡不会被压住。

### 说明

- iOS 与安卓首页的主按钮保持暖白金属底，品牌彩色只出现在焦点格、脉波与壁纸这类装饰处，正文仍是中性灰白。
- iOS 侧删掉了 `enum Home` 里已经用不到的 `bgTop` / `glow` 两个色值，以及 `Theme.homeBg` 这个和 `Home.bg` 重复的旧 token，避免两处底色定义打架。
- 桌面端改了 `styles.css` 与 `Icons.tsx`（新增 `DeviceThumb`）、`ConnectView.tsx`，`tsc --noEmit` 通过；本机 `vite build` 因 rolldown 原生二进制签名问题跑不起来，出包以 CI 构建为准。iOS 用 `swiftc -parse` 全量通过；安卓本机无 JDK，只做了括号配平、import 与 `Home` 成员引用的自查。
- 静态复刻的效果图（桌面端 1440×900 / 1280×800 的 1x 与 @2x）已逐张复核：单栏上下排版、标题在卡片外左对齐、六格等宽、焦点格渐变、设备 2 列 3 行不折行、底部胶囊居中，无裁切与重叠。

## v0.4.5-rc.3 — 2026-12-02

### 修复

- **移动端「断开 / 退出」的图标改成「离开这台机器」**。iOS 原先用的是电源符号，安卓手机与电视端用的是断链符号，前者看着像「把对面关机」、后者像「网络断了」，和网页端电源菜单里的退出图标（矩形 + 向右箭头）语义对不上。现在 iOS 换成 `rectangle.portrait.and.arrow.right`，安卓手机与电视换成 `Icons.AutoMirrored.Outlined.Logout`，四端同一个动作同一个图标。
- **iOS 的音画同步搬到「声音」里**。它原来挂在画质面板底部（和预设、编码器混在一起），网页端和安卓端都在声音菜单里。现在点状态条上的喇叭打开独立的声音面板：播放对方的声音、音画同步、同步缓冲档位，顺序与网页端喇叭菜单一致；画质面板只剩预设与编码器。
- 顺带把四端其余按钮图标逐项对了一遍（声音、静音、画质、键盘、显示器、防窥、鼠标锁、重建画面、文件、适应屏幕、手势说明、回到首页），语义一致，未改动。

### 说明

- 安卓「会话已结束」状态页仍用断链图标（表示连接断了），与「主动退出」的按钮图标区分开。
- 电视端音画同步本来就紧跟声音项、不在画质里，遥控器上不做二级页，保持原地。

## v0.4.5-rc.2 — 2026-12-02

### 修复

- **网页版：全屏 / 专注模式下二级菜单（画质面板、下拉菜单）横向溢出屏幕**。弹出层默认贴按钮右边展开，手机竖屏时按钮常落在屏幕中间偏左，一块 392px 宽的面板往左铺就跑到屏幕外，左侧文字被切掉（截图里的「708 / 1080」碎片即为此）。现在打开弹出层后先量真实位置，超出可视区就整体推回窗口内（左右各留 8px），并把上次的偏移清掉再量，避免窗口拉大后面板还赖在屏幕中间；面板内容变化（切预设、切语言、编码信息出现）时用 `ResizeObserver` 重新收一次。
- 高度上限改用 `visualViewport`（叠加 `offsetTop`）而不是 `window.innerHeight`，手机浏览器地址栏 / 底部工具栏占掉的空间也算进去；横屏矮窗口下画质面板按新的高度上限滚动，不再有一截压到屏幕外。

### 说明

- 横向收边逻辑抽到 `client/src/lib/popoverFit.ts`，`Popover` 组件只负责调用，方便用 headless 浏览器在真实样式下度量。
- 用 Edge headless + CDP 在真实 `styles.css` 下度量：3 种模式（全屏 / 专注 / 普通）× 2 种面板（画质面板 / 下拉菜单）× 14 个锚点，覆盖 320×568、360×640、390×844、430×932、844×390、768×1024、1280×800、1440×900 共 8 个视口；修复前 390×844 下 84 个场景里 58 个越界（面板左边缘最远到 -332px），修复后全部视口越界场景为 0。

## v0.4.5-rc.1 — 2026-12-02

### 修复

- **网页版：手机浏览器下状态条与工具栏不自适应**。全屏 / 专注模式的状态条是悬浮层、比视口窄一圈，原来按视口宽度的 `@media` 断点会漏判；工具栏写死高度且不换行，按钮横向硬挤溢出屏幕，地址栏统计区被压成 0 宽、内容画到屏幕外。改为按元素自身宽度判断（容器查询），工具栏允许折行，地址栏设备名按优先级让位，统计区最窄保 64px。竖屏与窄屏下统计只留 `fps` + 延迟，码率 / 分辨率 / 直连等收起；横屏专注模式的宽条按屏高单独收敛。断开态的状态文字始终完整显示。
- **iOS：顶栏设备名会挤掉统计区**。设备名带 `layoutPriority(1)` 且无宽度上限，长设备名把可横滑的 fps / 延迟压成 0 宽；现在设备名最多占条宽 46%，条宽下限也改为按屏宽计算（原先 220pt 下限在极窄窗口下会超出屏幕），条宽 < 460pt 时只保留安全码 + `fps` + 延迟。

### 说明

- Android 状态条（`StatsHud` 的 `widthIn(max=680.dp)` + `FlowRow`）不存在同类横向溢出，本次未改动，大字号下只会换行变高。
- 本机无 Xcode / Android SDK，iOS 仅做语法校验，SwiftUI 截断效果与 iPhone Safari 安全区、横滑手感需真机确认。

## v0.4.4 — 2026-12-02

### 新增

- **多端远程解锁屏幕**：协议新增 `unlock` 能力位、`LockState` 与 `UnlockResult`，被控端接管解锁编排（投键击 + 轮询 `screen_locked` 校验，每个锁屏周期最多 3 次）；桌面端、iOS、Android 走系统凭据库存密码。
- **网页控制台浏览器本地加密自动解锁**：可选开启，密码经主密码派生后 AES-GCM 加密存 IndexedDB，页面刷新 / 重开浏览器免重复输入。
- **iOS：会话内解锁弹窗与悬浮菜单入口**。
- **编码格式自动回退**：控制端反复要关键帧、编码器不出帧或硬件连续失败时，按 AV1 → H265 → H264 逐级降档并重发 `HostMsg::Encoder`；新增「手动优先」——手动选定格式后短时间内不被自动回退拽回。
- **iOS：悬浮球内嵌实时帧率 / 延时**，长按延展成药丸形态。

### 变更

- **三端状态条统一为专注模式样式**：iOS、Android 状态条改成与桌面端 / 网页版一致的专注模式布局，窄屏不再溢出（宽度封顶留边距、信息区横向滚动、按钮区可收起展开）。
- **音画同步缓冲档位**收敛为 0 / 80 / 120 / 150 / 300 / 500ms（去掉 40ms 与 1000ms，低档吃不下抖动、高档声音断续）。
- **iOS 音频 IO 缓冲由 5ms 放宽到 12ms**，降低音频硬件唤醒频率，会话挂着不再持续发热。
- iOS 悬浮菜单与二级面板全面改走 `OrbGlassSurface`，液态玻璃观感与胶囊球统一；iOS 构建固定 `macos-26` 镜像强制 iOS 26 SDK。

### 修复

- Windows 安装版托盘「允许远程解锁本机屏幕」勾选不生效。
- iOS 等画面时占位层吃掉触摸导致悬浮球点不动；画面迟迟不来时主动要关键帧并说明原因。
- Android 菜单面板空白处点击漏到遮罩、把面板带走。

### 已知限制

- iOS 的 IPA 仍是未签名产物，装之前要用 Sideloadly / AltStore 或自己的证书重签。
- 旧版本被控端不认识 `unlock` 能力位，解锁功能需控制端与被控端同为 0.4.4 及以上。

## v0.4.3 — 2026-11-29

### 新增

- **iOS：会话菜单重做**。原来整页弹出的菜单换成贴着悬浮球的一列圆按钮，点开某个按钮在里侧弹出二级玻璃面板（画质 / 快捷键 / 剪贴板 / 显示器 / 防窥 / 更多）；点画面空白处、拖球、再点一次球都收起，主栏按钮过多时自己滚动。
- **iOS：液态玻璃（Liquid Glass）**。菜单、二级面板、卡片、状态胶囊在 iOS 26 上走系统的 Liquid Glass；iOS 17–18 回退成材质 + 高光描边，观感不变。iOS 构建改为挑镜像里版本最高的 Xcode 并校验 iOS SDK ≥ 26，保证包里真的带液态玻璃。
- **iOS：深色 App 图标**（`AppIcon-Dark`），系统切深色时跟着换。
- **三端通用的五指轻点**：五根手指一起轻点画面 = 打开 / 收起软键盘（iOS、Android、网页版）。iOS 与 Android 的判定窗口都放宽到 700ms（手掌拍下去、手指一根根落下也算）。
- **Android：会话菜单改成贴悬浮球的窄面板**。底部整页 `ModalBottomSheet` 退役；面板宽 `min(86%, 360dp)`、最高 72% 屏高，球停在左边还是右边、停在多高都记住（下次接进来还在原处），拖球即收起、松手弹簧归位；球外观改成中性深底 `#17191D` + 白色细描边，和 iOS 一致。
- **网页版：双指滑动位移翻倍**（`WHEEL_PER_PX` 1 → 2），同样划一段路滚动走两倍；iOS / Android 的滚动手感不动。
- **Windows：托盘「重启 Qhand」现在真的会断开远程连接**。安装版被控端跑在系统服务里，托盘重启只换了托盘进程、服务里的被控端照旧连着；现在先给服务发 `RestartHost`（保留原控制码，整份重建被控端），控制端断线后重连。
- **macOS：菜单栏托盘图标改成模板图**（纯黑 + alpha），跟着菜单栏明暗自动反色，和旁边图标一个色系；未连接时压到 45% 透明度区分状态。彩色图标只留给 Windows / Linux 托盘。

### 变更

- **网页版工具栏收敛**：触摸方式、软键盘不再占工具栏按钮，收进鼠标菜单 / 发送快捷键菜单（只在触屏会话里出现）；电源菜单里的「断开连接」改成点两次才断（先亮确认态）。
- **网页版触摸能力判定**：本次会话里用手指点过屏幕就一直算触摸屏，不再静默 5 秒后把选项收起来（免得找的入口忽隐忽现）。
- 被控端重建采集入口在网页版菜单里只对桌面系统（macOS / Windows / Linux）显示。
- **镜像流水线与发布合并**：网页控制台与中转服务端的镜像构建收拢到一个 `build-docker` 流水线（web / server 两个 job 并行），`release.yml` 在发布之后再补跑一次，保证每个正式版都带 `qhand-web_<版本>_amd64.tar.gz` 与 `qhand-server_<版本>_amd64.tar.gz` 离线镜像；`build-all.yml` 同样只留一个 `docker` job，不再分开跑。

### 修复

- iOS 悬浮球菜单展开方向：原先整组是按屏幕边缘对齐的，球拖到别处时菜单会跑到球的另一侧。现在整组贴着球、往屏幕里侧展开——球在右边时菜单落在球的左侧，球在左边时落在球的右侧。
- 网页版软键盘状态与菜单勾选不同步（现在开 / 关都走 `openKeyboard` / `closeKeyboard`，勾选状态跟着变）。
- 安卓菜单面板空白处的点击会漏到遮罩上把面板带走（面板空白处吃掉点击）。

### 已知限制

- iOS 的 IPA 仍是未签名产物，装之前要用 Sideloadly / AltStore 或自己的证书重签。
- 本机没有 JDK 与 Android SDK，也没有 Xcode，Android / iOS 只做了静态审查，实机表现以 CI 产出的包为准。
