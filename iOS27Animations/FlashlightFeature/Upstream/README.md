# LiquidFlashlight27 / Flashlight 27

Independent iOS 27.3 Dynamic Flashlight port targeting iOS 17 / Dynamic Island devices.
Package ID: `com.ning.liquidflashlight27`. Author/Maintainer: **Ning**.

## Provenance

- Original Core Animation packages (`Flashlight-Dynamic.ca`, `Flashlight-Leading-D83.ca`,
  `Flashlight-Leading-Expanded-D83.ca`) are extracted directly from the user-provided
  `iPhone16,2_27.3_24C5058a_Restore.ipsw`.
- Firmware identity, original paths, byte counts and SHA256 are recorded in
  `firmware-manifest.json`. Three packages, 26 files; all CAML asset references
  must resolve. Unmodified assets are kept under `firmware-original/`.
- Completely standalone package with no dependency on or conflict with any third-party
  flashlight tweak.

## Build and verification

The workflow is **manual-dispatch only** on `macos-latest`. `tools/build.py`
compiles both architectures with Xcode, verifies Apple strict code signatures,
checks genuine `arm64e` subtype `0x80000002`, and creates standard Debian archives.
arm64 rootless installs under `var/jb/`; arm64e uses the RootHide package layout.
`tools/verify.py` independently reads the final archive, all payload MD5s, every
CodeDirectory code page, architecture, injection filters and original asset hashes.

## Runtime architecture

- SpringBoard-only UI injection (`LiquidFlashlight27.dylib`) supporting both RootHide
  (`usr/lib/TweakInject/`) and Rootless (`Library/MobileSubstrate/DynamicLibraries/`)
  bundle path discovery.
- Media backend (`LiquidFlashlight27Media.dylib`) limited to `mediaserverd` and
  `cameracaptured` with zero Framework linkage.
- UI presentation is decoupled from media backend ISP binding so the 27.3 Dynamic Island
  panel and continuous brightness control operate immediately without blocking on ISP state.
- Uses SpringBoard's native `SBFFluidBehaviorSettings` + `UIViewVectorAnimatableProperty`
  spring engine and original `Flashlight-Dynamic.ca` package via `BSUICAPackageView`.
- Writes bounded diagnostic state to `/var/mobile/Library/Caches/lf27-state.json`.
- No auto-respring, daemon kill or userspace reboot in package scripts.
