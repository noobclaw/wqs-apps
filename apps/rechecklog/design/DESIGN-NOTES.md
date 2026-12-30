# 36 · Punch List: Recheck Log

[Five screens](ui-overview.png) · [Icon sizes](icon-comparison.png) · [Local interaction review](review.html)

**Recommended for review — A.** The eyelet identifies an inspection tag at 60 px. The seated emerald wedge ties it to verification. B pairs offset sight frames for two visits. C uses an indexed aperture for precision. A appears provisionally in the UI.

## Field palette

| Role | Daylight | Dark |
| --- | --- | --- |
| Canvas / surface | `#F4F4F0` / `#FFFFFF` | `#10151C` / `#18202B` |
| Ink / secondary | `#14181F` / `#556070` | `#F2F5F8` / `#B7C3D1` |
| Rule / blueprint steel | `#DCE0E6` / `#244B7A` | `#344153` / `#99BDE8` |
| Inspection / capture fill | `#D98A00` / `#F2A900` | `#F2A900` / `#F2A900` |
| Verified / reopened | `#0F8A5F` / `#D1342F` | `#46D59F` / `#FF817B` |

Dark secondary, rule and status colors are proposed. Pair status with words or counts. Use ink on amber. The white verification label uses a deeper `#0F8159` fill for 4.88:1 contrast.

**Type and layout.** SF Pro 31 pt bold titles, 22 pt defect title, 16–17 pt semibold controls, 14–16 pt body, 12–13 pt supporting copy. SF Mono 40/24 pt fraction and 11–14 pt tags, rounds and UTC. Use 16 pt gutters, 44 pt minimum hit areas and scrolling for expanded text. The English daylight board uses five 393 × 852 pt portraits at 3×.

## Rules 17 and 23 · Design self-check

- **17 · Exclusions** — All three masters omit horizontal text bars, list stripes, paper, clipboards, folded sheets, notes, receipts, lettering, digits, cartoon checks, outline drawings and flat clipart.
- **17 · Materials** — Python/Pillow with a compiled distance-field renderer. Chamfers, brushed grain, softbox reflections, glass refraction, ambient occlusion and cast shadows sit on `#152131` to `#0B111B` graphite. Each opaque square was reduced from 3072 to 1024 px. Only the comparison applies iOS masks at 260 px and 60 px on daylight and obsidian. Inspect at 100%.
- **23 · Structure** — Walk, Recheck and Handover have distinct working surfaces. The 18-segment gauge and trade totals (5/6, 4/5, 3/4, 2/3) agree on 14 verified, two reopened and two open. No shared split footer, invoices, PDF editing, signatures, cutouts, GPS maps or stamps, CAD canvas or stitching.
- **23 · Capture and scale (C-01/02)** — Save the draft before opening the camera. Offer Settings and local import on denial. Bound thumbnail memory, keep originals and replace a prior PDF only after a complete write. These are implementation requirements.
- **23 · Reporting (C-03)** — Free includes a full unwatermarked Letter/A4 report and native sharing. Preserve aspect ratios and keep each issue together. The free 1080 × 1350 card hides client and address by default. Pro delta reports filter by trade and changes since a selected visit.
- **23 · Repeat visits (C-04)** — Carry room and trade forward. Allow unlimited defects and photos within device storage, eight photos per visit and reversible pin, arrow and circle annotations. Preserve the original and append UTC rounds. Free includes basic status changes, an interactive sample and one single-item recheck. Further project comparisons open Pro.

## Annual access and review limits

One active job stays free forever. Archive to reuse the slot. Pro adds parallel jobs, shared presets, multi-visit comparisons, trade deltas, a cross-job unresolved queue and offline ZIP backup/restore. Lapse preserves historical reading and export. Local only, no account or ads.

Settings illustrates active Pro. The paywall illustrates a separate free account. **$24.99/year is a US example.** Both surfaces must use StoreKit 2 `Product.displayPrice` for `com.qunsheng.rechecklog.pro_yearly` and show Retry on failure. Verify expiry and revocation. Retain the annual term, 24-hour renewal copy, Restore Purchases, [Manage Subscription](https://apps.apple.com/account/subscriptions), [Privacy Policy](https://bigpump.cc/privacy/) and [Apple EULA](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).

Open `review.html` beside the PNGs to drag the curtain, switch modes and inspect links. Purchase and restore explain their intended behavior. Logic was checked in JavaScriptCore with a simulated DOM. Browser rendering was unavailable. These are design studies. Gemini sign-off, prior-app visual comparison, localized light/dark simulator checks, CI, device capture, real exports and billing tests remain outstanding.
