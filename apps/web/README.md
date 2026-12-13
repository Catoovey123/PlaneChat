# PlaneChat web app

Canonical web source. `planechat.html` is the generated single-file
release (about 91 KB, about 26 KB gzipped, layout optimised for
iPhone 14 390x844 in Bluefy); `deploy/` is a Vercel-ready PWA
drop with no duplicate single file. Edit source here, run
`npm run build` at repo root.

- Bluefy (iOS) / Chrome/Edge: real Web Bluetooth central.
- Nearby discovery via picker + relay directory; no sample peers.
- Private mode: 5-digit key gate, share code, rotation.
- Encrypted on-device storage + offline queue (AES-256-GCM).
- PWA manifest + service worker (Chrome/Android/desktop install;
  Bluefy/Safari limits in ../../docs/BLUEFY.md).

```sh
npm run serve   # from repo root, http://localhost:8000
npm run build
npm test
```
