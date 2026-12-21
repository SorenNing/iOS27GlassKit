# Dock-only simulator contract

The UIKit harness builds the actual Dock runtime, Theseus source subset, Metal library and test harness with `NG_TESTING=1`. It tests real Metal resource loading/rendering, changing wallpaper pixels, capture throttling, hidden Dock suspension, restoration on disable and preservation of Dock icon hit-testing. It must not compile or reference switch implementation code or Glassify. Preference fixtures contain only `enabledDock` and restore sandboxed preference state after completion. Runs use only local Xcode Simulator; no remote dispatch or device installation.
