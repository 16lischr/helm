# Helm wire protocol v2

Helm runs a small custom protocol over TCP. This document describes exactly
what is on the wire so the implementation can be reviewed and reimplemented.

- Default port: **4356** (HELM on a phone keypad). If that port is busy, Helm
  Host tries `4357` through `4366`.
- Every transport frame is `[big-endian UInt32 length][payload]`.
- Maximum frame size: **24 MiB**. Handshake messages are capped at **64 KiB**.
- Binary integers are big-endian unless stated otherwise.

There are three phases: a plaintext JSON handshake, an encrypted channel, and
encrypted wire messages.

---

## 1. Handshake

Before any encrypted traffic, both peers exchange length-prefixed UTF-8 JSON
objects. A failed handshake produces `{"error":"code"}` and closes the socket.

```text
Client                                              Host
  |-- ClientHello ----------------------------------->|
  |<-------------------------------------- ServerHello|
  |-- AuthProof (client) --------------------------->|
  |<------------------------------ AuthProof (host) -|
  |============ encrypted channel established =======|
```

### 1.1 Messages

```jsonc
// ClientHello
{
  "v": 2,
  "mode": "pair" | "trusted",
  "clientId": "<base64 Ed25519 public key, 32 bytes>",
  "ephemeral": "<base64 X25519 public key, 32 bytes>",
  "nonce": "<base64 random 16 bytes>",
  "name": "iPad Pro"                         // max 64 characters
}

// ServerHello
{
  "v": 2,
  "ephemeral": "<base64 X25519 public key, 32 bytes>",
  "nonce": "<base64 random 16 bytes>",
  "hostId": "<base64 Ed25519 public key, 32 bytes>",
  "hostName": "Christian's MacBook Pro"     // max 64 characters
}

// AuthProof — `proof` is base64 of either a 32-byte HMAC or a 64-byte Ed25519 signature
{ "proof": "<base64>" }
```

The host checks the version, field sizes, and mode before replying. Error
codes seen in the wild:

| Code | Meaning |
| --- | --- |
| `malformed_hello`, `malformed_proof` | Undecodable or wrong-size field |
| `unsupported_version` | `v` is not `2` |
| `pairing_closed` | Host is not accepting new pairings |
| `pairing_rejected` | Client HMAC did not verify |
| `client_not_paired` | Trusted-mode client key is unknown or was revoked |
| `authentication_failed` | Trusted-mode client signature did not verify |

### 1.2 Transcript

Both sides build the same transcript by concatenating length-prefixed
(`UInt32` big-endian byte count) fields, then hashing with SHA-256:

```text
"helm/handshake/v2"
clientId
clientEphemeral
clientNonce
mode                      // UTF-8 "pair" or "trusted"
clientName                // UTF-8
hostId
hostEphemeral
hostNonce
hostName                  // UTF-8
```

Call the SHA-256 digest `T`.

### 1.3 Shared secret and session keys

```text
shared = X25519(myEphemeralPrivateKey, peerEphemeralPublicKey)   // 32 bytes
sessionKey = HKDF-SHA256(ikm = shared, salt = T,
                         info = "helm/session/v1", length = 32)
c2h = HKDF-SHA256(ikm = sessionKey, salt = empty,
                  info = "helm/c2h/v1", length = 32)
h2c = HKDF-SHA256(ikm = sessionKey, salt = empty,
                  info = "helm/h2c/v1", length = 32)
```

The client encrypts with `c2h` and decrypts with `h2c`; the host does the
opposite. Every handshake is forward-secret because the X25519 keys are fresh
and discarded after the session.

### 1.4 Pairing mode

```text
codeKey = HKDF-SHA256(ikm = UTF8(normalizedCode), salt = "helm/pair-key/v1",
                      info = "pair", length = 32)
```

Client proof: `HMAC-SHA256(codeKey, "helm/pair-client/v1" || T)`.

Host proof: `HMAC-SHA256(codeKey, "helm/pair-host/v1" || T)`.

The host only adds the client key to its paired list after the client proof
verifies. The client verifies the host proof before saving the host. If the
client connected from a QR code or pasted link that carried a host key
(`key=` in the link), it also checks `ServerHello.hostId` against that pinned
key and aborts with `hostKeyMismatch` before sending its proof.

Normalization of the pairing code: uppercase, remove every non-alphanumeric
character, then require exactly 12 symbols from the alphabet
`23456789ABCDEFGHJKMNPQRSTVWXYZ` (30 symbols, ~59 bits).

### 1.5 Trusted mode

Used for every reconnect after pairing.

- Client proof: Ed25519 signature by `clientId` over
  `"helm/trusted-client/v1" || T`.
- Host checks `clientId` is in its paired list and verifies the signature.
- Host proof: Ed25519 signature by `hostId` over
  `"helm/trusted-host/v1" || T`.
- Client verifies the host signature with its pinned `hostId`.

### 1.6 Pairing links

```text
helm://pair?host=192.168.1.13&port=4356&key=<base64url>&code=K7QM92XD4FHT&name=Christian%27s%20MacBook%20Pro
```

`key` is the unpadded base64url encoding of the host's 32-byte Ed25519 public
key. It is optional for manual pairing; when present the client pins it.
`code` may be formatted or normalized.

