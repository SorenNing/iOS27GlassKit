# Ning — backend integration / evidence

## Parent contract

- Frontend: LF27BeamProtocol.c + LF27BackendCore.c (if already configured) + LF27TorchBridge.mm.
- ISP dylib: LF27BeamProtocol.c + LF27BackendCore.c + LF27Media.mm. Do not link Media into SpringBoard.
- `LF27PublishBeamWidth(width, enabled)` is transport-only. After publishing, parent MUST trigger a genuine system torch setter/update to obtain a new live ISP `this`. This also applies to disabling override/restoration. A setter that suppresses identical-level updates is insufficient; verify its actual ISP call path. Do not toggle off/on to fake refresh.
- Brightness belongs to parent SBUI integration: register normalized setter/reader through `LF27TorchBridgeConfigureBrightness`; feed ONLY verified system observer/hook events into `LF27TorchBridgeBrightnessDidChange`. No guessed KVO or duplicate SBUI hook is installed here. Bridge returns false without an adapter.
- LF27CoreNotify returns 1 = DEFERRED, never driver success. Notifications save request only and NEVER invoke individual/segment. CoreTorch re-reads authoritative notify state and uses this only during the real system call, clearing the pointer before returning. No lease-based or opt-in raw-pointer replay exists.
- packed==0 clears all source/plan/request cache before forwarding original off, even on driver failure. Notifications cannot resurrect the torch.
- Failed segment immediately falls back to original individual with CURRENT system-call arguments. If fallback succeeds, return 0 but preserve segment error in diagnostics; if both fail, return individual error and retain dirty state for a later real system update.
- All Media driver operations/state transitions are under a recursive mutex. Same-thread nested hooks bypass the state machine to original. Parent must not call the portable core concurrently without serialization.

## Channels / status

- Beam: `com.ning.liquidflashlight27.beamwidth`: bit32=enabled; low32=rounded millionths; remaining high bits ignored by receiver. Finite sender input clamps [0,1]; receiver preserves raw uint32 width and binary32 rounding.
- Status: `com.ning.liquidflashlight27.backend.status`: ONLY successfully bound publishers write this. Unbound errors go to `com.ning.liquidflashlight27.backend.debug.<PID>`, avoiding an unbound companion daemon overwriting readiness.
- Status wire: version bits0..7=1, flags8..15, error16..31, signed driver w0 bits32..63. Device flag means a nonzero system torch source was observed, NOT that any cached object is live. LifetimeUnverified remains set: target hardware/session lifetime is not proven.
- Status is last snapshot, not liveness or hardware capability. Multiple successfully bound processes may still last-write-win; process-specific active-owner/heartbeat arbitration is a non-blocking integration NOTE, not implemented or claimed.
- Public APIs are in LF27TorchBridge.h and LF27Media.h; callbacks/context lifetime are parent-owned. Main-thread-only brightness APIs enforce their contract.

## Retained evidence

Existing read-only audit root: `/var/minis/workspace/local-isp-analysis` (user's `/workspace/...` maps here).

- `media-analysis/conclusion.md`, `arithmetic_model.py`, `disassembly-arm64e.txt`, `decode.py`: exact H16/H13 symbols, ABI, bit32/low32 protocol, binary32 width, packed brightness bytes, masks 0x10/0x145/0xaa, zero-group individual(...,0), w0==0 success. Media sample SHA256: `2763a752564e3dff5754e1d7fe6d375364052899867db03687fb2074cb197e36`.
- Relevant unslid arm64e VAs: 0x4500..0x4504 both-symbol gate; 0x4590..0x45ac hook; 0x488c source hook; 0x4948..0x4958 width decode; 0x4974..0x4c74 arithmetic/calls. This implementation intentionally improves failed-segment recovery and does NOT reproduce unsafe cached-this notify replay.
- `sender-disassembly.txt` 0x6a28..0x6a60: clamp, fmadd *1e6+0.5, unsigned truncation. Double-input public encoder does not invent float32 sender preprocessing; receiver keeps original float32 steps.
- `ui-annotated.txt` 0xe2a0 calls `level`; `classes.json` contains SBUIFlashlightController field and flashlightLevelDidChange: callbacks. `objc-stubs.json` lists sharedInstance, setLevel:, and setFlashlightLevel:withError: (NOT proof that a normalized-double setFlashlightLevel: API exists). `sender-and-resource-helper.txt` verifies notify_set_state/post. Insufficient complete SBUI setter ABI/call evidence means brightness hook remains parent's responsibility.
- SDK dlfcn.h lines74..80: NOW=0x2, LOCAL=0x4, GLOBAL=0x8, NOLOAD=0x10. Sample flags 0x12 are NOW|NOLOAD. Media matches 0x12 and only attaches to an already loaded ISP. H16 preferred; H13 tried if H16 unavailable OR either symbol missing. No half-binding.

## Actual validation

`sh tests/backend/run_tests.sh` PASSED: 2,560,256 brightness/width combinations; all 1,000,001 legal low32 widths; 65,536 packed-byte pairs; 1,000,001 protocol roundtrips; invalid/nonfinite/raw-low32/status values; mock ABI/recovery/deferred-notification/no-retained-this/off-failure tests. Python struct.pack binary32 fixtures independently supply width boundaries; expected integer arithmetic uses division, not implementation magic shifts.

Local clang 19 `-fsyntax-only -Wall -Wextra -Werror`: arm64-apple-ios17.2 and arm64e-apple-ios17.2 PASSED for both C files and both .mm files using `/var/minis/shared/sdks/iPhoneOS16.5.sdk`. This is NOT remote CI, link, iOS binary build, package, installation, injection, or hardware verification. Parent alone owns the authorized dual-architecture CI.
