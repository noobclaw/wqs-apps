# #33 SeamRoll — Test Cases (`TEST-CASES.md`)

All cases derive directly from `PLAN.md` (`C-01`–`C-05` + Four-Piece Factory Standard + Iron Rule 22).

| ID | Category | Type | Description & Pass Criteria |
|---|---|---|---|
| **TC-MCH-01** | Auto-Overlap + Fixed Chrome Strip (`C-05`) | Unit/Auto | Feed synthetic scrolling UI screenshot pairs (both Light & Dark mode) containing an identical 120px fixed top bar + identical 90px fixed bottom bar + exact 180px overlapping scrollable content (both Vertical AND Horizontal). Auto-matcher detects & strips fixed bars and recovers true overlap within `±2 px`! |
| **TC-ORD-01** | Zero Frame Drop & Order Integrity (`C-01/C-02/C-03`) | Unit/Auto | 5-frame sequence containing 1 non-overlapping frame keeps all 5 frames in exact `01→02→03→04→05` order (never silently discarding frames, never reversing order); manual move/reorder/remove updates sequence & re-matches only affected seams. |
| **TC-CAL-01** | Manual Seam Loupe Calibration (`C-02`) | Unit/UI | Nudging a seam by `±1 px` / `±10 px` updates output height/width by exact pixel delta, ghost-difference overlay reaches near-zero mean absolute error at true overlap, and manual edits persist across relaunch. |
| **TC-STR-01** | 30-Frame Streaming Export & Multi-Page PDF (`C-04`) | Unit/Auto | Stitch 30 tall frames via memory-bounded tiled/streaming PNG encoder + Multi-Page PDF exporter without OOM. Read back output PNG verifying valid PNG signature/dimensions & non-blank pixel strips from Frame 1, Frame 15, and Frame 30; verify valid multi-page PDF output. |
| **TC-PRV-01** | Privacy Blur Bar & Non-Destructive Originals | Unit/Auto | Adding a privacy blur strip blurs target region in exported output while SHA-256 of original imported frames remains 100% untouched. |
| **TC-IAP-01** | Quota & Paywall | Unit/UI | Bundled demo screenshot sets (`isSample == true`) NEVER consume the 3 free user exports! 4th user export opens Paywall first; zero hardcoded `$9.99` fallback; loading spinner + retry; Android Billing callbacks on Main Looper + `acknowledgePurchase == OK` + `onResume()` refresh. |
| **TC-SHR-01** | Share Card | Unit/UI | Async `1080×1350` Stitched Preview Share Card renders crisp PNG with `Blur Personal Info` ON by default, toggle updates card, Photos denied permission opens localized `"Open Settings"` alert. |
| **TC-L10N-01** | 10-Language Parity | Auto/UI | 100% key parity across all 10 locales + `NSPhotoLibraryAddUsageDescription`; Settings Row 1 instant in-app switch verified in `en`, `zh-Hant`, `ja`, `de` screenshots with zero truncation. |
| **TC-REV-01** | Rating & Isolation | Unit/Auto | 30-day two-step rating rules (iOS) / In-App Review API (Android), direct store review URL in Settings; `com.qunsheng.seamroll`, `com.qunsheng.seamroll.pro_unlock`, `https://bigpump.cc/privacy/`, zero `INTERNET` in Android merged release manifest, `isExcludedFromBackup = true` on iOS exports/caches, iPhone Portrait only. |
