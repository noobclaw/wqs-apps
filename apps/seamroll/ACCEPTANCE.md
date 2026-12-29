# #33 SeamRoll — Acceptance Gate (`ACCEPTANCE.md`)

On 2026-12-29 the user chose an annual auto-renewable subscription for SeamRoll Pro at `$9.99/year` (US), product ID `com.qunsheng.seamroll.pro_yearly` on both platforms.

- **App**: `Stitch Screenshots: SeamRoll` (`com.qunsheng.seamroll`, `AppleID-2`, `noobclaw/wqs-apps@app/seamroll`)
- **Exit Gates (ALL Mandatory Before TestFlight / ASC Submission)**:
  - [ ] **G1–G2**: Round 12 1–3★ competitor teardown & Battle (`round-12-2026-12-27-mac2-battle.md`), `PLAN.md`, `TEST-CASES.md`, `ACCEPTANCE.md` complete.
  - [ ] **Design Gate (Iron Rules 5, 17, 22)**: Codex-generated brushed titanium-silver 3D optical joiner icon locked; anti-template Darkroom Optical Bench + Laser Seam Loupe + Collapsible Filmstrip UI approved.
  - [ ] **G4–G6 Dual CI**: iOS XCTest/XCUITest + Android JVM/Robolectric/Lint/Emulator 100% green, all 10 locales verified, screenshots visually inspected (`en`, `zh-Hant`, `ja`, `de`, light/dark, Seam Loupe, Paywall, Settings, Share Card).
  - [ ] **G5/G8a 100% Line-by-Line Source Audit (Iron Rule 22)**: Independent `research` subagent audits 100% of Swift & Kotlin files — zero P0/P1 real-device bugs (fixed-chrome strip + NCC accuracy, 30-frame streaming memory cap, order lock, StoreKit 2, Play Billing v7 Main-Looper + ack gating, `isExcludedFromBackup`, denied Photos alert).
  - [ ] **Store setup and sandbox** — Verify the SeamRoll Pro annual group in App Store Connect and an auto-renewing annual `SUBS` base plan in Play Console. Confirm localized pricing, offer token, purchase, acknowledgement, renewal, cancellation, expiry, revocation and restore on test accounts. Run TC-IAP-01 through TC-IAP-04 on both platforms.
  - [ ] **Guideline 3.1.2** — Check the annual title, price per year, ongoing benefits, renewal and 24-hour cancellation notice, account management, and [Privacy Policy](https://bigpump.cc/privacy/) and [Terms of Use](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) links in Settings and on the paywall in all ten languages. Verify the legal links in App Store metadata.
  - [ ] **TestFlight & ASC (Iron Rules 16, 18, 20)**: Build `VALID`, real ASC `iconAssetToken` visually verified, `primaryLocale = en-US`, 14-language ASO, 175 countries Free + annual subscription, privacy `https://bigpump.cc/privacy/`, `APP_MATRIX.md` synced.
