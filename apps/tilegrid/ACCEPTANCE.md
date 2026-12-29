# #32 TileGrid — Acceptance Gate (`ACCEPTANCE.md`)

On 2026-12-29 the user chose **TileGrid Pro Annual**, an auto-renewable subscription at **`$12.99/year`** in the US, with product ID `com.qunsheng.tilegrid.pro_yearly` on both stores.

- **App**: `Tile Calculator: TileGrid` (`com.qunsheng.tilegrid`, `AppleID-2`, `noobclaw/wqs-apps@app/tilegrid`)
- **Exit Gates (ALL Mandatory Before TestFlight / ASC Submission)**:
  - [ ] **G1–G2**: 1–3★ competitor teardown (`r13_exact_niche_31_32.json` + `r13_reviews_31_32.json`), `PLAN.md`, `TEST-CASES.md`, `ACCEPTANCE.md` complete.
  - [ ] **Design Gate (Iron Rules 5, 17, 22)**: Codex-generated warm travertine + cobalt/terracotta 3D glazed ceramic tile icon locked; anti-template Native 3-Tab Architectural CAD UI approved.
  - [ ] **G4–G6 Dual CI**: iOS XCTest/XCUITest + Android JVM/Robolectric/Lint/Emulator 100% green, all 10 locales verified, screenshots visually inspected (`en`, `zh-Hant`, `ja`, `de`, light/dark, 3 Tabs, Paywall, Settings, Share Card).
  - [ ] **G5/G8a 100% Line-by-Line Source Audit (Iron Rule 22)**: Independent `research` subagent audits 100% of Swift & Kotlin files — zero P0/P1 real-device bugs (Herringbone exact math, Sutherland-Hodgman clipping, fractional grout scale, keyboard dismiss, StoreKit 2, Play Billing v7 Main-Looper + ack gating).
  - [ ] **Subscription setup** — Verify the TileGrid Pro group and annual product in App Store Connect and the annual auto-renewing base plan in Play Console. Confirm any prior paying customers retain their purchased features under [Guideline 3.1.2(a)](https://developer.apple.com/app-store/review/guidelines/#subscriptions).
  - [ ] **Sandbox and license tests** — Pass TC-IAP-01 through TC-IAP-04 on both platforms, including renewal, expiry, revocation, restore and subscription management. Verify localized annual pricing, cancellation disclosure and both legal links in all ten languages. Include the privacy and standard EULA links in the store metadata.
  - [ ] **Play submission** — The requested Billing 7.1.1 implementation needs an upgrade before a new Play release. [Google’s deadline for v7](https://developer.android.com/google/play/billing/deprecation-faq) was 2026-08-31, with extensions ending 2026-11-01. Recheck the supported version and rerun Play tests before submission.
  - [ ] **TestFlight & ASC (Iron Rules 16, 18, 20)**: Build `VALID`, real ASC `iconAssetToken` visually verified, `primaryLocale = en-US`, 14-language ASO, 175 countries with free download and annual Pro subscription, privacy `https://bigpump.cc/privacy/`, `APP_MATRIX.md` synced.
