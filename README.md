<p align="center"><img src="assets/icon.svg" width="96" alt="Qhand"></p>

<h1 align="center">Qhand</h1>

<p align="center"><b>High-performance, low-latency remote desktop you drive from a phone</b><br>QUIC transport · hardware encoding and decoding · up to 120 fps<br>Windows · macOS · Linux · Android · Android TV · iOS · browser</p>

<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center">Fork of <a href="https://github.com/sqlpxc/airhand">sqlpxc/airhand</a> · upstream base v0.4.12-rc.38</p>

---

**Qhand is a branch of [Airhand](https://github.com/sqlpxc/airhand): the whole tree was renamed and re-versioned from v0.4.12-rc.38 on 2026-12-25.** That is where the name changes, not where the work starts: this line picked up from v0.3.1 (2026-11-20) and went its own way before upstream added the virtual display in v0.4.0-rc.1 (2026-11-23). The virtual display itself is upstream's work (the Windows MttVDD driver, the screen filled in when the last monitor goes away, the one built for a closed Mac lid); everything in `CHANGELOG.md` from 2026-11-29 on is this line's. The protocol and the relay server are upstream's original implementation; the protocol is not forked, and upstream changes are welcome to be merged in. That base already makes every end a host or a controller (enter the other side's 6-digit **control code**), with system audio, multiple monitors, privacy mode, remote unlock and a command line (`qhand status`, `settings`, `devices`, `unlock`, `paths`, `--json`). **This line is tuned for one use case: running a computer hands-off from a phone.**

## What this branch adds

### Phone-first controls
- **iOS floating ball**: drags to the physical screen edge, shows live frame rate and latency inside it, stretches into a pill on a long press; the ball and every panel share one Liquid Glass surface (system glass on iOS 26, a matching self-drawn glass below)
- **Android mirrors it**: the same menu groups, "More" expands in place, a portrait disconnect returns to the list; five fingers tapping toggles the soft keyboard, and the area reported to the host keeps clear of the phone's rounded corners
- **Battery**: the iOS home screen no longer spins every two seconds, the audio engine stops outright while the peer is silent (no 83 wake-ups a second), and LAN discovery listens only while **Nearby** is on screen

### Living room ready (Android TV / Google TV)
- A remote drives the menu; an external keyboard's Esc goes to the other computer instead of Android's back, a mouse gets a visible cursor inside the menu, and menu taps no longer fall through to the picture
- A TV fits the screen as soon as it connects, and **Nearby** takes a LAN address by hand (port 60000 by default) when no peer broadcast arrives

### LAN direct and Nearby
- Devices on the same LAN are found and connected directly without the relay, remembering the pairing code and the peer's public key after the first success; online state is three-valued — online, offline, unconfirmed — and unconfirmed draws no dot
- Discovery no longer lists this machine as another device, including a Windows host installed as a service whose private key the UI process cannot open; an unpaired device is asked for its pairing code at once instead of ten seconds of "the connection was closed"

### Console and "My devices"
- The controller link no longer dies with the window: it connects before the window opens and stays ten minutes after it closes, so online dots are right the moment the console opens, and presence is subscribed to (`watch_presence` / `unwatch_presence` / `Call::WatchPresence` / `Out::Presence`) rather than polled every twelve seconds
- Device cards show the machine plus its system wallpaper, the online dot at the far right of the name, options behind an always-visible ⋯ and an order you arrange yourself; **who controls this machine** shows on all four ends with the controller's address and a per-session disconnect
- **Unlocking**: the web console keeps the login password encrypted in the browser (AES-GCM in IndexedDB), so a refresh no longer asks again; unlock passwords live in `credentials.json` next to `config.toml` — AES-256-GCM under a key derived from the machine ID, DPAPI on Windows — which ends a prompt on every read

### Picture and latency
- The host resizes to the controller's viewport, so a closed-lid Mac and a resized window both line up; bitrate is one six-step slider on all four ends instead of five fixed presets, and the A/V sync buffer goes up to 500 ms (80 ms by default)
- macOS hosts recover on their own — no frame for about two seconds rebuilds the capture stream, then the virtual display — and the controller's power menu adds **Rebuild picture**; a codec that stumbles once is no longer dropped for good, and a Windows host installed as a service finds the signed-in user's real wallpaper, Entra ID machines included

### One look across every end
- All four home screens follow one final draft: one background (`#1C1C1C`), one card face, one spacing scale; the icon is redrawn as a glowing golden broken ring in light and dark, shared by every end with no generation watermark
- Light appearance is finished (sliders, spinners, scrollbars and unlock bars are no longer hard-coded dark), and the desktop overlay bar is gone: live numbers moved to the title bar, the entries folded into one **Functions** menu with the same two levels as the phone

## Platforms

| Platform | Host | Controller | Notes |
|---|:-:|:-:|---|
| Windows 10 / 11 | ✓ | ✓ | For all users the host runs as a system service |
| macOS 13+ | ✓ | ✓ | The host needs the Screen & System Audio Recording and Accessibility permissions |
| Linux | ✓ | ✓ | The host supports X11 desktops only, software encoding for now |
| Android 7+ phones / tablets | ✓ | ✓ | Can only be watched until the accessibility service is on |
| Android TV / Google TV | — | ✓ | The remote works the menu; a TV mouse and keyboard operate the other side |
| iOS / iPadOS 17+ | View only | ✓ | Sharing uses the system screen broadcast; iOS doesn't allow controlling the device |
| Browser (web console) | — | ✓ | Chrome / Edge, Safari 16.4+, Firefox 130+ |

## Quick start

You need a reachable machine with Docker and **UDP 4433** open, and Rust, Node.js 20+ and CMake to build the client ([per-platform requirements](docs/building.md#requirements)).

**1. Deploy the relay server.** The certificate and the control-code database live in `data/` — keep that directory, or clients you have already built can no longer connect.

```bash
git clone https://github.com/might5/Qhand.git && cd qhand
docker compose up -d
docker compose logs qhand | grep fingerprint   # note the certificate's SHA-256 fingerprint
```

**2. Build the client**, compiling the server address and the fingerprint from step 1 into it (in PowerShell use `$env:QHAND_SERVER` / `$env:QHAND_SERVER_FP`). Packages land in `client/src-tauri/target/release/bundle/`.

```bash
cd client && npm install
export QHAND_SERVER=relay.example.com:4433
export QHAND_SERVER_FP=<fingerprint from step 1>
npm run tauri build
```

**3. Connect.** Install Qhand on both machines, read the 6-digit **control code** from the tray icon of the machine to be controlled, then open the console on yours and enter that code — plus the **pairing code** from its tray the first time. Both can be changed later in the console or in [`config.toml`](docs/usage.md#configuration-file). Full guide: [Usage](docs/usage.md).

## Documentation

| Document | Contents |
|---|---|
| [Usage](docs/usage.md) | Host, Windows installation, configuration file, console, quality, command line |
| [Deployment](docs/deploy.md) | Relay server settings, web console, reverse proxies |
| [Phones](docs/android.md) | [Android](docs/android.md) and [iOS](docs/ios.md): controlling, sharing, gestures, TVs |
| [Building](docs/building.md) | Per-platform requirements and packages, signing, APK |
| [How it works](docs/architecture.md) | Architecture, source layout, Windows service, video and audio pipelines, A/V sync |
| [Security](docs/security.md) | Encryption and pinning, brute-force protection, control codes and resume tokens |
| [Known limitations](docs/limitations.md) | Known issues by platform |
| [Development](docs/development.md) | Tests, debugging tools, project conventions |

## Security notes

- Sessions are end-to-end encrypted: the relay forwards bytes and knows only who connected to whom, when, and how much traffic flowed — it sees neither the screen nor the keystrokes (the web console is where that ends)
- The server knows every control code, so the first connection also needs the host's **pairing code**, which never goes through the server; TLS 1.3 with certificate pinning, brute-force protection on both codes
- The host always shows who is connected and can disconnect them, change either code, or remove paired controllers — details in [Security](docs/security.md)

## Source layout

| Directory | Contents |
|---|---|
| `crates/` | Protocol (`qhand-proto`), client-to-relay link (`qhand-link`), phone core shared by Android and iOS (`qhand-mobile`) |
| `server/` · `web/` · `client/` | Relay server and web console service; desktop client (Tauri + React), which the web console uses too |
| `android/` · `ios/` | Kotlin + Compose app, SwiftUI app, and their wrappers of the phone core |

## License and credits

MIT — see [LICENSE](LICENSE). The © notice names might5, this fork's maintainer; upstream sqlpxc's authorship is credited in the paragraph below.

Qhand began as, and is still built on, [sqlpxc](https://github.com/sqlpxc/airhand)'s Airhand: the protocol, the relay and the encoding pipeline are his original work, as is the host-side virtual display (the Windows MttVDD driver and its fill-in screen, the one built for a closed Mac lid), published under the MIT license. This line has been adding its own work on top since just after v0.3.1, well before the rename. The repository exists because that foundation was good enough to run with; questions and changes about upstream behaviour itself belong in the original repository.
