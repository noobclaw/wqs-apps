# #32 TileGrid — Product Plan & Architecture Spec (`Tile Calculator: TileGrid`)

- **App Store Name (en-US, 25 chars)**: `Tile Calculator: TileGrid`
- **Primary Locale**: `en-US` (10-language full in-app parity: `en`, `zh-Hant`, `zh-Hans`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`; 14-language ASC ASO)
- **Apple Account / Repo / Isolation**: `AppleID-2` (`qunsheng wang`, Team `32LC7XDUPD`) · `noobclaw/wqs-apps@app/tilegrid`
- **Bundle ID / Application ID**: `com.qunsheng.tilegrid`
- On 2026-12-29 the user chose **TileGrid Pro Annual**, an auto-renewable subscription at **`$12.99/year`** in the US, with product ID `com.qunsheng.tilegrid.pro_yearly` on both stores.
- Free access includes one custom room, Grid, both Running Bond offsets, live BOM and Share Card. Demo rooms (`isSample == true`) are exempt from the quota. Pro adds unlimited rooms, combined totals, obstacle cutouts, diagonal and herringbone layouts, offcut reuse and contractor PDF exports.
- **Privacy Policy URL**: `https://bigpump.cc/privacy/` (100% offline, ZERO `INTERNET` permission in Android merged release manifest)
- **Support Email**: `lineascription@gmail.com`

---

## 1. Market Gap & Verbatim 1–3★ Competitor Teardown (Iron Rule 15)

Scraped US/GB/CA/AU App Store 1–3★ reviews across `Floor Covering` (`1058020868`, 416 ratings, 4.48★), `Tile Calculator, Flooring calc` (`1512725104`, 82 ratings), `TilePlan` (`6757448714`, 3 ratings), `Schluter-APP` (`1455234805`, 590 ratings), and `MeasureSquare Mobile` (`845027391`, 1,451 ratings):

| ID | Competitor Failure (Verbatim 1–3★ Evidence) | TileGrid Surpass Architecture (Iron Rule 22) |
|---|---|---|
| **C-01** | **Broken imperial fractions & grout width display**: `"grout line width does not allow for decimals... developer: 'Americans should learn math'"`, `"will not let you use fraction of inches easily"`, `"12\" tile and 1/8\" grout displays closer to 1 inch"`, `"Needs Inches Only setting (107\")"`. | Native **3-Mode Unit Engine**: `Feet & Inches (1/16" tape-measure picker)`, `Inches Only (107-1/2")`, and `Metric (mm / cm)` — including exact fractional grout presets (`1/16"`, `1/8"`, `3/16"`, `1/4"`, `3/8"`, `1/2"` / `1.5–12 mm`) rendered at **exact mathematical scale** on the 2D canvas! |
| **C-02** | **Manual layout drag snaps back & loses control**: `"when you manually move it you lose control as it jumps back to where it wants to go."` | **Zero-Snapback Origin Lock**: User can choose `Center`, `Bottom-Left Corner`, or freely drag / tap **Precision Origin D-Pad (`±1/8"` / `±5 mm` / `±1"` / `±25 mm`)** — offset stays 100% locked where placed and persists atomically! |
| **C-03** | **Area-only fake math & Herringbone cuts off by 1/2"–1"**: `"This app only uses the total space. It doesn't account for layout or cuts."`, `"the cuts for each tile were always off by 1/2-1\" (herringbone pattern)"`. | Genuine **2D Sutherland-Hodgman polygon-clipped per-tile geometry engine** supporting Rectangle, L-Shape, T-Shape, and custom obstacle cutouts (tub/vanity/island) across **Grid, Running Bond (1/2 & 1/3), 45° Diagonal, and exact 90°-interlocking Herringbone** (exact `L × W + grout` pitch math, zero accumulated rounding drift!). Counts exact **Whole Tiles**, **Cut Tiles**, **Reusable Offcut Pairs**, and **highlights narrow sliver cuts (`<25%` tile width)** in high-contrast amber so installers shift origin before buying! |
| **C-04** | **Freezing ads deleting projects & trapped keyboards**: `"Tried for 5 minutes, 4 watching ads... deletes projects"`, `"can't get rid of keyboard and no save option"`, `"freezes and erases all your content"`. | Zero ads, zero login, keyboard dismiss toolbar (`Done`) on every numeric sheet, instant auto-save to atomic JSON storage (with corrupt-file recovery), multi-room project binder + ZIP/JSON backup! |
| **C-05** | **Disconnected/inaccurate materials list**: `"List should be available as you build your room... material list is off"`. | Live-updated **Materials Tab** synced to the exact clipped layout: Whole/Cut/Total tiles, **Boxes Needed** (with configurable coverage/box & waste %), **Thinset Mortar Bags** (by trowel notch `1/4"`, `3/8"`, `1/2"`), **Grout lbs/kg** (exact ANSI grout-volume formula from tile L×W×thickness & joint width!), plus vector **Contractor Scale Layout + Cut-List BOM PDF**! |

---

## 2. Anti-Template Native UI Architecture (Iron Rule 22)

**STRICTLY FORBIDDEN**: Do NOT copy `#26–#30`'s single-screen header/footer, dark-banner Settings, or centered Paywall.

- **Native 3-Tab Bottom Navigation (`Layout` · `Materials` · `Projects`)**:
  - **Tab 1 — `Layout` (2D CAD Architectural Canvas)**:
    - Warm drafting-paper architectural grid (`#F6F3EC` light / `#16181C` dark) with cobalt (`#1F4E9E`) & terracotta (`#C4573B`) accents and amber (`#E08A1E`) sliver alerts.
    - Compact top floating HUD: Room selector chip (`Master Bath · 9' 6" × 7' 4"`), live sliver counter badge (`0 Slivers ✓` or `4 Slivers ⚠`), Share Card button (`square.and.arrow.up`), and Settings gear (`gearshape`).
    - Interactive pinch-zoom / pan / origin-drag **2D CAD Tile Layout Canvas** showing exact room walls with dimension callouts, obstacle cutouts (hatched), individual tiles at true grout scale, and amber-highlighted sliver tiles.
    - Compact bottom control deck: 4-pattern segmented selector (`Grid` · `Brick` · `45°` · `Herringbone`), **Precision Origin Nudge Pad** (`Center` / `Lock` / `← ↑ ↓ →` step `1/8"` or `5 mm`), and `Edit Room & Tile` button opening a clean modal editor (with `Done` keyboard dismissal + fractional tape-measure controls + Add Obstacle cutout).
  - **Tab 2 — `Materials` (Live BOM & Contractor PDF)**:
    - Instant breakdown cards: **Tiles** (Whole / Cut / Offcut Reuse / Total + Waste %), **Boxes** (configurable tiles/box or area/box), **Thinset Mortar** (trowel size picker -> 50 lb / 20 kg bags), **Grout** (joint width + tile thickness -> exact lbs / kg).
    - Top-level **Export Contractor Scale Layout & Cut-List PDF** button (vector PDF with scaled floor plan, exact tile/grout specs, sliver summary, and full itemized cut-list table!) + Share Card button.
  - **Tab 3 — `Projects` (Multi-Room Binder + Grouped Settings)**:
    - Multi-room project list (`Master Bath`, `Kitchen Backsplash`, `Entry Foyer`) with combined box/mortar totals, duplicate/add/delete room, plus **native grouped Settings** (also reachable directly from Tab 1 top-right gear icon!): **Language** (Row 1, instant 10-language switch), **Privacy Policy** (Row 2, `https://bigpump.cc/privacy/`), **Units** (`ft-in 1/16"` / `in-only` / `mm`), **Backup / Restore JSON**, **Rate TileGrid** (direct store review URL), **TileGrid Pro Annual**, **Manage Subscription**, renewal details and **Terms of Use**.
- **Paywall** — Show the localized annual title, renewal and cancellation terms, free and Pro comparison, and a sticky subscription button with the store’s formatted price per year. Show progress during loading and Retry when pricing is unavailable. Restore reports success, missing entitlement or failure.
- **Disclosures** — In all ten languages, explain annual renewal, cancellation at least 24 hours before the current period ends and account management. Both Paywall and Settings link to the [Privacy Policy](https://bigpump.cc/privacy/) and [Terms of Use](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).
- **iOS** — Use the TileGrid Pro StoreKit group with one `P1Y` product. Grant access only for a verified matching entitlement without revocation and with absent or future expiry. Refresh at expiry, on activation, after restore and on transaction updates. Open Apple subscription management from Settings with the account page as fallback.
- **Android** — Configure a single annual auto-renewing base plan. Query Play Billing v7 `SUBS` on resume and Paywall entry. Pair the final recurring price with its offer token. Require a purchased, acknowledged subscription or a successful acknowledgement before granting Pro. Settings opens Play subscription management.

---

## 3. Core Mathematical Verification Benchmarks (Iron Rule 22)
- **Exact Herringbone Math Proof**: Verify `12" × 3"` subway tile with `1/8"` grout (`L_eff = 12.125"`, `W_eff = 3.125"`) satisfies zero inter-tile overlap, exact `90°` perpendicular stagger, and zero cumulative drift across a `20 ft × 20 ft` room (`< 0.01"` error)!
- **Exact Sutherland-Hodgman Clipping & Sliver Detection**: Verify L-shape room with tub obstacle cutout accurately clips tiles along inner reflex corners and detects slivers `< 25%` of `min(tileW, tileH)`; shifting origin by half a tile eliminates slivers and updates whole/cut counts deterministically!
- **Exact ANSI Grout Volume & Box Math**: Independently verified against standard tile industry formula (`Grout_vol = joint_w * tile_t * (L + W) / ((L + joint_w) * (W + joint_w)) * area`) in unit tests on both iOS & Android!
- **Performance**: Computing full polygon-clipped layout for `2,000+` tiles (e.g. `20' × 20'` room with `3" × 6"` herringbone tiles) completes in `< 120 ms` off-main thread without UI jank!
- **Share Card (`1080×1350`)**: Async rendered crisp architectural layout + tile/box summary card with `Hide Project Name` toggle (ON by default!), Save to Photos (with denied-permission Open Settings alert!), and System Share.
