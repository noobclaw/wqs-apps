# #36 RecheckLog (`Punch List: Recheck Log`) — Test Cases (G2/G4/G8e)

All test IDs trace directly back to Round 15 competitor 1–3★ failures (`C-01`–`C-04`), Iron Rules 1–25, Apple Guideline 3.1.2, and Google Play Billing `9.2.1`.

## Module A · Field Capture & Crash Resilience (`C-01`)
- **TC-CAP-01**: Creating a new defect persists draft metadata to local journal BEFORE camera/picker is launched; simulated mid-capture kill restores draft intact without orphan files.
- **TC-CAP-02**: Room & Trade carry-forward: adding Defect #2 after Defect #1 (`Kitchen` / `Electrical`) pre-selects `Kitchen` & `Electrical`, allowing 1-tap override without retyping.
- **TC-CAP-03**: Multi-photo per defect (`C-04`): attach 5 distinct photos (mixed landscape/portrait) to a single defect; all 5 persist across restart with exact 1:1 count and zero duplicates.
- **TC-CAP-04**: Non-destructive callout annotation: placing circle/arrow/pin annotations saves vector coordinates separately from raw photo bytes; original JPEG SHA-256 hash remains byte-identical.
- **TC-CAP-05**: Permission denial exit: denying Camera permission presents clear explanation + direct `Open Settings` action + working local Photo Library / Files import fallback (never silent crash).

## Module B · Scale, Memory & Atomic Persistence (`C-02`)
- **TC-MEM-01**: High-volume stress fixture: create and reload **200 defects with 600 photos**; verify thumbnail generator enforces bounded pixel decode (`≤ 400px`) and project load completes cleanly without crash or data loss.
- **TC-MEM-02**: Atomic PDF export protection: simulate an interrupted write / failing temp stream during PDF export; verify previously completed report remains intact and readable, no corrupt partial PDF overwrites it, and retry succeeds.

## Module C · Recheck Visit Loop & Before/After Comparator (`Differentiator`)
- **TC-REC-01**: Advancing a job from `Visit 1` to `Visit 2` preserves all Visit 1 evidence read-only; marking a defect `Reopened` appends a Visit 2 entry with follow-up photo & note while keeping Visit 1 original photo intact.
- **TC-REC-02**: Marking a defect `Verified` stamps verified UTC timestamp and increments room/trade/job closure metrics immediately.
- **TC-REC-03**: Before/After comparator renders both Visit 1 original and latest follow-up photo side-by-side and via interactive split curtain slider without stretching aspect ratios.

## Module D · Zero-Stretch Letter/A4 & Per-Trade Delta PDF (`C-03`)
- **TC-PDF-01**: Export **US Letter (`612×792pt`)** and **A4 (`595×842pt`)** full closeout PDFs from a mixed fixture (landscape 16:9 photo, tall portrait 9:16 photo, 400-char multilingual note, 4 trades); verify valid PDF page count, exact mediaBox dimensions, non-zero page rendering, and **zero aspect-ratio distortion** (rendered image rect aspect ratio within `±2%` of source photo aspect ratio).
- **TC-PDF-02**: Per-Trade Delta PDF filter (`Electrical` only, `Changed Since Visit 1`) includes **only** Electrical items created/reopened/verified since Visit 1; zero non-Electrical or unchanged items leak into output.
- **TC-PDF-03**: Zero-watermark guarantee on free active job's full PDF export; offline local file opens cleanly and shares via system Share Sheet without network or helper app.

## Module E · Annual Subscription Billing & Entitlements (`Iron Rule 22` + `Play Billing 9.2.1`)
- **TC-IAP-01**: Zero hardcoded prices — when store products fail to load, Paywall & Settings show unavailable/Retry state (never `$24.99` literal buy CTA).
- **TC-IAP-02**: iOS StoreKit 2 expiration & revocation regression test: a verified transaction with `expirationDate < now` OR `revocationDate != nil` MUST return `isPro == false`; active non-revoked future `expirationDate` returns `isPro == true`.
- **TC-IAP-03**: Android Play Billing `9.2.1` regression test: `UNSPECIFIED_STATE`, `PENDING`, or `isAcknowledged == false` subscription MUST NOT grant Pro until acknowledged; `onResume` re-queries `ProductType.SUBS`; all UI state callbacks execute on Main dispatcher.
- **TC-IAP-04**: Free vs Pro gates: 1st active job is 100% free (archiving frees the slot); attempting to create a 2nd parallel active job, Per-Trade Delta PDF, or Multi-Visit Recheck mode opens the Contextual 3.1.2 Paywall (never triggers silent purchase).
- **TC-IAP-05**: Lapse data freedom: when Pro expires (`isPro` transitions `true -> false`), ALL existing jobs, visit histories, original photos, and PDFs remain permanently readable and exportable.
- **TC-IAP-06**: Compliance disclosure check: Paywall & Settings contain live price + period, 24-hour auto-renew text, clickable Privacy Policy (`https://bigpump.cc/privacy/`), Apple Standard EULA (`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`), `Restore Purchases`, and `Manage Subscription`.

## Module F · Share Card, Portable Backup, 10-Language L10n & Polish
- **TC-SHR-01**: Free 1080×1350 Progress Share Card exports crisp PNG; `Hide Client & Address` defaults ON and suppresses client/address strings in rendered output until toggled off.
- **TC-BAK-01**: Portable `.zip` archive exports full job JSON + media files and imports cleanly into an empty store with byte-identical photo hashes and intact visit history.
- **TC-L10N-01**: All 10 languages (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `de`, `fr`, `es`, `pt-BR`, `it`) pass 100% key coverage CI gate with zero missing keys, zero untranslated placeholders, and instant in-app switching via Settings Row 1.
- **TC-UI-01**: Visual simulator capture in `en`, `zh-Hant`, `ja`, `de` + Light & Dark mode on 375pt/430pt iPhone passes zero truncation, zero overlap, and Iron Rule 25 blind craftsman audit.
