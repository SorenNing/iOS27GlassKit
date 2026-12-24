import Foundation
import UIKit
import Darwin

/// Shared configuration for the @glass-hq/liquid-glass optical engine & new controls inside iOS27GlassKit.
/// Reads the sandbox-safe snapshot via libSandy ("LiquidGlassEngine_ReadConfig") and listens to
/// `com.ning.ios2627anims/changed` for live hot-reload without respring.
@objc(LUI27Config)
final class LUI27Config: NSObject {
    @objc static let shared = LUI27Config()

    private static let domain = "com.ning.ios2627anims" as CFString
    private static let snapshotPath = "/var/mobile/Library/Accessibility/iOS27Animations-liquidglass.plist"
    private static let notifyName = "com.ning.ios2627anims/changed" as CFString

    @objc var enabled: Bool = true
    @objc var materialMode: Int = 0        // 0 = Regular, 1 = Clear
    @objc var appearanceMode: Int = 0      // 0 = Auto, 1 = Light, 2 = Dark
    @objc var fingerGlowEnabled: Bool = true
    @objc var switchEnabled: Bool = false
    @objc var sliderEnabled: Bool = false
    @objc var segmentedEnabled: Bool = false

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
                    cfg.reload()
                    LGGlassSurface.refreshAllActive()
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

        materialMode = intVal("LGMaterialMode", 0)
        appearanceMode = intVal("LGAppearanceMode", 0)
        fingerGlowEnabled = boolVal("LGFingerGlowEnabled", true)
        switchEnabled = boolVal("LGSwitchEnabled", false)
        sliderEnabled = boolVal("LGSliderEnabled", false)
        segmentedEnabled = boolVal("LGSegmentedEnabled", false)
    }
}
