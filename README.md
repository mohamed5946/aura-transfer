# Aura — phone ↔ PC transfer

Aura moves files, photos, videos and clipboard text between Mohamed's
Android phone and Windows PC over the local Wi-Fi (or USB tethering).
No cloud, no account.

- **Pairing:** Windows shows a QR code (or 6-digit code); the phone scans
  it once. After that the devices recognise each other automatically and
  every request is HMAC-signed with the shared secret. Unpaired devices
  cannot send anything.
- **Approval:** incoming files ask first (sender + size), unless
  auto-accept for the paired device is turned on.
- **Resume:** interrupted transfers keep a `.aura-part` file and continue
  from the byte they stopped at.
- **Updates:** both apps check the public `update.json` on the latest
  GitHub release at launch and from Settings → Updates (DF-style).
  Version 1.0.0 is installed manually once; in-app updates work from the
  next release onward. Android updates install over the old version
  (stable signing key).
- **Diagnostics:** categorised in-app log with exact failure reasons,
  secrets redacted.

Layout: `packages/aura_core` (shared engine/UI), `apps/aura_windows`,
`apps/aura_mobile`. Builds run on GitHub Actions; platform scaffolding is
generated in CI and patched by `tool/patch_platform.py`.
