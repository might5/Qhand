<p align="center"><img src="assets/icon.svg" width="96" alt="Qhand"></p>

<h1 align="center">Qhand</h1>

<p align="center"><b>用手机把一台电脑握在手里的高性能远程桌面</b><br>QUIC 传输 · 硬编硬解 · 最高 120 fps<br>Windows · macOS · Linux · Android · Android TV · iOS · 浏览器</p>

<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<p align="center">分叉自 <a href="https://github.com/sqlpxc/airhand">sqlpxc/airhand</a> · 上游基线 v0.4.12-rc.38</p>

---

**Qhand 是 [Airhand](https://github.com/sqlpxc/airhand) 的分支，2026-12-25 在 v0.4.12-rc.38 上整仓改名建仓。** 改名与重新编号只是接续点，不是这条线的起点：它从 v0.3.1（2026-11-20）那一版接着往下做，早于上游加上虚拟显示器的 v0.4.0-rc.1（2026-11-23）。虚拟显示器本身出自上游（Windows 的 MttVDD 驱动、拔掉最后一个显示器时的补屏、macOS 合盖时建的那块屏），`CHANGELOG.md` 里 2026-11-29 起的记录则都出自这条线。协议与中转的原始实现同样来自上游；协议不分叉，上游改动欢迎合入。上游那套底子已经让每一端都能当被控端或控制端（输入对方六位**控制码**即可连接），带系统声音、多显示器、隐私模式、远程解锁和命令行（`qhand status`、`settings`、`devices`、`unlock`、`paths`、`--json`）。**这条线只往一个方向使劲：用手机把一台电脑远程用得顺手。**

## 本分支新增的特色

### 手机先行的操作界面
- **iOS 悬浮球**：可拖到贴住屏幕任一边缘，球内直接显示实时帧率与延迟，长按延展成药丸；球与各面板共用同一块液态玻璃（iOS 26 走系统 Liquid Glass，低版本用同观感的自绘玻璃）
- **Android 与之对齐**：菜单分组一致，「更多」原地展开，竖屏断开后回到设备列表；五指轻点开合软键盘，报给被控端的可用区让开手机机身圆角
- **省电**：iOS 首页不再每 2 秒空转一次，对端静音期声卡彻底停掉（不再每秒 83 次唤醒），局域网发现层只在「附近」可见时收广播

### 客厅也能用（Android TV / Google TV）
- 遥控器直接操作菜单；外接键盘的 Esc 送到对方电脑，而不是变成安卓返回；接上鼠标后菜单里有可见光标、点得回，菜单上的点击不再穿透到画面
- 电视连上就按电视屏幕适配，不用再手点一次「适配当前画面」；收不到广播时「附近」页可手动输入局域网地址（默认端口 60000）

### 局域网直连与「附近」
- 同一个局域网内的设备自动发现并直连，不经中转；首次连成功即记住对方的配对码与公钥；在线状态分在线、离线、待确认三种，待确认时不画那个点
- 发现层不再把本机自己列成「另一台设备」（Windows 机器级安装时最明显：被控端跑在 SYSTEM 服务里，界面进程解不开它的私钥）；「附近」连一台还没配对过的电脑，当场就要配对码，不再干等十秒只说一句「连接被关掉」

### 控制台与「我的设备」
- 控制端链路不再随窗口开关：建窗口之前就连上，关窗后再留十分钟，所以控制台一打开在线点就是对的；在线状态从轮询改成订阅（`watch_presence` / `unwatch_presence` / `Call::WatchPresence` / `Out::Presence`）
- 设备卡按系统画出机身并填该系统的标志性壁纸，在线点亮在设备名最右端，参数收进常驻的 ⋯ 菜单，顺序由用户自己排；被控端「谁在控制本机」四端可见，逐行写出控制端地址并能单独断开
- **解锁**：网页控制台可把登录密码加密存在浏览器本地（主密码派生密钥 + AES-GCM），刷新不用再输；解锁密码存在 `config.toml` 旁的 `credentials.json`（密钥由本机标识派生，AES-256-GCM，Windows 交给 DPAPI），不再每次读都弹授权

### 画面与延迟
- 被控端按控制端视口自适应分辨率，合盖的 Mac 和被拖过的窗口都能对上；码率是四端同一条六档滑轨，取代原来五个固定预设；音画同步缓冲最高 500 ms（默认 80 ms）
- macOS 被控端会自愈：约两秒收不到画面就重建采集流，必要时再重建虚拟显示器，控制端电源菜单里另有「重建画面」；一个编码格式卡一次不再被永久踢掉；Windows 服务方式安装的被控端也能取到登录用户的真实壁纸（含 Entra ID 机器）

### 四端一套观感
- 四端首页同稿：一个底色（`#1C1C1C`）、一种卡片面、一套间距；图标重绘为金黄发光的断裂圆环，浅色深色两枚，全端一致且不带生成水印
- 浅色外观补齐（滑轨、转圈、滚动条、解锁条不再是深色写死）；桌面端浮在画面上的信息栏取消，实时数字挪进标题栏，入口按手机端收进一颗「功能菜单」，托盘菜单直达设置

## 平台支持

| 平台 | 被控端 | 控制端 | 备注 |
|---|:-:|:-:|---|
| Windows 10 / 11 | ✓ | ✓ | 给所有用户安装时，被控端跑在系统服务里 |
| macOS 13+ | ✓ | ✓ | 被控端需授予「屏幕与系统音频录制」和「辅助功能」权限 |
| Linux | ✓ | ✓ | 被控端目前只支持 X11 桌面，用软件编码 |
| Android 7+ 手机 / 平板 | ✓ | ✓ | 未开启无障碍服务时只能观看，不能操作 |
| Android TV / Google TV | — | ✓ | 遥控器操作菜单；电视外接鼠标键盘可操作对方 |
| iOS / iPadOS 17+ | 仅观看 | ✓ | 共享走系统录屏广播；iOS 不允许反向控制本机 |
| 浏览器（网页控制台） | — | ✓ | Chrome / Edge、Safari 16.4+、Firefox 130+ |

## 快速开始

需要一台有 Docker、放行 **UDP 4433** 的可达机器，以及构建客户端用的 Rust、Node.js 20+ 与 CMake（[各平台要求](docs/building.md#requirements)）。

**1. 部署中转服务器。** 证书和控制码数据库都存在 `data/` 里，这个目录必须保留，否则已经装好的客户端再也连不上。

```bash
git clone https://github.com/might5/Qhand.git && cd qhand
docker compose up -d
docker compose logs qhand | grep fingerprint   # 记下证书的 SHA-256 指纹
```

**2. 构建客户端**，把服务器地址和上一步的指纹编译进去（PowerShell 用 `$env:QHAND_SERVER` / `$env:QHAND_SERVER_FP`）。安装包输出在 `client/src-tauri/target/release/bundle/`。

```bash
cd client && npm install
export QHAND_SERVER=relay.example.com:4433
export QHAND_SERVER_FP=<上一步的指纹>
npm run tauri build
```

**3. 连接。** 两台机器都装好 Qhand，在被控那台的托盘图标里看到六位**控制码**，在自己的机器上打开控制台，输入这个控制码；第一次还要输入被控端托盘里显示的**配对码**。两者之后都能在控制台或 [`config.toml`](docs/usage.zh-CN.md#配置文件) 里修改。完整步骤见[使用说明](docs/usage.zh-CN.md)。

## 文档

| 文档 | 内容 |
|---|---|
| [使用说明](docs/usage.zh-CN.md) | 被控端、Windows 安装、配置文件、控制台、画质、命令行 |
| [部署](docs/deploy.zh-CN.md) | 中转服务器参数、网页控制台、反向代理 |
| [手机端](docs/android.zh-CN.md) | [Android](docs/android.zh-CN.md) 与 [iOS](docs/ios.zh-CN.md)：操作、共享、手势、电视 |
| [构建](docs/building.zh-CN.md) | 各平台要求与安装包、签名、APK |
| [工作原理](docs/architecture.zh-CN.md) | 架构、代码结构、Windows 服务、视频与音频管线、音画同步 |
| [安全](docs/security.zh-CN.md) | 加密与证书固定、暴力破解防护、控制码与续传令牌 |
| [已知限制](docs/limitations.zh-CN.md) | 各平台的已知问题 |
| [开发](docs/development.zh-CN.md) | 测试、调试工具、项目约定 |

## 安全说明

- 会话端到端加密：中转服务器只转发字节流，只知道谁在何时连了谁、流了多大流量，看不到画面也看不到按键（网页控制台是唯一的例外）
- 服务器掌握所有控制码，所以第一次连接还要被控端的**配对码**，配对码不经服务器；TLS 1.3 + 证书固定，两套码都做暴力破解防护
- 被控端始终显示谁连着，可当场断开、改两套码、逐个移除已配对控制端，细节见[安全](docs/security.zh-CN.md)

## 目录结构

| 目录 | 内容 |
|---|---|
| `crates/` | 协议（`qhand-proto`）、客户端到中转的链路（`qhand-link`）、Android 与 iOS 共用的手机核心（`qhand-mobile`） |
| `server/` · `web/` · `client/` | 中转服务器与网页控制台服务；桌面客户端（Tauri + React），网页控制台也复用它 |
| `android/` · `ios/` | Kotlin + Compose 应用、SwiftUI 应用，以及各自对手机核心的封装 |

## 许可证与来源

MIT，见 [LICENSE](LICENSE)；版权声明署名为 might5（本分支维护者），上游 sqlpxc 的著作权见下段致谢。

Qhand 起于 [sqlpxc](https://github.com/sqlpxc/airhand) 的 Airhand：协议、中转、编码管线的原始实现，以及被控端的虚拟显示器（Windows 的 MttVDD 驱动与补屏、macOS 合盖时建的那块屏），都出自他手，以 MIT 许可发布。这条线从 v0.3.1 之后就开始在外面自己加东西，早于这次改名；这个仓库之所以存在，只是因为那套底子足够好、可以直接往下走。关于上游行为本身的问题与改动，请回到原仓库。
