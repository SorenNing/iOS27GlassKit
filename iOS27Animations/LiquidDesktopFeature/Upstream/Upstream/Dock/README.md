# dock27

Author / Maintainer: **Ning**. Package identity remains `com.ning.glassswitchdock` for in-place upgrades.

Desktop Dock and Floating Dock use Theseus Clear with the explicitly requested lighting/contour adjustments below. SpringBoard owns the icons, gestures and layout. The sole setting remains **启用 Dock 玻璃**, enabled by default.

## 0.1.35 — reduce CPU contention without changing optics

Retained-reference Metal command buffers can reuse one exact-key immutable resource set per encoding thread without entering the shared render lock on a hit. Device, library or shutdown changes invalidate the sets. Unretained command buffers and misses keep the locked path. No frame pixels are cached. The frontend skips redundant work when disabled or outside an appearance handoff. Shader source, capture resolution, blending, shadows and animation policy remain unchanged.

## 0.1.34 — Dock performance backport

Port event-driven geometry caching, thread-local Metal pass descriptor reuse and MRU-first uniform caches from LiquidGlass27. Keep the standalone optics, capture resolution and blending unchanged.

## 0.1.33 — restore the Clear preset side-band bias

Restore the upstream `bandBias = -0.3` so the original left/right dark band is visible again. No synthetic outline is added. The `0.48×` edge glow, straight-edge black-line removal, shadows, refraction and no-blur GPU fast path are unchanged. Simulator regression compares both sides against a separate zero-bias render.

## 0.1.32 — original lateral dark side-band restored + stutter/thermal/smoothness optimization

Authorized relative to `0.1.31`:
- **Restore original lateral dark edge**: remove the custom `ngDockPlatterShadeAlpha` dark contour completely and restore the original Vendor `TheseusShaders.metal` side-band (`OLD_BAND` with `GLASS_BAND_EXTENT_PT = 0.5333` / `GLASS_BAND_REMAP = 0.5`), keeping top/bottom black lines absent, inner ring shadow (`0.0864`) + outer host `CALayer` shadow (`0.144`/`0.2016`, `-20%` vs `0.1.29`), edge glow `0.48×` (`-20%` vs `0.1.30`), `-25%` refraction, zero background blur, and `dock27` naming unchanged.
- **Zero-visual-change performance, thermal & smoothness optimizations**:
  - **GPU specialization (`no_blur_shader.py` + `NGTheseusClearRenderer.mm`)**: Metal function constant (`kDockFastClear`) eliminates dead `lens26Fragment`, `combinedShape*`, `lensSuperellipse`, `!chainOn`, `!nativeGlass`, unused 4 textures, and dead branches; skips interior `shapeGradient` (`-(dist + chainWarp.z) >= glowHeight + 1.5`) and deep-interior `nativeGlassNormal`, reuses `ng` across chain/rim, reuses `MTLRenderPassDescriptor` (`gReusablePassDesc`), and caches 4 immutable shared `id<MTLBuffer>` uniform buffers. Verified **<=1-LSB** Metal fast-math rounding parity (>=99.9% byte-exact, `maxChannelDelta <= 1`) vs unoptimized Metal oracle across all 12 GPU test scenes.
  - **`backboardd` IPC & dispatch (`NGBackboardRender.mm`, `NGBackboardRegister.mm`)**: lock-free `std::atomic` `ReadDockGeometry` cache (zero mutex per frame), atom route check before ObjC field reads, `__unsafe_unretained` field reads, and unlikely branch hints for Dock filter interception.
  - **SpringBoard main-thread (`src/NGDock.mm`, `src/Tweak.m`)**: set QuartzCore `CABackdropLayer` overhead-cutting flags (`marginWidth = 0`, `zoom = 0`, `zoomEnabled = NO`, `usesGlobalGroupNamespace = NO`, `allowsInPlaceFiltering = NO`, `reducesCaptureBitDepth = NO`), fast steady-state exit in `NGRefreshDock` (skipping redundant `convertRect`, `subviews` scans, `CATransaction`, `NGDockUpdateShadow`, and `CAFilter` KVC), lazy `NGDockIsPresented` outside active crossfades, and skip redundant startup window scans once hooked/bound.

## 0.1.31 — lateral-only dark edge (-40%), edge glow (-20%), display name `dock27`

