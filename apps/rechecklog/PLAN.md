# #36 RecheckLog (`Punch List: Recheck Log`) — Product & Architecture Plan (G2)

- **App Name (en-US)**: `Punch List: Recheck Log` (23 chars — primary phrase `punch list` front-loaded)
- **Subtitle (en-US)**: `Site Inspection & Snag Reports` (30 chars — covers `site inspection` & `snag`)
- **Keywords (en-US)**: `construction,defect,walkthrough,contractor,photo,pdf,repair,closeout,field,audit`
- **Bundle ID / Application ID**: `com.qunsheng.rechecklog`
- **Account & Isolation**: `AppleID-2` (`qunsheng wang`, Team `32LC7XDUPD`) · `GP-公司` · Repo `noobclaw/wqs-apps@app/rechecklog` · Privacy Policy `https://bigpump.cc/privacy/` · Terms/EULA `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`
- **Monetization (Iron Rule 22 — 100% Annual Auto-Renewable Subscription)**:
  - Free download, zero login, zero ads, zero weekly dark-pattern plans, zero lifetime bait.
  - Subscription Group: `RecheckLog Pro` · Product ID: `com.qunsheng.rechecklog.pro_yearly` · Target Price: **$24.99/year** (undercuts incumbent `$29.99–$79.99/yr` and `$189–$299` lifetime walls).
  - **Free Forever**: 1 active job at a time (reusable free slot after archiving), unlimited defects & photos (bounded only by device storage), room/trade carry-forward, up to 5+ photos per defect with non-destructive pin/arrow/circle callouts, basic status updates, 1 complete **unwatermarked** full PDF report (US Letter or A4), permanent read/export access to all historical jobs & PDFs (never hostage user data after lapse!), 1080×1350 Job Progress Share Card (privacy toggle hides client/site address by default).
  - **Annual Pro (`com.qunsheng.rechecklog.pro_yearly`)**: Unlimited parallel active jobs, reusable Room & Trade preset templates across jobs, **Multi-Visit Recheck Mode (Side-by-Side & Interactive Curtain Slider comparing Original Visit vs Return Visit photos with immutable timestamps & round history)**, **Per-Trade Delta PDF Reports ("Changes Since Last Visit" split by Electrical / Plumbing / Drywall / Paint / HVAC / Flooring / Custom Trade)**, Cross-Job Unresolved Defect Queue, and Portable `.zip` Offline Job Archive Backup/Restore.

---

## 1. Round 15 Dual-Model Battle Evidence & Competitor Teardown (Iron Rule 15 & 23)

Unanimous #1 GO winner in Round 15 (`Gemini 85/100` × `Codex gpt-6.3-astra high 80/100`, archived in `noobclaw/laura/research/round-15-2026-12-30-mac2-annual-sub-battle.md`). Every core workflow directly kills verified 1–3★ failures from US/GB/CA/AU reviews:

| Defect ID | Verified Competitor Failure (Verbatim Source) | RecheckLog Architectural Counter-Strike |
|---|---|---|
| **C-01** | `PunchList Free` (7/7 2026 lows): *"App crashes anytime you try to take a picture and add to a punch list"*; `#1` `Punch List & Site Audit Report`: recent freezes on field capture | **Journal-First Atomic Capture**: Commit defect draft row to SQLite/JSON journal BEFORE presenting camera sheet. Handle permission denial with in-app "Open Settings" + local photo-library/file import fallback. Never lose a draft across interruption, rotation, or background kill. |
| **C-02** | `Snag List` (`D5`, `D6`, `D7`): *"can't handle being used to record over 40 different issues"*; *"An entire report was deleted bc the phone didn't have memory"* | **Bounded-Memory Media Store & Atomic PDF Swap**: Store full-resolution original photos in `Application Support/Media/<jobId>/<photoId>.jpg` (`isExcludedFromBackup = false` for user data or explicit portable ZIP, downsampled 400px thumbnails cached with strict memory cap so 200 issues × 600 photos stays smooth). Write PDFs to `.tmp` and atomically rename only on complete flush; low storage leaves prior valid PDF intact and offers clean retry. |
| **C-03** | `#1` (`A5`): *"takes photos and automatically resizes them to fit their frame"* (stretched!); `Snag List` (`D2`, `D13`, `D16`): cut pages, missing issues/text; `#1` (`A14`): broken save/email or paid helper PDF app | **Zero-Stretch Aspect-Fit Vector PDF Engine**: Deterministic native CoreGraphics (iOS) & `android.graphics.pdf.PdfDocument` (Android) pagination measuring exact text height + original photo aspect ratio (`scaleAspectFit`, never distorted!), explicit keep-together blocks so an issue card never splits awkwardly across Letter/A4 page breaks, exact issue ID/photo parity verification, native offline system Share Sheet. |
| **C-04** | `#1` (`A20`, `A14`, `A22`): forced to re-enter room/trade every defect, 2-photo limit, lost paid entitlement after renewal | **Single-Thumb Field Carry-Forward + Immutable Visit History**: Carry forward last-used Room & Trade with 1-tap override; attach 5+ photos per defect; every defect owns a numbered Visit timeline (`Visit 1` -> `Visit 2 Recheck` -> `Verified` or `Reopened`); StoreKit 2 & Play Billing `9.2.1` live entitlement verification + offline grace within verified expiry + permanent export rights even after subscription lapse. |

