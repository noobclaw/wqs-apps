# #36 RecheckLog (`Punch List: Recheck Log`) — Acceptance & Release Gates

1. **Design Sign-Off (G2 / Iron Rules 5, 17, 23)**:
   - Codex (`gpt-6.3-astra high`) generates 3 distinct 3D sculptural icon options + Daylight/Dark 60px wallpaper comparison sheet + 5-screen high-fidelity UI overview.
   - Gemini audits at high resolution: zero text bars, zero clipboard/paper clipart, zero flat 2D vectors, distinct hue/silhouette vs `#26–#33`, anti-template 3-tab navigation.
2. **Code & Dual-Platform CI (G3 / G4)**:
   - iOS native SwiftUI (`macos-26-intel`, prebuilt `XcodeGen 2.49.1`, `TARGETED_DEVICE_FAMILY=1`, portrait-only, iOS 17+, StoreKit 2 annual sub).
   - Android native Kotlin / Jetpack Compose (**Google Play Billing `9.2.1`**, `ProductType.SUBS`, `enableAutoServiceReconnection()`, `offerToken`, `acknowledgePurchase`, Main-thread dispatch, `onResume` refresh, zero v7 deprecated calls).
   - 100% 10-language coverage gate (`verify_l10n.py`), zero `AppleID-1` / `laura` / `256btc` leakage gate, all unit & stress tests (`TC-CAP`, `TC-MEM`, `TC-REC`, `TC-PDF`, `TC-IAP`, `TC-BAK`) green.
3. **100% Line-by-Line Source Audit & Independent Craftsman Blind Review (G5 / G8a / Iron Rules 23 & 25)**:
   - Independent read-only subagent audits 100% of Swift & Kotlin production files before TestFlight.
   - Visual inspection of real rendered Simulator screenshots (`en`, `zh-Hant`, `ja`, `de`, Light/Dark) + rendered PDF pages + rendered 1080×1350 Share Card + icon parity (`cmp`).
   - Independent fresh subagent blind craftsman review ("picky site superintendent + Apple Design Award judge") followed by full polish pass.
4. **Honest Disclosure of Unverified Items (Iron Rule 25-⑦)**:
   - Every delivery explicitly lists what was verified in CI/Simulator vs what requires physical-device verification (real camera lens thermal/permission interrupt, live StoreKit Sandbox / Play Billing checkout).
