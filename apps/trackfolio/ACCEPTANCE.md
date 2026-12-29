# #31 TrackFolio — Acceptance Gate (`ACCEPTANCE.md`)

- **App**: `GPX Viewer: TrackFolio` (`com.qunsheng.trackfolio`, `AppleID-2`, `noobclaw/wqs-apps@app/trackfolio`)
- **Exit Gates (ALL Mandatory Before TestFlight / ASC Submission)**:
  - [ ] **G1–G2**: 1–3★ competitor teardown (`r13_exact_niche_31_32.json` + `r13_reviews_31_32.json`), `PLAN.md`, `TEST-CASES.md`, `ACCEPTANCE.md` complete.
  - [ ] **Design Gate (Iron Rules 5, 17, 22)**: Codex-generated light alpine-ceramic 3D icon locked; anti-template Full-Bleed Map + Floating Glass Pills + Draggable Elevation Sheet UI approved.
  - [ ] **G4–G6 Dual CI**: iOS XCTest/XCUITest + Android JVM/Robolectric/Lint/Emulator 100% green, all 10 locales verified, screenshots visually inspected (`en`, `zh-Hant`, `ja`, `de`, light/dark, Paywall, Settings, Share Card, Track Editor).
  - [ ] **G5/G8a 100% Line-by-Line Source Audit (Iron Rule 22)**: Independent `research` subagent audits 100% of Swift & Kotlin files — zero P0/P1 real-device bugs (50k GPX performance, Garmin `<gpxx:rpt>`, StoreKit 2, Play Billing v7 Main-Looper + ack gating, `isExcludedFromBackup`, denied Photos alert).
  - [ ] **TestFlight & ASC (Iron Rules 16, 18, 20)**: Build `VALID`, real ASC `iconAssetToken` visually verified byte/pixel match, `primaryLocale = en-US`, 14-language ASO, 175 countries Free + `$12.99` IAP, privacy `https://bigpump.cc/privacy/`, `APP_MATRIX.md` synced.
