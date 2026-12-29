# Tile Calculator: TileGrid

The iPhone app uses SwiftUI and StoreKit 2. The Android app uses Compose and Play Billing. Both keep one local binder with selectable rooms. JSON exports include room names, geometry, materials settings, language, units and locked offsets. Purchases and rating state stay outside the backup.

## Build and test

Run these commands from the worktree root.

- Run `python3 apps/tilegrid/scripts/verify.py` for identity, resources, permission inputs and translation parity.
- Run `bash apps/tilegrid/scripts/check.sh` with the macOS Swift compiler for the portable math and persistence tests.
- For iPhone, generate the project with `cd apps/tilegrid/ios && xcodegen generate`. Open the TileGrid scheme in Xcode. The Run configuration uses the local StoreKit catalog. The test workflow builds for iPhone and exports the UI test attachments.
- For Android, use JDK 17, Gradle 8.11.1 and SDK 35. Run `gradle -p apps/tilegrid/android prepareRobolectricSdks testDebugUnitTest lintDebug assembleDebug bundleRelease`. Gradle resolves the instrumented SDK ahead of the offline Robolectric run. Use `connectedDebugAndroidTest` with an API 35 emulator for PDF, image and UI checks.
- Edit translations in `scripts/strings.txt` and run `python3 apps/tilegrid/scripts/localize.py`. The columns follow en, zh-Hant, zh-Hans, ja, ko, de, fr, es, pt-BR and it. Launcher regeneration uses `scripts/icons.py` with Pillow.

## Planning conventions

Coordinates are inches from the room's lower left, positive up and right. Custom vertices follow the perimeter in either direction. Their bounding box starts at zero on each axis. L rooms use a bottom-right recess. T rooms divide the recess width equally between the bottom corners. Overlapping cutouts are subtracted once.

Drag the lock to move the tile origin. Drag elsewhere to pan. The hand button switches the entire board to origin adjustment. Pinch to zoom. Tap the middle of the nudge pad for coarse steps. Editing a demo's dimensions creates a custom copy on save. The binder's combined quantities include every listed room, including demos.

The engine divides the polygon into vertical slabs at each wall vertex and cutout edge. It subtracts occupied intervals and clips each convex remainder in tile coordinates. A tile can contain multiple clipped regions. Its cut size is their shared bounding rectangle along the tile axes. The herringbone motif contains two perpendicular effective tiles. With grout included in L and W, lattice translations are (L,L) and (−W,W). Their determinant is 2LW. Positions use integer indices and one rotation about the locked origin.

Offcut pairing reserves a 1/8-inch saw kerf across the long dimension. Area per box is stored in square feet. Grout uses 100 lb/ft³ and 10 lb or 5 kg packages. Mortar coverage is scaled by package mass for 20 kg bags. Check the actual manufacturer's coverage before ordering. Print the Letter PDF at actual size to retain its stated scale.

Validation limits include 64 custom vertices, 20 cutouts per room, 2,400 inches per room axis and a 50,000-cell estimate per room. The limits guard interactive rendering and imported data. The paid room count has no fixed cap.
