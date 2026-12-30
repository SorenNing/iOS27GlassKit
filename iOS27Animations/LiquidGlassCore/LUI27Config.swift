import Foundation
import UIKit
import Darwin

/// Identifies each independent glass module so its Material (Regular/Clear) and Appearance (Auto/Light/Dark)
/// can be configured independently in Settings -> iOS27features.
@objc enum LGFeatureModule: Int {
    case controls = 0
    case tabBar = 1
    case glass3D = 2
    case popupGlass = 3
    case editMenu = 4
    case systemGlass = 5
    case controlCenter = 6
}

/// Shared configuration for the @glass-hq/liquid-glass optical engine & controls inside iOS27GlassKit.
/// Reads the sandbox-safe snapshot via libSandy ("LiquidGlassEngine_ReadConfig") and listens to
/// `com.ning.ios2627anims/changed` for live hot-reload without respring.
@objc(LUI27Config)
final class LUI27Config: NSObject {
    @objc static let shared = LUI27Config()

    private static let domain = "com.ning.ios2627anims" as CFString
    private static let snapshotPath = "/var/mobile/Library/Accessibility/iOS27Animations-liquidglass.plist"
    private static let notifyName = "com.ning.ios2627anims/changed" as CFString

    @objc var enabled: Bool = true
    // Legacy global fallbacks
    @objc var materialMode: Int = 0        // 0 = Regular, 1 = Clear
    @objc var appearanceMode: Int = 0      // 0 = Auto, 1 = Light, 2 = Dark

    // Per-module independent material (0 = Regular, 1 = Clear) & appearance (0 = Auto, 1 = Light, 2 = Dark)
    @objc var tabBarMaterialMode: Int = 0
    @objc var tabBarAppearanceMode: Int = 0
    @objc var glass3DMaterialMode: Int = 0
    @objc var glass3DAppearanceMode: Int = 0
    @objc var popupMaterialMode: Int = 0
    @objc var popupAppearanceMode: Int = 0
    @objc var editMenuMaterialMode: Int = 0
    @objc var editMenuAppearanceMode: Int = 0
    @objc var systemGlassMaterialMode: Int = 0
    @objc var systemGlassAppearanceMode: Int = 0
    @objc var controlCenterMaterialMode: Int = 0
    @objc var controlCenterAppearanceMode: Int = 0

    @objc var fingerGlowEnabled: Bool = true
    @objc var switchEnabled: Bool = false
    @objc var sliderEnabled: Bool = false
    @objc var segmentedEnabled: Bool = false
    @objc var topProgressiveBlurEnabled: Bool = true

    func materialMode(for module: LGFeatureModule) -> Int {
        switch module {
        case .controls: return materialMode
        case .tabBar: return tabBarMaterialMode
        case .glass3D: return glass3DMaterialMode
        case .popupGlass: return popupMaterialMode
        case .editMenu: return editMenuMaterialMode
        case .systemGlass: return systemGlassMaterialMode
        case .controlCenter: return controlCenterMaterialMode
        }
    }

    func appearanceMode(for module: LGFeatureModule) -> Int {
        switch module {
        case .controls: return appearanceMode
        case .tabBar: return tabBarAppearanceMode
        case .glass3D: return glass3DAppearanceMode
        case .popupGlass: return popupAppearanceMode
        case .editMenu: return editMenuAppearanceMode
        case .systemGlass: return systemGlassAppearanceMode
        case .controlCenter: return controlCenterAppearanceMode
        }
    }