---

## 2. Encrypted channel

After both proofs are exchanged, every frame payload is:

```text
ciphertext || 16-byte Poly1305 tag
```

- Algorithm: **ChaCha20-Poly1305** (CryptoKit `ChaChaPoly`).
- Nonce (12 bytes): 4 zero bytes followed by the 8-byte big-endian counter.
  Each direction starts at counter `0` and increments by one per frame.
- AAD: ASCII `c2h` for client→host frames, `h2c` for host→client frames.
- Decryption failure (tamper, replay, reorder, truncation) is fatal and closes
  the session.
- Counters are 64-bit and are never reused within a session.

---

## 3. Encrypted wire messages

After decryption, the plaintext starts with a one-byte type.

| Type | Name | Payload |
| --- | --- | --- |
| `0x01` | Video | Binary, see below |
| `0x02` | Control | JSON-encoded `ControlMessage` |
| `0x03` | Input | JSON-encoded `InputEvent` |
| `0x04` | Ping | Empty |
| `0x05` | Pong | Empty |

Control and input messages use Swift's synthesized `Codable` representation of
Swift enums with associated values. Both apps and `HelmKit` ship from the same
version, so these JSON shapes are an internal contract rather than a
language-neutral schema. The semantic messages are:

```swift
enum ControlMessage {
  case sessionInfo(SessionInfo)   // hostName, displayName, pixelWidth/Height, pointWidth/Height
  case ping(UInt64), pong(UInt64)
  case stats(SessionStats)        // fps, megabitsPerSecond (sent once per second)
  case setQuality(VideoQuality)   // dataSaver | balanced | sharp (client → host)
  case notice(String)             // non-fatal host hint, e.g. Accessibility is off
  case error(String)
  case disconnect(String)
}

enum InputEvent {
  case pointerMove(dx, dy, modifiers)             // relative touch deltas, never absolute x/y
  case mouseDown(button, modifiers)               // button: left | right, at current pointer
  case mouseUp(button, modifiers)                 // at current pointer
  case click(button, count, modifiers)            // at current pointer; count = 1...3
  case scroll(dx, dy, modifiers)                  // at current pointer
  case key(code, modifiers)                       // macOS virtual key code
  case text(String)                               // Unicode text
}
```

`modifiers` is a `UInt8` bitmask: `1 = ⌘`, `2 = ⌃`, `4 = ⌥`, `8 = ⇧`.
`pointerMove` and `scroll` deltas are raw touch movements in device points.

Pointer input is **trackpad-style**:

- The client never sends absolute coordinates. `pointerMove` is added to the
  Mac's current cursor position, so touching the screen never warps the pointer
  underneath the finger and never hides the content being viewed.
- While no button is held, `pointerMove` produces `mouseMoved`. After
  `mouseDown` (for example after a hold-to-grab gesture) it produces
  `leftMouseDragged` / `rightMouseDragged` until `mouseUp`.
- `click`, `mouseDown`, `mouseUp` and `scroll` act at the pointer's current
  location. Before handling them the host re-syncs its tracked cursor with the
  real system pointer if it is on the captured display.
- The host scales pointer deltas by `1.8` and scroll deltas by `1.8`, clamps
  the pointer to the captured display, and accumulates fractional scroll
  remainders.

Client gesture mapping: one-finger drag moves the pointer, tap clicks, holding
still for ~0.4 s then dragging holds the left button, two-finger tap
right-clicks, and two-finger drag scrolls.

### 3.1 Video frame

```text
byte 0        type = 0x01
byte 1        flags: bit 0 = keyframe
bytes 2..5    width  (UInt32 BE, encoded pixels)
bytes 6..9    height (UInt32 BE, encoded pixels)
bytes 10..    AVCC H.264: repeated [UInt32 BE NAL length][NAL bytes]
```

- Encoder: VideoToolbox H.264 High profile, real-time mode, no B-frames.
- Every keyframe is prefixed with the SPS and PPS NAL units (length-prefixed
  like any other NAL), so a client can begin decoding at any keyframe.
- A keyframe is forced on the first frame and at least every two seconds.
- The host sends video only; audio and clipboard are not part of v2.

Quality presets map to:

| Preset | Max width | Frame rate | Bitrate |
| --- | --- | --- | --- |
| `dataSaver` | 1600 px | 24 fps | 2.5 Mbps |
| `balanced` | 2560 px | 30 fps | 6 Mbps |
| `sharp` | 3456 px | 60 fps | 12 Mbps |

The client can change presets mid-session; the host restarts capture/encoding
and sends a fresh `sessionInfo` before the next keyframe.

---

## 4. Host behaviour

- Captures the **main display** with ScreenCaptureKit, aspect-preserving and
  capped to the preset's max width.
- Input is injected with Quartz `CGEvent`s at the HID event tap, using the
  relative-pointer rules above. Accessibility permission is required. Without
  it, the host still streams video and sends a one-time `notice` to the client.
- Each paired client gets its own session pipeline (up to four concurrent
  sessions). At most one capture stream per session.
- Revoking a client removes its key and ends its active sessions.

## 5. Non-goals in v2

No audio, file transfer, clipboard sync, multi-display selection, relay/NAT
traversal, recording, or Windows/Linux host. No claim of professional audit.
