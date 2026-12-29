# Stitch Screenshots: SeamRoll

SeamRoll targets portrait iPhones running iOS 17 or later and Android phones running Android 10 or later. Both builds package the same fixtures and artwork from `shared/`.

## Build and check

From the repository root, run `python3 apps/seamroll/scripts/verify.py` for the resource and identity checks. On macOS, `bash apps/seamroll/scripts/check.sh` checks annual entitlement expiry and the free quota, builds the Swift engine, exercises the demo seams and privacy masks, and reads back the stress PNG and A4 pages. Its host PDF context uses the iOS page compositor. The iPhone tests exercise the UIKit writer.

- In `apps/seamroll/ios`, run `xcodegen generate`, open `SeamRoll.xcodeproj`, and run the SeamRoll scheme on an iPhone simulator. The debug run action uses the local StoreKit configuration.
- With JDK 17, Android SDK 35 and Gradle 8.11.1, run `gradle -p apps/seamroll/android testDebugUnitTest lintDebug assembleDebug bundleRelease`. The first build resolves the Robolectric SDKs before offline tests run. Run `connectedDebugAndroidTest` on an API 35 emulator for the device checks, including PDF page rendering and screen captures.
- The two CI workflows collect native test results and screenshots. The upload workflow requires an explicit manual dispatch and signing credentials.

## Editing and output

The first launch opens the light chat demo. Importing screenshots replaces a demo or appends to a user sequence. Choosing a demo over a user sequence requires confirmation. Adjustments belong to ordered frame pairs and are stored separately for each axis and auto-strip setting. Privacy strips belong to individual source frames.

Originals stay in private, backup-excluded storage. A failed import leaves the saved roll intact. The decoder rejects individual inputs larger than 32 megapixels or 100,000 pixels on either axis. Mixed widths or heights are aligned to the leading edge with white padding.

PNG preserves the pixel dimensions. Horizontal PNG needs temporary storage for uncompressed tiles. JPEG scales to fit 8 megapixels and a maximum side of 65,500 pixels. PDF uses portrait or landscape A4. The share card starts with the entire preview pixelated. Turning that option off retains any manually added privacy strips.

SeamRoll Pro renews annually and allows unlimited stitched exports while active. The three free user exports include all output formats and privacy strips. Demo exports and share cards are exempt. On Android the share receipt is recorded when a destination is chosen. The system does not report whether the receiving app subsequently saves the file.
