# Dock-only verification

Portable verification checks Dock-only source boundaries, retained Theseus source hashes, one preference key, resource integration and native report validation. `tests/run-simulator.sh` is a local macOS/Xcode UIKit simulator harness; it exercises the Theseus Metal renderer, Dock lifecycle, live backdrop updates and icon interaction. No switch tests or Glassify resources are included. Simulator results are not hardware proof.

## 0.1.27 authorized +60% lighting regression

Run all portable checks (including real compiled C++ execution):

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -B -m unittest discover -s tests -p 'test_*.py' -v
```

`test_performance_exact.py` strips only the exact, sole 11-scalar gain block at the builder tail before checking the original `baseline-025-optics.json` hashes. Released-025 hashes and `Harness/NGBaseline025Renderer.mm` remain unchanged; GPU commands, all 43 Vendor file hashes, geometry/resolution and exact-cache/atomic-route gates stay enforced.

`light60-params-test.cpp` executes the separately extracted frozen-025 and current production builders for 100,000 deterministic cases. Expected bytes come from frozen-025 output plus a handwritten independent 11-field `*= 1.6f` expectation, not the current builder. Each case compares all 1,152 bytes and separately restores only the 44 authorized bytes to prove all other 1,108 bytes unchanged. Coverage includes both themes, both shapes, coarse-blur on/off, dimensions/scales, clamp/nextafter/NaN/infinity boundaries, zero ring/drop-shadow enable values, and literal IEEE-754 expectations at 88pt/3x.

`Harness/NGBaseline027ExpectedRenderer.mm` is test-only: exactly the frozen-025 bytes with the `NGBaseline025` prefix renamed to `NGBaseline027Expected`, plus only the authorized builder-tail gain block. Portable checks verify that entire-file derivation and run its extracted builder against the same independent CPU expectation. The existing harness source glob includes it automatically.

The 12-scene native GPU gate is `backboard.gpu.light60_expected_byte_exact_12_scenes`: all 12 scenes must complete, compare nonempty output, and have exactly zero different bytes against the independent adjusted renderer. The separate `backboard.gpu.light60_face_alpha_rim_health` check retains the original center formula tolerance, alpha/corner and brighter-rim thresholds; it is not whole-image parity with unadjusted 025. The report validator requires the new IDs and exact evidence. Portable CPU execution and cross-target syntax checks do not execute Metal or establish GPU/device results.
