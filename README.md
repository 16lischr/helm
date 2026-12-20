<div align="center">

<img src="docs/icon.png" width="112" alt="Helm app icon — an amber ship's wheel with a cursor at its hub on a deep teal tile">

# ⛵ Helm

### Your Mac. In your pocket.

**A free, open-source remote desktop for iPhone and iPad.**
Native SwiftUI on both ends, ScreenCaptureKit + VideoToolbox H.264 streaming on the Mac, direct touch and keyboard control, and an end-to-end encrypted session you actually own.

[![Platform](https://img.shields.io/badge/platform-iOS%2018%2B%20%C2%B7%20iPadOS%2018%2B%20%C2%B7%20macOS%2015%2B-black)](#-getting-started)
[![Swift](https://img.shields.io/badge/Swift-6%20protocol%20%C2%B7%20SwiftUI-orange?logo=swift&logoColor=white)](#-under-the-hood)
[![Encryption](https://img.shields.io/badge/encryption-X25519%20%2B%20ChaCha20--Poly1305-2ea44f)](docs/PROTOCOL.md)
[![License](https://img.shields.io/badge/license-MIT-007AFF)](LICENSE)
[![Status](https://img.shields.io/badge/status-v0.1.0%20preview-FFB454)](#-status--roadmap)

<img src="docs/screenshots/ipad-session.png" alt="Helm on iPad Pro in landscape: a live streamed Mac desktop with a floating control bar and keyboard bar" width="860">

</div>

> [!NOTE]
> **Helm is an early v0.1.0 preview — and the core is real.** Pairing, encrypted reconnect, H.264 streaming and the iPhone/iPad UI run end-to-end in this repo. The screenshots on this page come from the real iPhone and iPad apps talking to the real Mac host using its **built-in demo feed** (a synthetic desktop streamed through the same encoder and encrypted channel), because the build machine had not been granted Screen Recording or Accessibility. On your Mac, grant those two permissions on first launch to stream and control the live display. Read [Demo mode & screenshots](#-demo-mode--screenshots) for the exact commands.

---

## 📸 Screenshots

| 🖥️ Helm Host · pairing desk | 📱 iPhone · your Macs |
| :---: | :---: |
| <img src="docs/screenshots/host-pairing.png" width="560" alt="Helm Host window with QR code, pairing code K7QM 92XD 4FHT, address picker and paired devices"> | <img src="docs/screenshots/iphone-home.png" width="250" alt="Helm on iPhone showing two saved Macs and an option to add another"> |
| **📱 iPhone · live session** | **📱 iPad Pro · live session** |
| <img src="docs/screenshots/iphone-session.png" width="250" alt="Helm on iPhone streaming the demo Mac desktop with on-screen modifier keys and keyboard bar"> | <img src="docs/screenshots/ipad-session.png" width="560" alt="Helm on iPad Pro in landscape streaming the demo Mac desktop with a full keyboard bar"> |

<p align="center">
  <img src="docs/screenshots/ipad-hidden.png" width="860" alt="Helm immersive mode on iPad: the remote desktop fills the screen, every control and the status bar are hidden, and a single floating eye button sits in the top-right corner">
  <br>
  <sub><b>🙈 Immersive mode</b> — hide every control and the status bar with one button. The floating eye restores them.</sub>
</p>

<p align="center"><sub>Simulator screenshots. The remote desktop shown is Helm's own <code>-demo</code> feed — the pairing, encryption, H.264 encoding/decoding and input protocol are the real pipeline.</sub></p>

---

## 💡 The idea

[Screens](https://screens.app) proved how good a remote desktop app can feel on Apple devices. It is also closed source and paid. Helm asks a simple question:

> **What if the remote desktop you use every day was free, open source, auditable, and built from Apple's own frameworks?**

- ⛵️ **No subscription, no account, no cloud.** MIT licensed from the first commit. Nothing phones home.
- 🧱 **Native on both sides.** SwiftUI on iPhone, iPad and Mac; `ScreenCaptureKit` + `VideoToolbox` on the Mac; `AVSampleBufferDisplayLayer` on the client.
- 🔐 **Encrypted at the app layer.** Ephemeral X25519, HKDF-SHA256 and ChaCha20-Poly1305 — no TLS certificate ceremony, no plaintext VNC.
- 📱 **Trackpad-style touch, not “finger covers the screen”.** Drag to move the Mac pointer relatively, tap to click where the pointer already is, hold to grab, two-finger tap to right-click, two-finger drag to scroll. Sticky ⌘⌃⌥⇧ keys and a dedicated keys sheet complete the set — and one button hides every control when you just want to watch the stream.
- 🌍 **Works where you are.** Directly on your LAN, or through a private overlay network such as Tailscale — your pick, never a third-party relay.

---

## ✨ Features

### 📺 Streaming
- **Low-latency H.264** via VideoToolbox real-time encoding, with no B-frames and a keyframe at least every two seconds.
- **Adaptive output size and frame budget.** Captures the main display with ScreenCaptureKit and scales to the selected preset; the demo feed runs at 1440×900.
- **Three quality presets**, changeable live from the session menu:

  | Preset | Resolution cap | Frame rate | Bitrate |
  | --- | --- | --- | --- |
  | 🪶 Data saver | 1600 px | 24 fps | 2.5 Mbps |
  | ⚖️ Balanced | 2560 px | 30 fps | 6 Mbps |
  | 💎 Sharp | 3456 px | 60 fps | 12 Mbps |

- **Bounded outbound queue** drops stale delta frames instead of building latency when the network falls behind.
- **Live stats** — fps and Mbps are reported once per second and shown in the session header.

### 🖱️ Trackpad-style control
- **Your finger never warps the pointer.** Touching the screen does not jump the Mac cursor under your fingertip, so you can see the whole desktop while you work.
- **One-finger drag** → moves the pointer relative to its current position (`1.8×` touch-delta scaling on the host, clamped to the captured display).
- **Tap** → left click at the pointer’s current location. **Double/triple tap** → double/triple click.
- **Hold still (~0.4 s), then drag** → presses and holds the left button, so dragging continues relative to the pointer. Perfect for selecting text, moving windows and sliders. Release to drop.
- **Two-finger tap** → right click at the pointer’s current location (also available in the session ••• menu).
- **Two-finger drag** → smooth vertical/horizontal scroll with fractional deltas accumulated on the Mac.
- **Sticky modifiers** — tap ⌃ ⌥ ⇧ ⌘ in the bottom bar to latch one or more, then click or press a key. Modifiers apply to the next click/key and auto-release.
- **Keys sheet** — send literal Unicode text, Esc, Tab, Return, Delete, Forward Delete, arrows, Home/End, plus shortcuts like ⌘C, ⌘V, ⌘X, ⌘Z, ⇧⌘Z, ⌘A, ⌘S, ⌘W, ⌘Tab, ⌘Space and ⌘Q.
- **Hide the interface** — the **eye-slash button** in the session header hides the top bar, bottom key bar, gradients, hint and status bar. A small floating **eye** button in the top-right corner brings everything back. The stream fills the screen in between.
- Input is queued in order and encrypted with the same channel as video.

### 🔐 Pairing and security
- **One QR scan** (or paste a `helm://pair?...` link, or type the address + 12-character code).
- **Pairing code:** 12 symbols, ~59 bits of entropy, grouped `K7QM-92XD-4FHT` — rotate it any time without unpairing existing devices.
- **Pause pairing** without disconnecting paired devices.
- **Mutual authentication:**
  - Pairing uses HMAC-SHA256 proofs over a transcript of every handshake field.
  - Reconnects use Ed25519 signatures; the iPad pins the Mac's key and the Mac pins the iPad's key.
  - Scanning a QR code pins the Mac identity out-of-band, so a different machine answering at the same IP is rejected before any proof is sent.
- **Forward-secret sessions:** fresh X25519 keys per connection, HKDF-SHA256 directional keys, ChaCha20-Poly1305 with per-direction counters.
- **Revoke a device** from the host; its key is removed and its active sessions end immediately.
- Full details: [`docs/PROTOCOL.md`](docs/PROTOCOL.md) and [`SECURITY.md`](SECURITY.md).

### 🖥️ Helm Host on macOS
- A proper onboarding window: QR code, segmented pairing code, address picker, copy-link, live session monitor, paired-device list, and **Allow new pairings** toggle.
- **Native menu bar item** (`sailboat.fill`): show window, copy pairing link, pause/resume pairing, end sessions, quit.
- **Permission checklist** for Screen Recording and Accessibility with one-click jumps to the right System Settings pane.
- **Multi-address picker** lists LAN interfaces and Tailscale (`100.x`) addresses; the QR code and link follow your choice.
- **Quality for new sessions** menu; clients can override per session.
- Up to **four concurrent encrypted sessions**, each with its own stats and End button.

### 📱 Helm on iPhone & iPad
- Deep-ocean visual language with original ship's-wheel mark and app icon drawn in SwiftUI / CoreGraphics.
- **Saved Macs** with last-connected time, tap-to-connect cards, and context-menu copy-address / forget.
- **Pairing sheet** with camera QR scanning, clipboard-link detection, manual entry, live code formatting and pinned-identity notice.
- **Full-screen session** with relative trackpad gestures, persistent top controls, quality menu, disconnect, reconnection and “Pair again” recovery.
- **Thoughtful errors:** “Nothing answered at 192.168.1.13:4356…”, wrong code, paused pairing, unpinned-identity mismatch, revoked device, timeout.
- **Immersive mode:** one tap on **Hide interface** removes every overlay and the status bar; the unobtrusive eye button restores them.
- **iPad:** runs full-screen in every orientation; in landscape the stream fills the stage with the key bar beneath it.

### 🧪 Built for development
- **`-demo` host mode** generates an animated synthetic Mac desktop and pushes it through the real H.264 encoder and encrypted protocol. No Screen Recording or Accessibility needed — ideal for trying Helm on any Mac and for simulator tests.
- **`HelmKit` Swift package** contains the complete protocol, crypto, secure channel, wire messages and Network.framework transport — reusable and testable without a UI.
- **12 automated tests** including real TCP loopback handshake, tampered-ciphertext rejection, wrong-code rejection, pairing-window closure, unpaired reconnect refusal and transcript/key pinning checks.

---

## 🧭 How it works

```text
┌──────────────────────────────┐                         ┌────────────────────────────────┐
│ Helm on iPhone / iPad        │                         │ Helm Host on macOS             │
│                              │   encrypted TCP :4356   │                                │
│  AVSampleBufferDisplayLayer ◀┼──── H.264 video ────────┼─ ScreenCaptureKit / -demo feed │
│  VideoToolbox decode         │   ChaCha20-Poly1305     │  VideoToolbox H.264 encode     │
│                              │                         │                                │
│  TouchCanvasView             │                         │  InputInjector (CGEvent)       │
│  trackpad gestures → event ──┼──── input events ──────▶│  relative move · buttons · keys│
│                              │                         │                                │
│  HelmKit handshake ──────────┼── X25519 · HKDF · HMAC ─┼─ HelmKit handshake             │
│  QR scan / manual code       │   Ed25519 on reconnect  │  QR + 12-digit code            │
└──────────────────────────────┘                         └────────────────────────────────┘
```

| Layer | Where | What it does |
| --- | --- | --- |
| **HelmKit** | `Packages/HelmKit` | Versioned handshake, transcript hashing, X25519 + HKDF + ChaCha20-Poly1305, pairing links/codes, wire codecs, `NWFrameTransport` |
| **Helm Host** | `Host/` | SwiftUI host desk, `HostVault` + `HostServer`, ScreenCaptureKit capture, demo desktop generator, VideoToolbox encoder, Quartz input injection, menu bar item |
| **Helm** | `Client/` | SwiftUI home, pairing sheet, QR scanner, session controller, ordered input pump, `AVSampleBufferDisplayLayer` video sink, touch canvas, keys sheet |
| **Shared** | `Shared/` | Helm theme, brand mark, ocean backdrop, glass controls |

### 🔐 Security at a glance

```text
Pairing code ──HKDF──▶ codeKey ──HMAC-SHA256(transcript)──▶ mutual proof
Ephemeral X25519 ──▶ shared secret ──HKDF-SHA256(salt = SHA256(transcript))──▶ c2h / h2c keys
Every frame ──▶ ChaCha20-Poly1305(4 zero bytes ‖ 64-bit counter, AAD = "c2h"/"h2c")
```

- The **only** out-of-band secret is the 12-character pairing code (or the QR code, which carries it plus the host's identity key).
- The Mac's identity key lives in Application Support with `0600` permissions; the iPad's signing key stays in the Keychain.
- Pairing is refused while **Allow new pairings** is off, and rotating the code does not disturb already-paired devices.
- Helm speaks raw TCP and has **no relay or cloud fallback**. Use it on a trusted LAN or a private overlay network (Tailscale/WireGuard).
- ⚠️ The protocol has not been professionally audited. See [`SECURITY.md`](SECURITY.md).

---

## 🛠️ Getting started

**Requirements:** Xcode 26 or newer (developed and tested with Xcode 27.3 on macOS 27.3 and iOS 27.2 simulators). Deployment targets are **iOS/iPadOS 18.0+** and **macOS 15.0+**.

```bash
git clone https://github.com/16lischr/helm.git
cd helm
open Helm.xcodeproj
```

`Helm.xcodeproj` is checked in. If you edit [`project.yml`](project.yml), regenerate it with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
```

### 🖥️ 1 · Run the Mac host

1. Select the **HelmHost** scheme and **My Mac**, then Run.
2. The host window appears with a QR code and pairing code and immediately starts listening on port `4356` (or the next free port up to `4366`).
3. Grant the two permissions from the sidebar as needed:
   - **Screen Recording** — lets Helm Host capture the live display. macOS may ask you to relaunch the app after granting it.
   - **Accessibility** — lets taps, drags, scrolls and keystrokes reach apps. Until this is on, you can see the screen but not control it (the client shows a notice).
4. *(Optional)* Install [Tailscale](https://tailscale.com) on the Mac, then pick its `100.x` address in the host's address picker to make the QR code work from anywhere on your tailnet.

Or from the command line:

```bash
xcodebuild -project Helm.xcodeproj -scheme HelmHost -configuration Debug \
  -derivedDataPath build/DerivedData build
open "build/DerivedData/Build/Products/Debug/Helm Host.app"
```

### 📱 2 · Run Helm on iPhone or iPad

1. Select the **Helm** scheme and an iPhone/iPad simulator or your device.
2. For a physical device, choose your own team under **Signing & Capabilities** (the checked-in project uses team `TNTZCC6VH6` for the iOS target). Simulator builds need no signing setup.
3. Run, then tap **Scan pairing QR** and point the camera at the host window. No camera? Tap **Enter address & code** and type the address, port and 12-character code, or paste a pairing link copied from the host.

```bash
xcodebuild -project Helm.xcodeproj -scheme Helm -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build/DerivedData build
```

The first connection prompts for **Local Network** access on iOS — allow it so Helm can reach your Mac. Camera access is only requested when you open the QR scanner.

---

## 🎮 Using Helm

### 📱 Gestures

| Gesture | What happens on the Mac |
| --- | --- |
| ↔️ **One-finger drag** | Moves the pointer relative to where it is — it never jumps to your finger |
| 👆 **Tap** | Left click at the pointer’s current location and clears any latched modifier |
| 👆👆 **Double / triple tap** | Double / triple click at the pointer |
| ✊ **Hold (~0.4 s), then drag** | Holds the left button (grab) and drags — select text, move windows, draw; release to drop |
| ✌️ **Two-finger tap** | Right click at the pointer |
| ✌️ **Two-finger drag** | Scroll vertically and horizontally |
| ⌨️ **Key bar** | Latch ⌃ ⌥ ⇧ ⌘, then tap the screen or a key; tap **⌨︎** to open the keys sheet |
| 🔤 **Keys sheet** | Type Unicode text, special keys and common shortcuts |
| 🙈 **Eye-slash button** | Hides the top bar, key bar, hint and status bar for a pure stream |
| 👁️ **Floating eye button** | Appears top-right while the interface is hidden; tap to bring the controls back |

### 🖥️ Host controls

| Control | What it does |
| --- | --- |
| **Allow new pairings** | Opens/closes pairing. Already-paired devices can still reconnect while it is off. |
| **New code** | Rotates the pairing code and QR immediately. Existing pairings stay valid. |
| **Address picker** | Switches between LAN and Tailscale `100.x` addresses. The QR and copied link follow it. |
| **Copy link** | Copies the current `helm://pair?...` link — paste it into Helm's manual tab. |
| **Paired devices → ×** | Revokes that device's key and ends any active sessions it owns. |
| **At the helm → End** | Ends a live session (the client can reconnect). |
| **New sessions → menu** | Sets the default quality for new connections (`Balanced` in the screenshots). |
| **Menu bar sailboat** | Show the window, copy the link, pause/resume pairing, end sessions, quit. Closing the window keeps Helm listening in the menu bar. |

### 🌍 Away from home with Tailscale

1. Install Tailscale on the Mac and on the iPhone/iPad and sign both into the same tailnet.
2. On the host, open the address picker under the pairing code and choose the `100.x` **Tailscale** address. The QR code and link update.
3. Pair the device (scan/paste) and connect. Traffic goes directly between your devices over WireGuard — Helm never sees it and has no relay of its own.

> Port `4356/tcp` must be reachable between the two devices. On the same LAN that is automatic; over Tailscale it is too, as long as both are connected.

---

## 🧪 Demo mode & screenshots

Helm ships a **demo feed** for development on machines without Screen Recording/Accessibility and for deterministic UI tests. It draws an animated “Helm Notes” Mac desktop in CoreGraphics and sends it through the **real** H.264 encoder, encryption, transport, decoder and client UI. Input events are accepted and shown as “Last input” on the host instead of being injected.

Host launch arguments:

| Argument | Effect |
| --- | --- |
| `-demo` | Use the synthetic desktop feed instead of ScreenCaptureKit; no permissions required |
| `-pairCode K7QM-92XD-4FHT` | Use a fixed pairing code (otherwise one is generated and persisted) |
| `-hostName "Christian's MacBook Pro"` | Override the advertised Mac name |
| `-port 4356` | Preferred listening port |
| `-address 127.0.0.1` | Preferred address shown in the QR/link |
| `-snapshot /path/host.png` | Write a PNG of the host window after launch and quit (used for the README) |

Client launch arguments:

| Argument | Effect |
| --- | --- |
| `-previewHosts` | Show two sample Macs on the home screen (in-memory preview) |
| `-autoPair "helm://pair?..."` | Pair and jump straight into a session at launch |
| `-autoConnect "Christian"` | Connect to an already-saved Mac whose name matches |
| `-landscape` | Ask iPad to rotate to landscape (used for screenshots) |
| `-hideInterface` | Start a session with the interface hidden (used to verify immersive mode) |

Example — host on the left, simulator on the right:

```bash
# 1. Host in demo mode
open "build/DerivedData/Build/Products/Debug/Helm Host.app" --args \
  -demo -pairCode K7QM-92XD-4FHT -hostName "Christian's MacBook Pro"

# 2. Home screen preview
xcrun simctl launch booted studio.helm.app -previewHosts

# 3. Pair + connect automatically to the demo host
xcrun simctl launch booted studio.helm.app \
  -autoPair "helm://pair?host=127.0.0.1&port=4356&code=K7QM-92XD-4FHT&name=Mac"

# 4. Take a device screenshot
xcrun simctl io booted screenshot docs/screenshots/iphone-session.png
```

> The auto-pair link above intentionally omits the host `key=` parameter so it can be typed on one line. A real QR code includes the Mac's Ed25519 key and HELM pins it out-of-band. For a manual test that pins the key, copy the pairing link from Helm Host and paste it into the pairing sheet.

**Honest status of verification in this repo's build environment:**

- ✅ Tested end-to-end on this machine: real Mac host process ↔ iPhone 18 Pro simulator ↔ iPad Pro 13-inch simulator, pairing, encrypted trusted reconnect, 1440×900 H.264 encode/decode, live stats, quality messages, demo-feed input events, screenshots.
- ✅ Automated tests cover protocol edge cases including a real TCP loopback round trip.
- ⚠️ Not exercised by automated tests: real touch gestures on physical hardware and two-device multi-touch feel (the simulator has no scripted touch input in this repo), the live ScreenCaptureKit capture and `CGEvent` injection into other apps (Screen Recording/Accessibility were not granted to the test build), and the physical camera QR scanner. The code paths are implemented and compile; the hidden-interface mode was verified in the simulator via `-hideInterface`.

---

## 🗂️ Repository layout

```text
helm/
├── Helm.xcodeproj/            Generated Xcode project (HelmHost + Helm)
├── project.yml                XcodeGen source of truth
├── Packages/
│   └── HelmKit/               🔐 Protocol, crypto, wire codecs, NW transport
│       ├── Sources/HelmKit/
│       │   ├── Protocol.swift         messages, pairing links, input events
│       │   ├── Handshake.swift        X25519 / HKDF / HMAC / Ed25519 proofs
│       │   ├── SecureChannel.swift    ChaCha20-Poly1305 actor
│       │   └── NWFrameTransport.swift Network.framework TCP framing
│       └── Tests/HelmKitTests/        12 Swift Testing tests
├── Host/                      🖥️ Helm Host menu-bar + pairing app
│   ├── HelmHostApp.swift              AppDelegate, window, status item
│   ├── HostModel.swift                UI state, persistence, permissions
│   ├── HostServer.swift               listener, port fallback, sessions
│   ├── HostSession.swift              per-client video/input pipeline
│   ├── ScreenCaptureEngine.swift      ScreenCaptureKit capture
│   ├── H264Encoder.swift              VideoToolbox low-latency encoder
│   ├── DemoFrameSource.swift          synthetic desktop for -demo
│   ├── InputInjector.swift            Quartz mouse/key/text injection
│   └── Views/HostRootView.swift       pairing desk UI
├── Client/                    📱 Helm for iPhone & iPad
│   ├── HelmApp.swift                  SwiftUI app + orientation helper
│   ├── ClientModel.swift              saved hosts, pairing, sessions
│   ├── SessionController.swift        handshake, receive loop, input pump
│   ├── VideoDecoder.swift             H.264 → AVSampleBufferDisplayLayer sink
│   ├── Views/                         Home, Pairing, QR scanner, Session, Keyboard, Touch canvas
│   └── Assets.xcassets/               iOS app icon
├── Shared/                    🎨 HelmTheme, brand mark, backdrop, glass controls
├── docs/
│   ├── PROTOCOL.md            wire protocol v2 (handshake, crypto, trackpad input, messages)
│   ├── icon.png               app icon used in this README
│   └── screenshots/           README images
├── scripts/
│   └── generate_app_icon.swift    draws both app icons with CoreGraphics
├── SECURITY.md
├── LICENSE                    MIT
└── README.md
```

---

## 🧱 Under the hood

- **Swift 6** language mode for `HelmKit` with strict concurrency; app targets compile in Swift 5 mode under the Swift 6 toolchain. SwiftUI throughout; zero third-party dependencies.
- **Pairing math:** X25519 (`Curve25519.KeyAgreement`), HKDF-SHA256, HMAC-SHA256 and Ed25519 (`Curve25519.Signing`) via CryptoKit.
- **Channel:** ChaCha20-Poly1305 with a per-direction 64-bit counter nonce and direction-bound AAD.
- **Framing:** `UInt32` big-endian length prefix on TCP with `NWProtocolTCP.Options.noDelay = true`; partial reads are buffered so header+body arriving in one read is handled correctly.
- **Video:** AVCC H.264 frames; SPS/PPS repeated on every keyframe; the client creates a `CMVideoFormatDescription` and enqueues `CMSampleBuffer`s with explicit timing/size and `DisplayImmediately`.
- **Networking:** port `4356` (HELM on a keypad), automatic fallback `4357…4366`; IPv4 interface enumeration via `getifaddrs`; Tailscale `100.64.0.0/10` addresses surfaced in the picker.
- **Persistence:** host state in `~/Library/Application Support/HelmHost/state.json` (`0600`), host identity in `identity.key` (`0600`); client device identity in the Keychain; saved Macs in `UserDefaults`.
- **Tests:** `swift test --package-path Packages/HelmKit` — 12 tests in 4 suites:

  ```text
  ✔ Pairing links and codes      (3 tests)
  ✔ Secure channel               (2 tests)
  ✔ Pairing and trusted sessions (6 tests)
  ✔ Network transport            (1 real-TCP test)
  ```

---

## 🚧 Status & roadmap

| | |
| --- | --- |
| ✅ **Working in v0.1.0** | Pairing (QR/link/manual), encrypted trusted reconnect, H.264 demo-feed streaming, iPhone/iPad session UI, relative trackpad gestures, hide-interface mode, sticky modifiers, keys sheet, quality switching, saved Macs, revocation, host pairing desk + menu bar item, demo mode, 12 automated tests |
| 🧪 **Implemented, needs real-machine verification** | ScreenCaptureKit live display capture, Accessibility/CGEvent injection, physical camera QR scanning, on-device signed builds, Tailscale address path |
| 🚧 **Not yet** | Audio streaming, clipboard sync, file transfer, multi-display picker, NAT traversal/relay, TestFlight/App Store distribution, Apple Watch/visionOS clients, Windows/Linux hosts |
| 🗺️ **Next up** | Live-display soak testing with permissions granted, adaptive bitrate based on client stats, pinch-to-zoom/pan for large desktops, clipboard text sync, reconnect on network change, local-network wake/awake assertions, notarized host DMG |

Helm is an early project: expect rough edges, missing conveniences and protocol changes before `1.0`. Issues and PRs are welcome.

---

## 🤝 Contributing

1. Fork the repo and create a branch: `git checkout -b feature/your-idea`.
2. Run `swift test --package-path Packages/HelmKit` before opening a PR.
3. Keep protocol changes backward-thought-through: bump `HelmProtocol.version` and update [`docs/PROTOCOL.md`](docs/PROTOCOL.md) and the tests.
4. UI changes: include a simulator screenshot (light on pixels, heavy on honesty 😄).
5. Be kind. This is a hobby project that wants to be useful.

If you find a security issue, please use GitHub's private vulnerability reporting instead of a public issue — see [`SECURITY.md`](SECURITY.md).

---

## 📄 Credits & disclaimer

- **Helm** is an independent personal project by [Christian Liso](https://github.com/16lischr), built in the spirit of loving great remote-desktop UX and wanting an open, free alternative.
- Built with Apple's **SwiftUI, ScreenCaptureKit, VideoToolbox, Network, CryptoKit, AVFoundation** and **CoreGraphics**. System icons are SF Symbols; the Helm wheel mark, app icon and demo desktop artwork are original project artwork.
- [Screens](https://screens.app) is a product of Edovia; Helm is **not affiliated with, sponsored or endorsed by** Edovia, Apple, Tailscale, or the Kubernetes Helm project. No third-party logos or assets are bundled.
- The demo desktop and README screenshots are generated locally by Helm itself.
- Licensed under the [MIT License](LICENSE).

<div align="center">

**Untie the lines. Take the helm. ⛵️**

<sub>Free forever · Open source · Yours.</sub>

</div>