    private var opticalSettings: [Int] {
        [materialMode, appearanceMode, tabBarMaterialMode, tabBarAppearanceMode,
         glass3DMaterialMode, glass3DAppearanceMode, popupMaterialMode, popupAppearanceMode,
         editMenuMaterialMode, editMenuAppearanceMode, systemGlassMaterialMode, systemGlassAppearanceMode,
         controlCenterMaterialMode, controlCenterAppearanceMode,
         fingerGlowEnabled ? 1 : 0]
    }
    private static var libSandyApplied = false
    private static func acquireSandboxAccess() {
        guard !libSandyApplied else { return }
        typealias ApplyFn = @convention(c) (UnsafePointer<CChar>) -> Int32
        var fn: ApplyFn?
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "libSandy_applyProfile") {
            fn = unsafeBitCast(sym, to: ApplyFn.self)
        } else {
            var info = Dl_info()
            let anchor = unsafeBitCast(LUI27Config.self as AnyObject, to: UnsafeRawPointer.self)
            var candidates: [String] = []
            if dladdr(anchor, &info) != 0, let cname = info.dli_fname {
                var resolvedBuf = [CChar](repeating: 0, count: Int(PATH_MAX))
                let path = (realpath(cname, &resolvedBuf) != nil) ? String(cString: resolvedBuf) : String(cString: cname)
                for marker in ["/Library/MobileSubstrate/DynamicLibraries/", "/usr/lib/TweakInject/"] {
                    if let range = path.range(of: marker, options: .backwards) {
                        candidates.append(String(path[..<range.lowerBound]) + "/usr/lib/libsandy.dylib")
                    }
                }
            }
            candidates.append("/var/jb/usr/lib/libsandy.dylib")
            candidates.append("/usr/lib/libsandy.dylib")
            for lib in candidates {
                if let h = dlopen(lib, RTLD_NOW | RTLD_LOCAL),
                   let sym = dlsym(h, "libSandy_applyProfile") {
                    fn = unsafeBitCast(sym, to: ApplyFn.self)
                    break
                }
            }
        }
        if let apply = fn {
            _ = "LiquidGlassEngine_ReadConfig".withCString { apply($0) }
            libSandyApplied = true
        }
    }

    private override init() {
        super.init()
        reload()
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, obs, _, _, _ in
                guard let obs else { return }
                let cfg = Unmanaged<LUI27Config>.fromOpaque(obs).takeUnretainedValue()
                DispatchQueue.main.async {
                    let look = cfg.opticalSettings
                    let inputs = [cfg.switchEnabled, cfg.sliderEnabled, cfg.segmentedEnabled]
                    let oldTop = cfg.topProgressiveBlurEnabled
                    cfg.reload()
                    if inputs != [cfg.switchEnabled, cfg.sliderEnabled, cfg.segmentedEnabled] { lgRefreshMountedControls() }
                    if oldTop != cfg.topProgressiveBlurEnabled { LGProgressiveBlurView.refreshBars() }
                    if look != cfg.opticalSettings { LGGlassSurface.refreshAllActive() }
                }
            },
            Self.notifyName,
            nil,
            .deliverImmediately
        )
    }

    private func readSnapshotDict() -> [String: Any]? {
        Self.acquireSandboxAccess()
        if let data = try? Data(contentsOf: URL(fileURLWithPath: Self.snapshotPath)),
           let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            return obj
        }
        return nil
    }

    @objc func reload() {
        let snap = readSnapshotDict()
        CFPreferencesAppSynchronize(Self.domain)

        func boolVal(_ key: String, _ fallback: Bool) -> Bool {
            if let v = snap?[key] as? Bool { return v }
            if let n = snap?[key] as? NSNumber { return n.boolValue }
            if let v = CFPreferencesCopyAppValue(key as CFString, Self.domain) {
                if let b = v as? Bool { return b }
                if let n = v as? NSNumber { return n.boolValue }
            }
            return fallback
        }
        func intVal(_ key: String, _ fallback: Int) -> Int {
            if let n = snap?[key] as? NSNumber { return n.intValue }
            if let v = CFPreferencesCopyAppValue(key as CFString, Self.domain) as? NSNumber {
                return v.intValue
            }
            return fallback
        }

        let legacyMat = intVal("LGMaterialMode", 0)
        let legacyApp = intVal("LGAppearanceMode", 0)
        materialMode = legacyMat
        appearanceMode = legacyApp

        tabBarMaterialMode = intVal("LGTabBarMaterialMode", legacyMat)
        tabBarAppearanceMode = intVal("LGTabBarAppearanceMode", legacyApp)
        glass3DMaterialMode = intVal("LGGlass3DMaterialMode", legacyMat)
        glass3DAppearanceMode = intVal("LGGlass3DAppearanceMode", legacyApp)
        popupMaterialMode = intVal("LGPopupMaterialMode", legacyMat)
        popupAppearanceMode = intVal("LGPopupAppearanceMode", legacyApp)
        editMenuMaterialMode = intVal("LGEditMenuMaterialMode", legacyMat)
        editMenuAppearanceMode = intVal("LGEditMenuAppearanceMode", legacyApp)
        systemGlassMaterialMode = intVal("LGSystemGlassMaterialMode", legacyMat)
        systemGlassAppearanceMode = intVal("LGSystemGlassAppearanceMode", legacyApp)
        controlCenterMaterialMode = intVal("LGControlCenterMaterialMode", legacyMat)
        controlCenterAppearanceMode = intVal("LGControlCenterAppearanceMode", legacyApp)

        fingerGlowEnabled = boolVal("LGFingerGlowEnabled", true)
        switchEnabled = boolVal("LGSwitchEnabled", false)
        sliderEnabled = boolVal("LGSliderEnabled", false)
        segmentedEnabled = boolVal("LGSegmentedEnabled", false)
        topProgressiveBlurEnabled = boolVal("LGTopProgressiveBlurEnabled", true)
    }
}
