# Security

Helm is a self-hosted remote desktop, so its security model is intentionally
small enough to read in one sitting. The full wire format lives in
[`docs/PROTOCOL.md`](docs/PROTOCOL.md).

## Design in short

- **Transport:** TCP on port `4356` (or the next free port up to `4366`).
  Helm does **not** use TLS. Instead, every byte after the handshake is sealed
  with **ChaCha20-Poly1305** using keys derived per session.
- **Key exchange:** ephemeral **X25519** on both sides, mixed into a SHA-256
  transcript that covers every handshake field. Session keys are derived with
  **HKDF-SHA256**, with a separate key for each direction.
- **Pairing:** the 12-character pairing code (`K7QM-92XD-4FHT`) carries about
  59 bits of entropy. Both sides prove knowledge of it with HMAC-SHA256. A QR
  code or pasted link also pins the Mac's Ed25519 identity key, so a different
  machine answering at the same address is rejected.
- **Reconnects:** paired devices authenticate with Ed25519 signatures over the
  handshake transcript. The client pins the Mac's key and the Mac pins the
  client's key; either side can revoke the pairing.
- **Replay and tamper protection:** per-direction 64-bit counters form the
  nonce, and the MAC covers the direction label. Reordered, replayed or
  modified frames fail authentication and close the session.

## Where keys live

| Secret | Where |
| --- | --- |
| Mac host Ed25519 signing key | `~/Library/Application Support/HelmHost/identity.key` (owner-only, `0600`) |
| Host pairing code, paired client keys, UI preferences | `~/Library/Application Support/HelmHost/state.json` (`0600`) |
| iPhone/iPad Ed25519 signing key | iOS Keychain (`studio.helm.client`, device-only, after-first-unlock) |
| Saved Macs and pinned host keys | App `UserDefaults` (public keys and addresses only) |

The host identity lives in Application Support rather than the macOS Keychain
so ad-hoc rebuilds from source do not trigger repeated Keychain prompts.

## Operational notes

- Pairing only works while **Allow new pairings** is on. Turn it off when you
  are not pairing a device, and rotate the code with **New code** if it was
  ever visible to someone else.
- Helm speaks TCP directly. On untrusted networks, keep Helm on your LAN or
  put both devices on a private overlay network such as Tailscale or WireGuard.
  Helm does not ship a relay, NAT traversal, or a cloud account.
- **Accessibility** lets Helm Host inject clicks and keystrokes. **Screen
  Recording** lets it capture the display. Both are granted to the Mac app in
  System Settings and can be revoked at any time.
- The pairing code is deliberately human-typable. An attacker who can observe
  a pairing handshake and guess the code offline could recover it; rotate the
  code after pairing if this matters to you. A future version can move to a
  PAKE such as SPAKE2.

## Not yet audited

Helm v0.1.0 is an independent hobby project. The cryptography uses Apple's
`CryptoKit` primitives and the protocol has automated tests, but the design
has **not** been professionally audited. Do not use it to protect state
secrets or expose a Mac directly to the public internet.

## Reporting a problem

Please open a private security advisory through GitHub's **Security → Report a
vulnerability** flow on this repository rather than filing a public issue with
exploit details. Include the affected version/commit and reproduction steps.
