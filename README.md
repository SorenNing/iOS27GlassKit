# iOS 27 Animations + Liquid Switch

0.3.59 新增从 TheseusMenu 1.2 源码并入的玻璃编辑菜单。设置里与「启用27手电筒」同卡，默认关闭；避免与独立版同时安装。原作者信息及上游许可见 `iOS27Animations/GlassEditMenu/Upstream/`。

## 0.3.58：切换至 Reborn Beta 2.2

合并版的动画核心取自 [bazik1337 的 Reborn Beta 2.2](https://github.com/ba31k/ios26-27-anims/releases/tag/reborn-v1.0.0-beta.2.2)（`d00bd06f`），不再编译 1.5.5 核心。`iOS27AnimationsReborn/` 保留原作者源码快照，不另打进合并包。合并版沿用现有偏好域、通知名和 SpringBoard 入口，仅保留已有的偏好读取与视图查找优化；液态桌面及其他扩展模块源码不变。

## 0.3.29: eliminate hosted TabBar long-press lens page bleed without altering glass shader

- Fix long-press glass lens showing sharp page text and app icons through the hosted `ngHostedPlatter` (and dark-mode `lightVeil` leak) using a deterministic two-step local capture in `TabBarFeature/tools/lens_backdrop_patch.py`:
  1. Exclude the TabBar during the lens's local `0.5x` page capture, extend visible edges, and run a fast 3-pass `vImageBoxConvolve_ARGB8888` blur (`16pt` Gaussian approximation) so the ~`4.3pt` overhang outside the bar keeps natural soft ambient page refraction with zero pure-color fake borders.
  2. Composite the light/dark matched hosted platter (`white: 0.98 / 0.16`, `alpha: 0.94`, `1.0` under Reduce Transparency) plus crisp bar rim (`barEdgeShadeLayer` + `.plusLighter` `barEdgeGlowLayer`), shadow, and fading selection pill onto the blurred backdrop before passing it to the **unmodified original 27TabBar 0.5 `TheseusShaders.metal`**.
- Added `tests/tabbar-lens-backdrop-regression.py` verifying source gates, unmodified shader SHA-256, and real Apple `Accelerate` / `CoreGraphics` production `blurPremultipliedBGRA` pixel behavior on macOS CI.

## 0.3.28: restore standalone 27TabBar 0.5 hook and mask parity

- Align integrated `TabBarFeature` runtime directly with standalone `27TabBar 0.5`: install `UITabBar` hooks synchronously inside the constructor on the main thread (before frame-0 layout), restore standalone `if bar.layer.mask !== nativeMask { bar.layer.mask = nativeMask }` auto-reassertion without `relinquished` blacklisting, remove the 0.3.27 `pendingMounts` retry workaround, and remove noisy `UIWindowDidBecomeVisible` / `UISceneDidActivate` reload/fail-closed detach triggers.
- Preserve single-dylib requirements: private `I27TB*` symbol namespace, `TabBarResources.bundle`, independent `TabBarEnabled` snapshot switch (retaining last known valid state on transient IO failure), and standalone `NGSystemTabsBridge` conflict detection.

## 0.3.27: deferred first mount without a user tap

- First-mount retries now exist independently of the refresh timer created after a successful attachment. Incomplete geometry, native buttons, selected item, content, or temporary interaction disabling are rechecked on the main queue with a six-second / 32-attempt upper bound and a maximum of 16 pending weakly-owned bars.
- Repeated layout/scan events coalesce without extending a pending deadline. Success, detach, disabling, hidden/background/window loss, capture deferral and relinquishing ownership cancel pending work; stale callbacks must still match the exact retry object. Capture reconciliation and genuine later lifecycle events may start a new finite attempt.
- A partially initialized state is not treated as a successful attachment. No native masking occurs before normal admission checks; a failed attach is retried through the complete production attach path.
- Renderer, Metal shader, hosted material, selection animation, settings layout and all other features remain unchanged. The production Swift bridge is exercised with Foundation view stand-ins, including a negative control removing retry registration; these are not real-device UIKit/visual tests.

## 0.3.26: complete 27TabBar 0.5 source integration

- The exact 60-file `ning682/27TabBar` 0.5 source snapshot (`dd44125471c450cb0d6af4794ca09c45e30c42c0`) is retained under `TabBarFeature/Upstream`; the original stage transforms and full vendor Swift/Metal sources are preserved. `TabBarFeature/Generated` is reproducible and private-namespaced, and compiles into the same `iOS2627Anims.dylib`, not a second tweak or prebuilt payload.
- Liquid Switch and Liquid Tab Bar occupy **separate adjacent cards**. Final home order: animation, Liquid Switch, Liquid Tab Bar, banner animation, notification card glass, keyboard glow, reset/respring. The three renamed switches are `启用27动画`, `启用液态开关`, `启用键盘光影`.
- `启用液态底栏` is independent and off by default. Settings atomically publishes an exact-file snapshot; app consumers read it using the dedicated libSandy read-only profile, not another sandbox's CFPreferences domain. The animation master does not control it. No new tuning controls are added.
- The integrated bar runs only in eligible iPhone main apps on iOS 16+, not SpringBoard, app extensions or keyboard apps. Disabling removes owned glass and restores owned native masks; foreign replacement masks are not overwritten. Original standalone `NGSystemTabsBridge` detection permanently disables this integrated module for that process, including late library loading.
- `TabBarResources.bundle` independently compiles the original 0.5 shader. Liquid Switch keeps its existing shader and resources. Original upstream files, licenses and independent 27TabBar repository/0.3 fallback remain unchanged.
- Native Foundation tests cover saved preference/snapshot production and consumer round-trips; source/namespace/geometry checks and CI compilation do not establish real-device appearance, interaction or hot-toggle behavior. No installation, injection, SpringBoard restart or software-source publication is automatic.

Анимации iOS 27 для iOS 15–16 (rootless и rootful, arm64/arm64e): открытие и закрытие приложений с эффектом джина, разлёт иконок при закрытии шторки.

<p>
<img src="docs/screenshots/close.jpg" width="100%">
</p>

## Интегрированный Theseus Liquid Switch

- `1.5.9+ningzh1` withdraws the user-confirmed `1.5.8` regression. All non-QQ runtime paths are restored to `1.5.7`; the shared configuration fix is retained.
- Only `com.tencent.mqq` uses a passive visual adapter: native UISwitch handles touches, values and actions; source-owned glass captures its row over an opaque background. No QQ fix is claimed as device-verified.
- `tests/check-qq-switch.py` checks the 1.5.7 scope baseline and executes extracted production ownership/visual control flow on macOS stand-ins. These tests are not a substitute for QQ real-device validation.
- Theseus Switch remains integrated into the single `iOS2627Anims.dylib`; no independent `TheseusSwitch.dylib` or package is produced.
- В главной странице настроек добавлен переключатель «Liquid switch» (по умолчанию выключен). Он управляет заменой системных `UISwitch`; изменения распространяются через существующее Darwin-уведомление.
- Logos-анимации остаются только в SpringBoard; UIKit-фильтр включает ту же библиотеку в приложениях, чтобы там работал переключатель.
- Оригинальные лицензия, уведомление и манифест Theseus сохранены в `iOS27Animations/SwitchFeature/Vendor`.

## Notification Banner Animation

- The reconstructed iOS 15–17 banner motion is compiled into the existing `iOS2627Anims.dylib`; there is no separate banner library, PreferenceBundle or package.
- The Settings home card contains one independent enable switch and one link to the banner detail page. Elasticity, transition duration and dwell duration remain on that detail page.
- Runtime settings use only `com.ning.ios2627anims` and `com.ning.ios2627anims/changed`. No legacy preference domain is read.
- `iOS27Animations/BannerFeature/tests` exercises production motion, reference geometry, compact-line state and clock parsing. These tests are static/native C coverage, not UIKit or device validation.
- The upstream attribution and non-commercial notice are retained in `BannerFeature/NOTICE.md` and `BannerFeature/LICENSE-CC-BY-NC-4.0.txt`.

## Notification card glass source integration (0.3.25 baseline)

- The complete NotificationPlatterGlass 0.2.3 source is integrated into the existing `iOS2627Anims.dylib`; no second tweak library, prebuilt payload or separate dependency package is bundled. Original source: `ning682/NotificationPlatterGlass` commit `4ce3b2e288456b3af8c9e23757aa8e2bbb65c12e`.
- Settings has an independent **通知卡片玻璃** switch (off by default) and a detail page containing all original material/blur/edge controls. Its original preference domain is retained. This feature does not depend on the animation, keyboard or Liquid Switch master controls.
- The notification module is limited to SpringBoard on iOS 17+. Other processes and older systems keep their original behavior. It preserves the 0.2.3 renderer and exact-pixel optimization; integration adds lifecycle gating, safe restoration and a separate Objective-C namespace.
- If the standalone notification-card plugin is loaded, the integrated module stays inactive to avoid double handling. Disable/remove the standalone plugin and reload SpringBoard manually before using the merged module; the package does not forcibly uninstall it.
- All 19 native slider instances in the settings resources now have a separate localized caption immediately above them. Regenerating settings preserves these captions without duplication.
- The 0.3.25 baseline passed its authorized dual-architecture CI build. It has not been automatically installed, injected or published; device appearance and combined banner-animation behavior remain to be tested.

## Keyboard Glass 0.3.24 corner persistence

- Corner radius and edge shape now write the shared appearance overrides, preserving existing legacy and unrelated values. Reopening the page reads those saved values and publishing the existing snapshot updates the edge renderer.
- Native keyboard geometry, material, input-method isolation and candidate behavior are unchanged. This fixes persistence of the existing perimeter controls; it does not clip the native keyboard host.

## Keyboard Glass 0.3.23 input-method isolation

- No keyboard or Liquid Switch hooks are installed inside app extensions or `com.tencent.wetype` / its child bundles. The existing UIKit filter may still load the integrated library; this is an early hook-installation exclusion, not a claim that the loader never loads it.
- In host apps, keyboard edge/candidate behavior is enabled only for a current mode positively identified as a non-extension system mode through validated read-only runtime getters. Third-party, absent, unknown or invalid-ABI modes keep native drawing/input untouched.
- Input-mode change immediately invalidates owned edge jobs and restores owned candidate visibility/interaction before resolving the new mode on the next main turn. No selected mode, responder, key event or `textDocumentProxy` method is changed. Existing hooks in a host are pass-through while a third-party mode is active.
- System keyboard appearance settings and the 0.3.22 visible-region/full-screen protections are retained. Third-party keyboards intentionally receive no Keyboard Glass styling.
- Regression tests use Foundation/CoreAnimation and explicit UIKit stand-ins, not real keyboard typing or device visual acceptance. Installing an update does not unload the old process's hooks: reopen the host app and keyboard extension before testing.

## Установка

1. Sileo → Источники → «+» → `https://repo.ba31k.com/`
2. Установи **iOS 27 Animations**.
3. Настройки → iOS 27 Animations → **Включено**.

Или скачай `.deb` из [Releases](https://github.com/ba31k/ios26-27-anims/releases).

<p>
<img src="docs/screenshots/settings.png" width="260">
<img src="docs/screenshots/advanced.png" width="260">
</p>

## Сурсы

- `iOS27Animations`: Ning 0.3.58, with the Reborn Beta 2.2 animation engine
- `iOS27AnimationsReborn`: unchanged upstream Reborn Beta 2.2 snapshot by bazik1337

```sh
make -C iOS27Animations package FINALPACKAGE=1
make -C iOS27AnimationsReborn package FINALPACKAGE=1
```

Для rootful добавь `THEOS_PACKAGE_SCHEME=`.

Обновления — в канале [@ba31k_tweaks](https://t.me/ba31k_tweaks). Автор — [@bazik1337](https://t.me/bazik1337).