---

## 2. Bespoke Visual Design & Anti-Template Architecture (Iron Rules 5, 17, 23, 25)

**Zero Template Overlap with Batch 1–3 (`#26 Billstead`–`#33 SeamRoll`)**:
- **Color & Surface System (Daylight-First Field Instrument)**:
  - **Light Mode (Default Outdoor Jobsite Legibility)**: Matte Architectural Concrete `#F4F4F0`, Elevated Card `#FFFFFF`, Hairline Blueprint Rule `#DCE0E6`, Heavy Drafting Ink `#14181F`, Secondary Slate `#556070`.
  - **Dark Mode (Dim Basement / Mechanical Room)**: Deep Blueprint Graphite `#10151C`, Surface `#18202B`, Ink `#F2F5F8`.
  - **Semantic Field Hardware Accents**:
    - Signal Inspection Amber `#D98A00` / `#F2A900` (primary interactive & active walk accent — completely distinct from TileGrid terracotta, Billstead forest green, LotMatte cobalt, SeamRoll obsidian/cyan)
    - Verified Seal Emerald `#0F8A5F`
    - Reopen / Failed Crimson `#D1342F`
    - Blueprint Steel `#244B7A` (trade tags & technical metadata)
- **Typography**: Clean geometric grotesque UI paired with **tabular monospaced numerals** (`#001`, `V2`, `14/18 Verified`, timestamps) inspired by Braun / Leica Disto / architectural specification sheets.
- **Bespoke 3-Tab Native Navigation** (never the Batch 1–2 top-bar + 50/50 bottom bar clone, never TileGrid's CAD canvas, never TrackFolio's map):
  1. **Tab 1 — `Walk` (Field Capture Queue)**:
     - Compact top bar: Active Job Switcher Pill (left) + Direct Share Card button (`square.and.arrow.up`, Iron Rule 10) + Settings Gear (right, Iron Rule 7).
     - **Custom Data-Driven Architectural Closure Gauge** (bespoke Canvas/SwiftUI drawn segmented progress ribbon + big tabular completion ratio showing Open / Reopened / Verified counts for the active job — satisfies Iron Rule 5 custom real-data graphic!).
     - Horizontal **Room Filter Strip** (`All Rooms`, `Kitchen`, `Master Bath`, `Hallway`, `+ Room`).
     - High-density **Inspection Defect Rows**: square aspect-fit photo thumb with subtle numbered tag pill (`#004`), title, Trade chip, Room label, current Visit round badge (`V1 Open` / `V2 Reopened` / `Verified`), tap to inspect/edit/annotate, swipe quick actions.
     - Ergonomic **Right-Thumb Floating Capture FAB** (`+ Log Defect`, large hit target for gloved hands on site) opening the atomic Defect Capture sheet with room/trade carry-forward, multi-photo capture/import (up to 8 photos per visit), and **non-destructive photo pin/arrow/circle callout editor** (originals remain untouched!).
  2. **Tab 2 — `Recheck` (Signature Before/After Verification Workbench)**:
     - Dedicated return-visit queue filtered to items needing verification (`Open` & `Reopened`), grouped by Room or Trade, plus "Start Visit N" round counter.
     - **Interactive Split / Curtain Before–After Comparator** (custom drawn draggable divider + side-by-side toggle comparing `Visit 1 Original` vs `Current Visit Follow-Up` photos with immutable timestamps & round labels!).
     - Bold tactile verification footer: **`Reopen (Add Proof)`** (increments round, captures/attaches new evidence & failure note) vs **`Verify & Close`** (optional confirmation photo + emerald verified timestamp stamp).
     - Free users see 1 realistic interactive sample comparison preview + 1 free single-item recheck preview before Contextual Pro Paywall triggers on multi-visit project rechecks.
  3. **Tab 3 — `Handover` (Per-Trade Delta Reports & Closeout)**:
     - **Custom Drawn Per-Trade Status Matrix** (horizontal stacked bars by Trade showing Open / Reopened / Verified breakdown).
     - Report Scope Picker: **Full Closeout Report** (Free on active job, unwatermarked) vs **Per-Trade Delta Report ("Only Changes Since Visit N")** (Pro).
     - Paper size toggle (**US Letter** / **A4**), Trade filter pills, live **In-App PDF Page Preview**, native **Share PDF**, **1080×1350 Progress Share Card** (Free, privacy mask hides client & address by default), and **Portable `.zip` Job Archive Export/Import** (Pro).
