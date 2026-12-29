# #31 TrackFolio — Product Plan & Architecture Spec (`GPX Viewer: TrackFolio`)

- **App Store Name (en-US, 22 chars)**: `GPX Viewer: TrackFolio`
- **Primary Locale**: `en-US` (10-language full in-app parity: `en`, `zh-Hant`, `zh-Hans`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`; 14-language ASC ASO)
- **Apple Account / Repo / Isolation**: `AppleID-2` (`qunsheng wang`, Team `32LC7XDUPD`) · `noobclaw/wqs-apps@app/trackfolio`
- **Bundle ID / Application ID**: `com.qunsheng.trackfolio`
- On 2026-12-29 the user selected **TrackFolio Pro Annual**, an auto-renewable subscription at **$12.99/year** in the US, with product ID `com.qunsheng.trackfolio.pro_yearly`. The app is free to download and has no ads or app account.
- **Privacy Policy URL**: `https://bigpump.cc/privacy/` (100% offline, ZERO `INTERNET` permission in Android merged release manifest, zero telemetry)
- **Support Email**: `lineascription@gmail.com`

---

## 1. Market Gap & Verbatim 1–3★ Competitor Teardown (Iron Rule 15)

Scraped US/GB/CA/AU App Store 1–3★ reviews across `GPX viewer 2` (`6444086445`, #1, 14 ratings), `GPX viewer` (`1511582047`, #2, 9 ratings), `Open GPX Tracker` (`984503772`, 134 ratings), `GPX-Viewer` (`880510678`, 1,681 ratings), `GPS Tracks` (`425589565`), and `OsmAnd` (`934850257`):

| ID | Competitor Failure (Verbatim 1–3★ Evidence) | TrackFolio Surpass Architecture (Iron Rule 22) |
|---|---|---|
| **C-01** | **Fails to open real GPX / Garmin BaseCamp / UK TET / KML files + permission errors**: `"fails to import the gpx file and permission is not allowed"`, `"Useless for Garmin GPX files: gives you straight lines between waypoints"`, `"Can't read UK TET gpx map file"`, `"If you are trying to load KMZ/KML files recommend another app"`. | Copy-on-import via security-scoped URL (`startAccessingSecurityScopedResource`) / Android `ContentResolver` into local atomic storage. Streaming XML parser supporting **GPX 1.0/1.1 (`<trk>`, `<rte>` INCLUDING Garmin `<gpxx:rpt>` route extensions!, `<wpt>`) + KML/KMZ (`<LineString>`, `<gx:Track>`, `<Placemark>`) + TCX** — benchmarked on **50,000+ trackpoints** in `< 400 ms`! |
| **C-02** | **Predatory `$3.99` -> `$31.94` billing trap & paywall before trying**: `"The 'coffee tip' product, priced at $3.99, is misleading. Upon purchase, found out the actual cost exceeded $31.94."` | Free download, zero login, **unlimited viewing & elevation/grade scrubbing free**, **2 free edited GPX/KML exports** (built-in demo routes exempt from quota!), then subscribe for unlimited edited exports. Show the store’s localized annual price and renewal terms before checkout. |
| **C-03** | **Missing metric/imperial toggle & forced road-snapping distortion**: `"can't seem to find a way to switch to metric distances"`, `"snaps my track to a nearby road running parallel to the bike path. I just want raw GPS data."` | Instant 1-tap `Metric (km / m)` ↔ `Imperial (mi / ft)` toggle across map scale bar, stats, elevation chart, and share card. **100% raw GPS coordinate fidelity preserved** (zero road-snapping distortion), plus deadband-smoothed elevation gain/loss (`±3 m` hysteresis filter) so GPS noise never inflates climb by 300%. |
| **C-04** | **Lost saved tracks after update / uneditable waypoints**: `"entire saved Tracks list suddenly empty"`, `"Waypoints are not adjustable. Tracks can't be saved unless you use their defaults."` | Atomic JSON + original raw file vault (`isExcludedFromBackup = true` on caches/exports, durable library index with corrupt-file `.bak` quarantine), custom track renaming, full **Waypoint CRUD** (add/rename/note/delete), **Track Editor** (Trim Start/End range sliders, Split at scrubber, Reverse direction, Merge two tracks), and **1-tap full Library ZIP backup/restore**. |
| **C-05** | **Painfully slow 12 MB map downloads & offline freezes**: `"takes more than 20 mins to download a 12MB map... froze"` | **100% offline instant interactive Vector Topographic & Elevation-Colored Route Canvas** (zero network dependency, zero `INTERNET` permission): smooth 60fps pinch-zoom/pan/fit-to-route, auto-generated subtle terrain elevation grid & scale bar, compass rose, route coloring by **Elevation / Grade % / Speed**, crisp start/finish/waypoint pins, and real-time marker synced to the elevation scrubber chart! |

---

## 2. Anti-Template Native UI Architecture (Iron Rule 22)

**STRICTLY FORBIDDEN**: Do NOT copy `#26–#30`'s `AppName + Share + Gear` header, 50/50 bottom dual-button footer, dark Pro hero banner + 4-row card Settings, or centered checklist Paywall.

- **Main Stage (`Map & Sheet`)**:
  - **Full-bleed interactive Topographic Route Canvas** occupying the entire screen edge-to-edge (Light warm alpine parchment `#F7F5EF` / Dark topographic obsidian `#121614` with pine `#1B5E46` and burnt-amber `#DC6A24` accents).
  - **Floating Top-Left Translucent Glass Pill**: Track switcher (`Tour du Mont Blanc ▾`) opening compact Track Library sheet (with Import GPX/KML/TCX, Merge 2 Tracks, Delete with confirmation).
  - **Floating Top-Right Vertical Glass Control Rail**: `+` Import, Color Mode cycle (`Grade` / `Elevation` / `Speed`), Fit-to-Route (`⊕`), Share Card (`square.and.arrow.up`), and Settings (`gearshape`).
  - **3-Detent Draggable Bottom Inspector Sheet** (`Collapsed` stats strip / `Half` interactive Elevation & Grade Profile scrubber chart / `Expanded` segmented tabs `Profile` · `Waypoints` · `Edit` [Trim sliders, Split, Reverse, Rename, Export GPX 1.1 / KML]).
- **Settings** uses an iOS grouped list and Android grouped surfaces. Keep Language first, followed by Privacy Policy, Terms of Use, Units, ZIP backup and restore, and Rate TrackFolio. The annual plan row opens the paywall. Manage Subscription opens Apple’s native subscription sheet with a [web fallback](https://apps.apple.com/account/subscriptions) or [Google Play subscriptions](https://play.google.com/store/account/subscriptions).
- **Share Card (`1080×1350`)**: Async off-main rendered high-craft Alpine Route Card showing sculpted route silhouette, elevation profile ribbon, distance/ascent/max-grade metrics, `Hide Waypoints & Location` privacy toggle (ON by default!), `Made with TrackFolio`, Save to Photos (`NSPhotoLibraryAddUsageDescription`, denied-permission Open Settings alert!) & System Share.
- **Paywall** shows the annual title, benefits, free quota, and the localized store price per year. Show a spinner during loading, Retry if unavailable, and explicit feedback for Restore Purchases.
- **Guideline 3.1.2(c)** applies to the subscription presentation in all ten languages. Paywall and Settings explain annual auto-renewal, cancellation at least 24 hours before the current period ends, and account management. Both provide tappable [Privacy Policy](https://bigpump.cc/privacy/) and [Terms of Use](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) links. Include these links in App Store metadata.

---

## 3. Core Engineering & Pre-Built Demo Tracks

- **Bundled Realistic Offline Demo Tracks** (3 rich tracks embedded in app bundle, marked `isSample = true` so exporting/editing demos NEVER consumes the 2 free user exports!):
  1. `Dolomites_Seceda_Loop.gpx` (14.6 km, +892 m ascent, 6 named waypoints, realistic elevation + timestamps + grade variation)
  2. `Kyoto_Fushimi_Ridge.kml` (8.4 km, KML `<LineString>` + `<Placemark>` waypoints proving real KML import!)
  3. `Alpine_Pass_Garmin_Route.gpx` (22.1 km, GPX `<rte>` with `<gpxx:RoutePointExtension><gpxx:rpt>` points proving Garmin BaseCamp fidelity!)
- **Hard Algorithm Benchmarks (Tested in CI)**:
  - **50,000-point GPX stress test**: Parse + simplify for viewport (Douglas-Peucker / radial decimation for display while keeping raw full points for export!) + compute Haversine distance & deadband elevation gain in `< 500 ms`, memory bounded!
  - **Garmin `<gpxx:rpt>` fidelity test**: Confirm parser extracts extension shaping points rather than drawing straight crow-flies lines!
  - **Round-trip GPX 1.1 & KML export integrity**: Trimmed/reversed/merged tracks re-parse cleanly with exact point counts, preserved timestamps/elevations, and valid XML!
  - **Two-Step Rating Prompt**: Only after successful user export, `>= 3` days / `>= 5 min` session guard (testable via clock injection), `>= 30` days cooldown, two-step card on iOS (`requestReview` / mailto feedback), direct In-App Review API on Android (no pre-filter gate on Play!).

---

## 4. Platform Compliance & Iron Rules Check
- iOS: `TARGETED_DEVICE_FAMILY = 1`, Portrait only, `APP_STORE_ID` placeholder ready for ASC ID injection, `ITSAppUsesNonExemptEncryption = false`, `PrivacyInfo.xcprivacy`, `NSPhotoLibraryAddUsageDescription` localized in all 10 locales, StoreKit 2 group `TrackFolio Pro`, period `P1Y`. Finish verified product updates. Recheck current entitlements after purchase, restore, foregrounding and expiry. Only the matching verified, unrevoked transaction with a future or absent expiration grants Pro.
- Android: `minSdk = 26`, `targetSdk = 35`, ONLY `com.android.vending.BILLING` in source manifest (`src/offline/merge.xml` strips `INTERNET` & `ACCESS_NETWORK_STATE`), Play Billing v7 `SUBS` with an annually renewing base plan. Use the first eligible offer’s last recurring phase and pass that offer’s token to checkout. Handle callbacks on the main looper. Query inventory on resume and paywall open. Require a matching `PURCHASED` token that is acknowledged or receives an OK acknowledgement. Empty inventory removes access.
