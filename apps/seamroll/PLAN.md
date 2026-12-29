# #33 SeamRoll — Product Plan & Architecture Spec (`Stitch Screenshots: SeamRoll`)

- **App Store Name (en-US, 28 chars)**: `Stitch Screenshots: SeamRoll`
- **Primary Locale**: `en-US` (10-language full in-app parity: `en`, `zh-Hant`, `zh-Hans`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`; 14-language ASC ASO)
- **Apple Account / Repo / Isolation**: `AppleID-2` (`qunsheng wang`, Team `32LC7XDUPD`) · `noobclaw/wqs-apps@app/seamroll`
- **Bundle ID / Application ID**: `com.qunsheng.seamroll`
- **Billing decision** — On 2026-12-29 the user chose an annual auto-renewable subscription for SeamRoll Pro at `$9.99/year` (US), product ID `com.qunsheng.seamroll.pro_yearly` on both platforms.
- **Free tier** — Three full-resolution, watermark-free stitched exports of user screenshots. Bundled demos (`isSample == true`) and Share Cards remain free and do not consume the quota. Active subscribers get unlimited stitched exports. No ads.
- **Privacy Policy URL**: `https://bigpump.cc/privacy/` (100% offline, ZERO `INTERNET` permission in Android merged release manifest)
- **Support Email**: `lineascription@gmail.com`

---

## 1. Market Gap & Verbatim 1–3★ Competitor Teardown (Iron Rule 15)

From Round 12 blind audit (`research/round-12-2026-12-27-mac2-battle.md`, 609 scraped reviews / 230 low-star across `Tailor` 3.06★ 70.5% low-star, `Stitch It` 53.4% low-star, `Picsew`):

| ID | Competitor Failure (Verbatim 1–3★ Evidence) | SeamRoll Surpass Architecture (Iron Rule 22) |
|---|---|---|
| **C-01** | **Cannot manually pick photos**: Tailor 3★ (2026-12-21) `"Desperately needs the ability to manually add photos."` | Explicit **multi-select photo picker** (`PhotosPicker` / Android `PickMultipleVisualMedia`) + `Files` import, never forcing auto-scan of entire photo library or full-library permission! |
| **C-02** | **Auto-stitcher silently discards overlapping frames**: Tailor 2★ (2026-10-13) `"It can no longer recognize 5 photos with plenty of overlap. It just discards the first three and only uses the last two."` | **Zero Silent Frame Drops**: EVERY selected screenshot stays visible in the bottom filmstrip with match confidence (`Auto ✓` vs `Manual ✎`). If overlap confidence is low (e.g., dense dark-mode chat), SeamRoll falls back cleanly to a `0 px` butt-joint AND highlights that seam for instant **±1 px Loupe Calibration**! |
| **C-03** | **Output reverses screenshot order**: Stitch It 1★ (2025-09-18) `"when you go to Stitch It! it reorders the pictures in exactly opposite order."` | **Strict Explicit Sequence Lock**: Preserves exact selection order (`01, 02, 03...`), supports manual Move Left / Move Right / Reverse All / Remove in the filmstrip, with deterministic automated order-integrity tests! |
| **C-04** | **Crashes OOM on 20–50+ long screenshots & aggressive ads**: Stitch It 1★ `"crashes every time I attempt to stitch it... 50 or more screenshots"`, 10/38 ad complaints. | **Memory-Bounded Tiled / Streaming Strip Export** (decodes & composites band-by-band or streams PNG scanlines via zlib/CRC32 without allocating a 50-frame giant RGBA buffer!), verified with a **30-frame high-res stress test** staying under tight memory budget + **ZERO ads**! |
| **C-05** | **Fixed iOS/Android Status Bars & Bottom Tab Bars break overlap matching**: Fixed headers/footers match identically at `offset = 0`, fooling naive stitchers! | **Automatic Fixed-Chrome Stripping**: Detects invariant top header band (status bar / Dynamic Island / nav bar) and bottom footer band (home indicator / tab bar) across adjacent frames BEFORE running **multi-scale Normalized Cross-Correlation (NCC) + Vertical Gradient matching**, stripping fixed chrome from interior seams while preserving top header on Frame 1 and bottom footer on Last Frame (user toggleable!). |

---

## 2. Anti-Template Native UI Architecture (Iron Rule 22)

**STRICTLY FORBIDDEN**: Do NOT copy `#26–#30`'s `AppName + Share + Gear` header, 50/50 bottom dual-button footer, dark-banner Settings, or centered Paywall.

- **Workspace Archetype — Optical Darkroom Precision Joiner**:
  - **Slim Top Bar**: Left `+ Add` pill (Photos / Files), Center mode toggle (`Vertical ↕` / `Horizontal ↔`) + frame count (`4 frames`), Right `Export` primary pill (opens compact Export Sheet: `Save to Photos`, `Share PNG`, `Save Multi-Page PDF`, `Share Card 1080×1350`).
  - **Central Full-Height Scrollable Preview Stage**: Continuous stitched image on neutral darkroom mat (`#F1F3F6` light / `#111317` dark) with sleek **vermilion-amber (`#E25525`) horizontal/vertical seam divider pills** (`Seam 1–2 · Auto ✓ 184 px`) positioned directly at each stitch seam! Tapping any seam pill opens the **Inline Seam Loupe Calibrator**:
    - Circular/wide **2× Magnified Ghost-Overlap Diff View** (`Normal` vs `Difference` overlay so exact pixel alignment snaps visually to pure black!).
    - Tactile **Overlap Slider + `−10 / −1 / +1 / +10 px` Precision Nudge Buttons + `Auto Re-Match` + `Crop Top / Bottom` sliders**.
  - **Bottom Collapsible Filmstrip Dock**: Horizontal strip of numbered frame tiles (`01`, `02`, `03`...) with move `←` / `→` & remove actions, plus compact bottom utility icons (`Auto-Strip Bars`, `Privacy Blur Bar`, `Share Card`, `Settings ⚙`).
- **Settings** — Keep the language picker first, with export defaults, auto-crop and rating controls. Show the annual plan, store price when available, renewal terms and Manage Subscription. Use the native App Store subscription sheet with an [account fallback](https://apps.apple.com/account/subscriptions) or [Google Play subscriptions](https://play.google.com/store/account/subscriptions).
- **Paywall** — Show the localized annual title, panorama and benefits, live store price per year, subscription button, and Restore Purchases. Show a spinner during lookup and Retry when the price is unavailable. Keep the disclosure and controls scrollable at larger text sizes.
- **Disclosures** — In all ten languages, show annual automatic renewal, the 24-hour cancellation deadline before the current period ends, and how to manage or cancel in account settings. Provide tappable [Privacy Policy](https://bigpump.cc/privacy/) and [Terms of Use](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) links in Settings and on the paywall.
- **StoreKit 2** — Use the SeamRoll Pro group with a `RecurringSubscription` of period `P1Y`. Only verified, unrevoked matching entitlements with no expiration or an expiration strictly after the current time qualify. Refresh on updates and foreground entry. Finish verified transactions and report the outcome of explicit restores.
- **Play Billing 7** — Query `SUBS` on resume and paywall entry. Use the first offer’s final recurring annual phase and pass that offer’s token to checkout. Grant access only for an acknowledged purchase or after acknowledgement succeeds. A successful empty snapshot removes access.

---

## 3. Core Algorithm & Real-World Verification Benchmarks (Iron Rule 22)
- **Exact Pixel-Accurate Overlap Matching (Vertical & Horizontal)**:
  - Given synthetic scrolling UI screenshots WITH identical fixed 120px top nav bar + identical 90px bottom tab bar + genuine 180px overlapping scrollable content (both light mode AND dark mode!), auto-matcher MUST detect fixed header/footer bars, strip them cleanly from the interior seam, and find the **exact overlap within `±2 px`**!
- **Zero Frame Loss & Exact Sequence Order**:
  - 5-frame sequence including 1 non-overlapping frame keeps all 5 frames in exact `01→02→03→04→05` order (never discarding frames, never reversing order!).
- **Streaming Long-Strip PNG / Multi-Page PDF Export**:
  - 30-frame tall stress sequence exports a valid decodable PNG (verified via header/IHDR/IDAT/IEND + pixel readback at first, middle, and last frame!) and valid multi-page PDF without OOM!
- **Demo Exemption & Privacy**:
  - 3 bundled realistic scrolling chat/article/spreadsheet demo sets (`isSample = true`) NEVER deduct from the user's 3 free exports!
  - Share Card (`1080×1350`) renders off-main with `Blur Personal Info` ON by default, `NSPhotoLibraryAddUsageDescription` localized in all 10 languages, denied-permission Open Settings alert!
