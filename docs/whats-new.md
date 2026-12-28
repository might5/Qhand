---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 880d70e56623ae1044320de3ce7fefcd_652860f4026111f2b7a2525400f8a581
    ReservedCode1: UySkk7M1vVUt6HAMgdfWIgCfNl7V1Lz4GPcInRvkJkAd3TIKkdeDEZC5BkYFjM4J1zAJZpQRsmcl1MRqMvtSZTYdXAyyGmfuxMiVT/ELg+eIxhQoqnDkKySpkQ87w9f1H8Gc3ifs0GJT1Buu1HDSxAPQPVdr8T9H5541vHddH4lrs8Jrt+nTusk81KU=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 880d70e56623ae1044320de3ce7fefcd_652860f4026111f2b7a2525400f8a581
    ReservedCode2: UySkk7M1vVUt6HAMgdfWIgCfNl7V1Lz4GPcInRvkJkAd3TIKkdeDEZC5BkYFjM4J1zAJZpQRsmcl1MRqMvtSZTYdXAyyGmfuxMiVT/ELg+eIxhQoqnDkKySpkQ87w9f1H8Gc3ifs0GJT1Buu1HDSxAPQPVdr8T9H5541vHddH4lrs8Jrt+nTusk81KU=
---

# What's new

[← Back to README](../README.md) · [简体中文](whats-new.zh-CN.md)

This branch pushes in one direction only: **running a computer hands-off from a phone, or from a big screen**. Everything below adds up to the same idea — self-fitting video, hands-off unlock, a HIG-grade phone client, a card-based console with real wallpapers, and keyboard-and-mouse control from the couch.

## Picture that fits itself

- **Adaptive resolution on both macOS and Windows hosts**: the host matches the controller's viewport automatically, so there is no preset to pick.
- **Live re-fit on macOS**: drag or resize the window and the picture follows within a second; a closed Mac lid driving an external display lines up just as well.
- **One six-step bitrate slider shared by all four ends**, replacing the five fixed presets; A/V sync buffer up to 500 ms (80 ms by default).
- **macOS hosts heal themselves**: about two seconds without a frame rebuilds the capture stream, and the virtual display too if needed; the controller's power menu also carries a **Rebuild picture** entry. A codec that wedges once no longer gets that controller kicked out for good.

## Unlock without retyping

- **The lock-screen password is delivered automatically**: once the session is up, the host is unlocked for you — no "connect, then type the password again".
- The password is never stored in the clear: it lives in `credentials.json` next to `config.toml`, keyed from this machine's identity (AES-256-GCM, DPAPI on Windows), so reads stop raising an authorization prompt.
- The web console can keep the login password encrypted in browser storage (master-password-derived key + AES-GCM), so a refresh no longer asks again.

## Phone client, rebuilt

- **The iOS client was rebuilt against HIG**: controls, hierarchy and gestures follow the platform's own rules.
- **iOS floating ball**: drags to either screen edge and snaps there, shows live frame rate and latency inside it, stretches into a pill on a long press.
- The ball and every panel share one **Liquid Glass** surface (system glass on iOS 26, a matching self-drawn glass below it).
- **Android mirrors it**: the same menu groups, "More" expands in place, five fingers tapping toggles the soft keyboard, the area reported to the host keeps clear of the phone's rounded corners, and a portrait disconnect returns to the list.
- **The macOS scroll wheel was tuned on purpose**: scrolling tracks the hand instead of stepping.

## Modern UI and console

- **Card-based layout, with real wallpapers as card covers**: each device card draws that system's chassis and fills it with the system's signature wallpaper, not a generic placeholder; a Windows host installed as a service still resolves the logged-in user's real wallpaper (Entra ID machines included).
- The online dot sits at the right end of the device name, parameters fold into a persistent ⋯ menu, and **the user orders the devices**.
- **"Who is controlling this machine" is visible on all four ends**: each controller is listed by address and can be dropped on its own.
- Light appearance filled in (sliders, spinners, scrollbars and the unlock bar are no longer hard-coded dark); the desktop overlay info bar is gone, real-time numbers moved into the title bar, entries folded into a **function menu** the way the phone does it, and the tray menu jumps straight to settings.

## Keyboard and mouse on the big screen

- **A TV with a keyboard and mouse drives the other computer**: the remote drives the menu, the keyboard and mouse drive the peer — the big screen becomes a wireless desk, so a projector with a TV box can run a Mac from the living room.
- An external keyboard's Esc goes to the other computer instead of becoming Android's back; a mouse gets a visible cursor inside the menu and taps no longer fall through to the picture.
- A TV fits the screen as soon as it connects, with no extra "fit current picture" tap.

## Getting connected

- **Nearby devices are found automatically and connect in one tap**: same-subnet peers go direct, without the relay.
- **Presence is live**: polling became a subscription (`watch_presence` / `unwatch_presence` / `Call::WatchPresence` / `Out::Presence`), so the online dot is right the moment the console opens; presence has three states — online, offline, pending — and pending draws no dot.
- **The controller link stays up**: it connects before the window is built and lingers ten minutes after it closes, so the link no longer dies with the window.
- The first successful connection **remembers the peer's pairing code and public key**; connecting to an unpaired machine from **Nearby** asks for the pairing code on the spot instead of waiting ten seconds to say "connection closed".
- Discovery no longer lists this machine as another device (most visible with a machine-wide Windows install: the host runs inside a SYSTEM service and the UI process cannot open its private key).
- When no peer broadcast arrives, **Nearby** takes a LAN address by hand (port 60000 by default).

## Foundations

- **Sessions are end-to-end encrypted**: the relay forwards bytes and sees neither the screen nor the keystrokes (the web console is the one exception).
- **Two layers of codes — control code plus pairing code**, and the pairing code never goes through the server; TLS 1.3 with certificate pinning, brute-force protection on both.
- **Platform coverage**: Windows 10 / 11, macOS 13+, Linux (X11), Android 7+, Android TV / Google TV, iOS / iPadOS 17+ (view-only), browser console.
- **One look across four ends**: one base colour (`#1C1C1C`), one card surface, one spacing scale; the icon is redrawn as a glowing golden broken ring in light and dark, identical everywhere, with no generated-watermark artefacts.
*（内容由AI生成，仅供参考）*