Authorized relative to `0.1.30`:
- **Remove top/bottom black lines & reduce lateral dark edge by 40%**: weight `ngDockPlatterShadeAlpha` outer 0–2px dark rings by `normalX^6` (`edgeWeight = nx2 * nx2 * nx2`) so top and bottom straight edges (`normalX = 0`) have zero black outline, and reduce the retained lateral dark-edge gain from `1.8×` to **`1.08×`** (`1.8 × 0.6`).
- **Edge glow -20%**: reduce the clamped `glassRimComposite` glow delta from `0.60×` (`0.1.30`) to **`0.48×`** (`0.60 × 0.80`), keeping hue and band width intact.
- **Display name**: change the user-visible plugin / PreferenceLoader / settings title to **`dock27`** (package ID `com.ning.glassswitchdock`, Author/Maintainer `Ning`, `0.1.30` `-20%` shadows, zero blur, `-25%` refraction, `0.1.28` theme handoff and all optimizations unchanged).

## 0.1.30 — edge glow -40% and shadows -20%

Authorized relative to released 0.1.29:
- **Edge glow -40%**: scale the visible clamped `glassRimComposite` glow delta by **0.6** (`mix(clamp(color, 0, 1), clamp(color + light * (glassVibrancy(...) - color), 0, 1), 0.6f)` when `light > 0`) in the derived Metal shader, avoiding highlight over-extrapolation clamping and achieving a linear ~40% edge glow reduction across light, colored and dark backgrounds without distorting hue or glow band width.
- **Shadows -20%**: multiply both active shadow strengths by **0.8** relative to `0.1.29` — native Metal inner ring shadow (`glassShadow.x = 0.06 × 1.8 × 0.8 = 0.0864`) and SpringBoard unclipped host `CALayer` outer drop shadow (`opacity = 0.10 × 1.8 × 0.8 = 0.144` light / `0.14 × 1.8 × 0.8 = 0.2016` dark; `shadowRadius = 8.0`, `shadowOffset = (0, 6.0)` preserved). Analytic `1.8×` dark-edge rim contour (`ngDockPlatterShadeAlpha`), zero background blur, `-25%` refraction, all GPU/CPU stutter-thermal optimizations, `0.1.28` theme handoff, Vendor bytes and IPC remain unchanged.

## 0.1.29 — Option B visible dark edge/shadow (×1.8), zero blur, -25% refraction and strict stutter/thermal optimization

Authorized relative to released 0.1.28:
- **Zero background blur**: remove all 4 Gaussian blur passes, blur scratch textures/pipelines and the 25-tap `glassHalfResBackdrop` rim-backdrop convolution; render in one single full-resolution composite pass directly from the live sharp backdrop.
- **Refraction -25%**: multiply refraction displacement amplitudes (`mergeParams.w`, `chainInner.x`, `glassOuter.x`) by **0.75**; heights, edge width, IOR and chromatic spread stay unchanged.
- **Option B real visible dark edge & shadow (×1.8), bright highlights unchanged**:
  - Inside glass (Metal): replace the Clear preset's no-op side band with an analytic physical-pixel AA dark rim contour (`ngDockPlatterShadeAlpha`, **1.8×** gain, applied before the unchanged 0.1.28 `1.6×` edge light/glow) and enable the native inner ring shadow at **0.06 × 1.8 = 0.108** (`glassShadow.x`).
  - Outside glass (unclipped native host `CALayer` in `src/NGDock.mm`): cast a cached-`shadowPath` outer drop shadow (`opacity = 0.10 × 1.8 = 0.18` light / `0.14 × 1.8 = 0.252` dark, `radius = 8.0`, `offset = (0, 6.0)`), dynamically scaled with `backgroundAlpha` and cleanly restored to saved baseline on disable or safe mode (`glassShadow.y` remains `0` so clipped Metal corner alpha stays zero).