- **App Icon (3D Sculptural Industrial Hardware — Codex Designed, Gemini Audited under Iron Rule 17)**:
  - ZERO text lines/bars, ZERO clipboard/paper sheets, ZERO flat 2D vectors, ZERO text/numbers!
  - Deep **Architectural Blueprint Graphite (`#131E2E`)** studio plinth (breaks Batch 3's 3-in-a-row light backgrounds!) hosting a single unmistakable **machined anodized safety-amber/titanium field inspection prism/tag sculpture** with real chamfered bevels, milled circular eyelet/loupe ring, and an inlaid emerald-glass precision latch/alignment wedge with studio softbox highlights & soft AO shadow.

---

## 3. Core Engineering & Compliance Guardrails

- **100% Local-First & Zero Server**: On-device SQLite/JSON atomic journal + private media files. Zero login, zero cloud sync, zero analytics SDKs, zero `INTERNET` permission on Android (except Google Play Billing library's own manifest merger requirements; no app-level HTTP calls!).
- **Strict 4.3 Separation from All Existing Apps**:
  - No quotes/invoices/currency totals (`Billstead`), no PDF form editing/digital signatures (`FormDock`), no background removal (`LotMatte`), no GPS route maps (`TrackFolio`), no floorplan CAD drafting (`TileGrid`), no photo stitching (`SeamRoll`), no GPS address watermark stamping (`SiteStamp`).
- **Apple StoreKit 2 & 3.1.2 Compliance**:
  - Live `Product.products(for: ["com.qunsheng.rechecklog.pro_yearly"])` displayPrice (zero hardcoded `$` fallback; show Retry on load failure).
  - Verify `revocationDate == nil` AND `expirationDate.map { $0 > now } ?? true` with automated expired-subscription unit test.
  - Paywall & Settings show: subscription title, 1-year period, live localized price, 24-hour auto-renewal disclosure, clickable Privacy Policy (`https://bigpump.cc/privacy/`), Apple Standard EULA (`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`), `Restore Purchases`, and `Manage Subscription`.
- **Android Google Play Billing v9 (`billing-ktx:9.2.1`) Compliance**:
  - **Mandatory v8+/v9** (v7 retired Nov 1, 2026!): `com.android.billingclient:billing-ktx:9.2.1`, `enableAutoServiceReconnection()`, `ProductType.SUBS`, `subscriptionOfferDetails` + `offerToken`, `acknowledgePurchase`, all callbacks marshaled to Main thread, `onResume` entitlement refresh, zero removed v7 APIs (`queryPurchaseHistoryAsync`), unit tests proving expired/unacknowledged purchases never grant Pro.
- **10 Languages (100% Coverage CI Gate)**: `en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`. Instant in-app language picker as Row 1 under Pro card in Settings, Privacy Policy as Row 2 (Iron Rule 7).
- **Rating Prompt (Iron Rule 13)**: iOS two-step friendly card after first completed PDF export / 5th verified defect (≥30d cooldown, never during error/paywall/first 5m); Android pure Google Play In-App Review API only (no pre-filter card).
- **Pure iPhone Portrait**: `TARGETED_DEVICE_FAMILY: "1"`, portrait-only on iOS; CI on `macos-26-intel` with prebuilt `XcodeGen 2.49.1` (2-second install).
