# GPX Viewer: TrackFolio

TrackFolio opens local GPX, KML, KMZ and TCX files. The shaded relief and contour lines are illustrative. Distances, route geometry, waypoints and profiles come from the file. The three bundled routes are generated examples. Neither the background nor the examples should be used for navigation.

## Build and test

Run the following checks from the repository root. The first uses only Python's standard library. The second needs the macOS Swift toolchain, libxml2 and zlib.

```sh
python3 apps/trackfolio/scripts/verify.py
bash apps/trackfolio/scripts/check.sh
```

For iOS, run `xcodegen generate` in `apps/trackfolio/ios`, then open `TrackFolio.xcodeproj` in Xcode and select the TrackFolio scheme and an iPhone simulator. The scheme references the local StoreKit configuration. XCTest and XCUITest run on the simulator. The command-line suite separately measures debug and optimized Swift builds.

For Android, use JDK 17, SDK 35 and Gradle 8.11.1. From the repository root, run the following commands with an API 35 emulator available for the second command.

```sh
gradle -p apps/trackfolio/android testDebugUnitTest lintDebug assembleDebug bundleRelease
gradle -p apps/trackfolio/android connectedDebugAndroidTest
```

The build resolves its dependencies and stages both instrumented Robolectric SDKs before test execution. CI checks the merged permissions and saves screenshots. Review device captures, real store transactions, denied photo access and gesture performance before release. The TestFlight workflow requires manual dispatch and signing secrets.

## Data and editing

- The vault stores each track separately. Imports retain the original bytes. The ordered index can be rebuilt from the track records.
- Trim, split, reverse and merge save new tracks. Rename and waypoint changes update the selected track. Reversing keeps timestamps in playback order. A split shares the cut point. Merging removes an identical shared endpoint.
- A ZIP contains the index, track records and retained originals. Restore adds missing tracks, skips identical records and retains both versions when an ID conflicts. Entitlements and export counts stay outside the ZIP.
- Import limits are 96 MiB per route and 512 MiB per backup. Archive readers bound expansion and never extract user-supplied paths. Large files and backups also require available device memory.
- Share cards hide waypoint annotations and coordinates by default. The route shape and title remain visible.
- Export quota applies only after a successful GPX or KML save. Samples and edits derived entirely from samples remain exempt. Viewing, scrubbing, PNG cards and library backups are free.