- **Strict zero-visual-change stutter/thermal/frame-drop optimizations**:
  - **GPU (Metal shader, verified 0-byte diff vs unoptimized oracle across 12 scenes)**: skip dead `chainNormal` (`nq`), `chainItem` SDF and `itemTexture.sample` on native glass pixels; skip `nativeGlassNormal` in the interior where `dq >= innerH` and outer refraction is off; skip redundant `sourceTexture.sample` (`back`) for interior pixels (`rimD <= -1.0`); fast-path analytic edge coverage for deep interior pixels (`d < -3px`); short-circuit `glassDropShadow` when `glassShadow.y <= 0` and 4× `glassLight` + `glassVibrancy` outside the 8pt highlight band; early-exit transparent exterior/margin pixels without sampling `blurredTexture`.
  - **Backboardd CPU/Metal submission**: reuse a single `MTLRenderPassDescriptor`, pre-allocate a static GPU `MTLBuffer` for zero `mergeShapes`, batch all 5 fragment textures in one `setFragmentTextures:withRange:` call, and retain the exact-bit 4-entry uniform cache and lock-free atomic route table.
  - **SpringBoard main thread**: cache per-class `backgroundView` selector/ivar lookup (zero per-layout `NSMethodSignature`), cache `CABackdropLayer`/`CAFilter` classes and direct `isEnabled`/`setEnabled:` IMPs plus `_appliedFilter` pointer check (zero steady-state KVC/`@try`), use compile-time constant filter names, avoid redundant `NGSeenDocks()` insertions, resolve Dock classes once per window scan, and update cached `shadowPath` only when geometry changes.

All Vendor files remain byte-for-byte unchanged, and all 0.1.28 theme-handoff semantics, IPC, public ABI, icons, gestures and sole `enabledDock` setting are preserved. CI verifies 12 GPU scenes byte-for-byte against an independent unoptimized oracle, high-frequency checkerboard contrast, real darkened pixels against an unboosted negative control, outer drop-shadow scaling/restoration, and all 0.1.28 theme-handoff assertions. Portable/simulator checks do not substitute for real-device thermal/FPS measurements.

## 0.1.28 — appearance-transition handoff

Keep the live glass view and installed filter while the native Dock material is replaced. Dark/light rendering now reads the appearance bit already published with geometry, rather than replacing the filter route. A bounded one-second guard ignores only the outgoing native background crossfade during an actual appearance event; Dock/ancestor hiding still applies, and a weak, generation-checked one-shot completion applies the latest requested background alpha. No display-link, periodic polling or frame snapshot is added. The 0.1.27 optical renderer, shader, +60% fields, sampling and GPU passes are byte-for-byte unchanged. UIKit fixture regressions cover continuous alpha/layer identity and legitimate hiding, not a recording of a real SpringBoard transition; device verification remains necessary.

## 0.1.27 — requested lighting/shadow parameters +60%

Multiply only the 11 previously listed scalar fields by 1.6: rim glow, specular intensity/focus, contour, lens light amount, lens fall strength, highlight brightness/saturation/offset and shadow sigma/extent. Both light/dark modes use the same multiplier. Zero-valued ring shadow remains zero. Blur, refraction, geometry, opacity, shader bytes, GPU passes, frame cadence, animation and performance optimizations are unchanged. The change intentionally alters the lighting; this version is not pixel-identical to unmodified 0.1.26. CPU tests compare all 1152 uniform bytes to an independently adjusted frozen baseline; GPU tests compare against a test-only expected renderer with the same explicit adjustment.

Production renders through a custom CABackdropLayer filter and the compositor's live GPU source texture. No UIKit screenshots, CPU pixel readback, polling timers or frame-rate throttling are added.

## 0.1.26 — exact-output CPU optimizations

- Lock-free atomic route lookup for system Gaussian-filter traffic; unrelated filters immediately pass through.
- Four-entry, raw-float-bit keyed cache for unchanged glass uniforms and blur specifications. No cached background frames, no rounded geometry keys, no stale animation samples.
- Same-format Metal pipelines bypass per-frame Objective-C dictionary lookups. Device/library changes invalidate the cache.
- Shader, optical equations, texture formats, sampling resolutions, all five passes, blend/clear settings and animation hooks are frozen against released 0.1.25.
- Debian payload uses lossless XZ 9-extreme with a bounded dictionary. No signed executable or image is stripped or removed for compression. Original third-party copyright/license files remain intact.

`tools/test-local.py` executes the production CPU byte-equivalence and concurrent-route regressions. macOS CI separately compiles both genuine arm64/arm64e packages, runs the UIKit/Metal harness and strict Apple signature verification. Neither substitutes for device thermal/FPS measurements.
