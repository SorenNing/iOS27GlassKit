#!/usr/bin/env python3
"""Exact-file checks + real production-header Foundation tests on macOS.

Linux performs source/profile checks and, when clang + an Apple SDK exist,
strict arm64 AND arm64e syntax checks. Apple runtime tests are explicitly SKIPped.
PACKAGE_SCHEME=rootless expects the profile already prepared by the parent's
rootless preparation step; the source/default profile is RootHide.
"""
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
HEADER = ROOT / "shared/TabBarConfiguration.h"
HARNESS = ROOT / "tests/tabbar-configuration.m"
PROFILE = ROOT / "iOS27Animations/layout/Library/libSandy/TabBar_ReadConfig.plist"
SNAPSHOT = "/var/mobile/Library/Accessibility/iOS27Animations-tabbar.plist"
FLAGS = ["-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror", "-I", str(ROOT)]


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def function(source, name):
    match = re.search(r"static\s+inline\s+[^;{}]*\b" + re.escape(name) + r"\s*\([^;{}]*\)\s*\{", source)
    require(match, f"missing static inline function {name}")
    start = match.end()
    depth = 1
    for end in range(start, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if not depth:
            return source[start:end]
    raise AssertionError(f"unterminated function {name}")


def source_checks():
    source = HEADER.read_text()
    for name, literal in (("CG27TBDomain", "com.ning.ios2627anims"),
                          ("CG27TBChanged", "com.ning.ios2627anims/changed"),
                          ("CG27TBKey", "TabBarEnabled"),
                          ("CG27TBStandaloneSearchKey", "TabBarStandaloneSearchEnabled"),
                          ("CG27TBAdaptiveWidthKey", "TabBarAdaptiveWidthEnabled"),
                          ("CG27TBConfigurationPath", SNAPSHOT)):
        require(re.search(r"\b" + name + r'\s*=\s*@"' + re.escape(literal) + r'"', source), name)
    for name in ("CG27TBDecodeBoolean", "CG27TBPublishValue", "CG27TBPublishConfig",
                 "CG27TBPublishSavedPreference", "CG27TBReadSnapshot", "CG27TBReadSnapshotConfig",
                 "CG27TBAcquireReadAccess"):
        function(source, name)
    read = function(source, "CG27TBReadSnapshot")
    read_cfg = function(source, "CG27TBReadSnapshotConfig")
    acquire = function(source, "CG27TBAcquireReadAccess")
    publish = function(source, "CG27TBPublishConfig")
    saved = function(source, "CG27TBPublishSavedPreference")
    write = function(source, "CG27TBWriteSnapshotConfig")
    require("*outValue = NO" in read and "*outConfig = CG27TBDefaultConfig()" in read_cfg,
            "snapshot failures must overwrite stale ON with NO")
    for forbidden in ("CFPreferences", "SavedValue", "SavedDictionary", "stringByDeletingLastPathComponent", "getenv"):
        require(forbidden not in read and forbidden not in read_cfg, f"consumer must not use {forbidden}")
    require("CG27TBReadSnapshot" not in acquire and "CFPreferences" not in acquire,
            "grant API must not load private preferences")
    require('apply("TabBar_ReadConfig")' in acquire and '"libSandy_applyProfile"' in acquire,
            "exact profile name and dynamic shim resolution")
    for token in ("dladdr", "realpath", "/Library/PreferenceBundles/", "/usr/lib/TweakInject/"):
        require(token in source, f"missing real image/jbroot support: {token}")
    for token in ("O_NOFOLLOW", "O_EXCL", "O_NONBLOCK", "AT_SYMLINK_NOFOLLOW", "st_nlink", "4096"):
        require(token in source, f"missing bounded/safe IO: {token}")
    require(write.index("fchmod(fd, 0644)") < write.index("renameat("), "0644 must precede commit")
    require(write.index("fsync(fd)") < write.index("renameat("), "data must sync before commit")
    require(publish.index("CG27TBWriteSnapshotConfig") < publish.index("CFNotificationCenterPostNotification"),
            "notify only after successful commit")
    require("if (!CG27TBWriteSnapshotConfig" in publish, "failed saves must not notify")
    require("CG27TBIsPublisher" in publish and "CG27TBIsPublisher" in saved,
            "only Settings may publish")
    require(saved.index("CG27TBIsPublisher") < saved.index("CG27TBReadSavedBoolKey"),
            "do not read the Settings domain from another App")
    require("BOOL enabled = NO" in saved, "missing saved key must default OFF")
    require("if (count < 2 || count > 5) return NO;" in source, "snapshot must allow only known schema and boolean keys")
    require('#import "shared/TabBarConfiguration.h"' in HARNESS.read_text(),
            "native tests must include the actual production header")
    scheme = os.environ.get("PACKAGE_SCHEME", "roothide")
    require(scheme in ("rootless", "roothide"), f"unsupported PACKAGE_SCHEME={scheme!r}")
    expected = SNAPSHOT if scheme == "rootless" else "/rootfs" + SNAPSHOT
    require(plistlib.loads(PROFILE.read_bytes()) == {
        "AllowedProcesses": ["*"], "Extensions": [{"type": "file",
        "extension_class": "com.apple.app-sandbox.read", "path": expected}]},
        f"{scheme} profile must grant one exact read-only file, never a directory")
    runtime = ROOT / "iOS27Animations/TabBarFeature/Sources/TabBarIntegration.m"
    if runtime.exists():
        text = runtime.read_text()
        start = text.index("static BOOL I27TBLoadConfig(CG27TBConfig *outConfig) {")
        body = text[start:text.index("\n}", start)]
        require(body.index("CG27TBAcquireReadAccess()") < body.index("CG27TBReadSnapshotConfig(&config)"),
                "runtime reload must acquire before each snapshot read")
        require("CFPreferencesCopyAppValue" not in text, "runtime must never read another App's preferences")
    print(f"PASS production API/schema/fail-closed/atomic-save source checks and {scheme} exact-file profile", flush=True)


def syntax_checks(temp, definitions):
    clang = shutil.which("clang")
    candidates = [os.environ.get("IOS_SDK_ROOT", ""), os.environ.get("SDKROOT", ""),
                  "/var/minis/shared/sdks/iPhoneOS16.5.sdk", "/opt/theos/sdks/iPhoneOS16.5.sdk"]
    sdk = next((pathlib.Path(p) for p in candidates if p and
                (pathlib.Path(p) / "System/Library/Frameworks/Foundation.framework/Headers/Foundation.h").exists()), None)
    if not clang or sdk is None:
        print("SKIP Apple SDK syntax checks: " + ("clang missing" if not clang else "no real iPhoneOS SDK found"), flush=True)
        return
    smoke = temp / "production.m"
    smoke.write_text('#import "shared/TabBarConfiguration.h"\n')
    for arch in ("arm64", "arm64e"):
        base = [clang, "-fsyntax-only", "-target", f"{arch}-apple-ios16.0", "-isysroot", str(sdk), *FLAGS]
        subprocess.run([*base, str(smoke)], check=True)
        subprocess.run([*base, *definitions, str(HARNESS)], check=True)
        subprocess.run([*base, *definitions, "-DCG27TB_TEST_NO_SANDY=1", str(HARNESS)], check=True)
        print(f"PASS strict {arch} production header + native harness/shim-unavailable syntax ({sdk})", flush=True)


def app(binary, directory, identifier):
    executable = directory / "Contents/MacOS/configuration"
    executable.parent.mkdir(parents=True)
    shutil.copy2(binary, executable)
    (directory / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": identifier, "CFBundleExecutable": "configuration",
        "CFBundlePackageType": "APPL", "CFBundleName": "TabBarConfigurationTest"}))
    return executable


def native_tests(temp, definitions, snapshot, domain):
    require(shutil.which("xcrun"), "macOS native tests require Xcode Command Line Tools (xcrun)")
    binary = temp / "configuration"
    subprocess.run(["xcrun", "clang", *FLAGS, *definitions, str(HARNESS),
                    "-framework", "Foundation", "-framework", "CoreFoundation",
                    "-Wl,-export_dynamic", "-o", str(binary)], check=True)
    settings = app(binary, temp / "Settings.app", "com.apple.Preferences")
    rebuilt = app(binary, temp / "RebuiltSettings.app", "com.apple.Preferences")
    consumers = [app(binary, temp / f"Consumer{name}.app", f"org.ios27.tests.consumer{name}")
                 for name in ("A", "B")]
    missing_binary = temp / "without-sandy"
    subprocess.run(["xcrun", "clang", *FLAGS, *definitions, "-DCG27TB_TEST_NO_SANDY=1", str(HARNESS),
                    "-framework", "Foundation", "-framework", "CoreFoundation",
                    "-o", str(missing_binary)], check=True)
    missing = app(missing_binary, temp / "WithoutSandy.app", "org.ios27.tests.withoutsandy")

    def run(executable, *arguments):
        subprocess.run([str(executable), *arguments], check=True, timeout=90)

    def read(state):
        for consumer in consumers:
            run(consumer, "read", str(state))
        require(snapshot.stat().st_mode & 0o777 == 0o644, "snapshot mode must be 0644")
        envelope = plistlib.loads(snapshot.read_bytes())
        require(envelope == {
            "Schema": 1,
            "TabBarEnabled": bool(state),
            "TabBarStandaloneSearchEnabled": False,
            "TabBarAdaptiveWidthEnabled": False,
            "TabBarHiddenMask": 0x0FFF,
        }, "only minimal schema may be published")
        for key in ("TabBarEnabled", "TabBarStandaloneSearchEnabled", "TabBarAdaptiveWidthEnabled"):
            require(type(envelope[key]) is bool, f"producer must encode a real plist boolean for {key}")

    try:
        run(settings, "unit")
        # Independent producer / two distinct NSBundle App identities / fresh processes.
        for state in (1, 0, 1):
            run(settings, "write", str(state))
            read(state)
        previous = snapshot.read_bytes()
        for consumer in consumers:
            run(consumer, "unauthorized")
        require(snapshot.read_bytes() == previous, "foreign publishers must not modify the snapshot")
        run(missing, "read", "1")  # no libSandy: still fail-safe, never crash or read cfprefs

        # Actual CFPreferences save + synchronize; settings and consumer are new processes.
        for state in (1, 0, 1):
            run(settings, "save", str(state))
            snapshot.unlink()
            run(consumers[0], "closed")
            run(rebuilt, "republish")
            read(state)
        run(settings, "save-invalid")
        previous = snapshot.read_bytes()
        run(rebuilt, "republish-fails")
        require(snapshot.read_bytes() == previous, "invalid saved preference must not overwrite valid snapshot")
        run(settings, "clear-pref")
        run(rebuilt, "republish")
        read(0)  # absent saved key is explicitly default NO
        snapshot.unlink()
        run(consumers[0], "poison-read")  # saved YES cannot revive missing snapshot
        run(missing, "closed")
        for corrupt in (b"not a plist", b"", b"x" * 4097,
                        plistlib.dumps({"Schema": 1, "TabBarEnabled": "YES"}),
                        plistlib.dumps({"Schema": 2, "TabBarEnabled": True})):
            snapshot.write_bytes(corrupt)
            snapshot.chmod(0o644)
            for consumer in consumers:
                run(consumer, "closed")

        # RootHide-style physical jbroot prefs, with a symlinked entry image path.
        physical = temp / "physical-jbroot"
        image_settings = app(binary, physical / "Library/PreferenceBundles/Producer.app", "com.apple.Preferences")
        saved = physical / f"var/mobile/Library/Preferences/{domain}.plist"
        saved.parent.mkdir(parents=True)
        run(settings, "save", "1")
        saved.write_bytes(plistlib.dumps({"TabBarEnabled": False}))
        run(image_settings, "republish")
        read(0)  # real image-side disk value beats contradictory cfprefsd cache
        alias = temp / "jbroot-alias"
        alias.symlink_to(physical, target_is_directory=True)
        saved.write_bytes(plistlib.dumps({"TabBarEnabled": True}))
        run(alias / image_settings.relative_to(physical), "republish")
        read(1)
        saved.write_bytes(b"malformed saved plist")
        previous = snapshot.read_bytes()
        run(image_settings, "republish-fails")
        require(snapshot.read_bytes() == previous, "malformed image-side prefs must not use stale fallback")
        saved.unlink()
        run(image_settings, "republish")
        read(1)  # image plist absent: trusted Settings-only cfprefsd fallback

        # Concurrent old/new inode readers must see only complete valid snapshots.
        run(settings, "write", "1")
        jobs = [subprocess.Popen([str(settings), "stress-write"]),
                *[subprocess.Popen([str(c), "stress-read"]) for c in consumers]]
        try:
            for job in jobs:
                require(job.wait(timeout=90) == 0, "concurrent atomic producer/consumer failed")
        finally:
            for job in jobs:
                if job.poll() is None:
                    job.kill()
                    job.wait()
        read(1)
        print("PASS native CFPreferences save/synchronize/reconstructed Settings, default OFF, "
              "ON/OFF/ON across two fresh App identities, no foreign fallback, physical jbroot, "
              "symlink entry image, unavailable libSandy, and concurrent atomic IO", flush=True)
        print("NOTE macOS Foundation processes are not an iOS sandbox/libSandy entitlement or UIKit device test", flush=True)
    finally:
        run(settings, "clear-pref")  # unique test domain only; never touch the user's live domain


def main():
    source_checks()
    with tempfile.TemporaryDirectory(prefix="cg27-tabbar-") as directory:
        temp = pathlib.Path(directory)
        snapshot = temp / "shared/iOS27Animations-tabbar.plist"
        snapshot.parent.mkdir(mode=0o755)
        domain = "org.ios27.tests.tabbar." + uuid.uuid4().hex
        definitions = ["-DCG27TB_TESTING=1", f'-DCG27TB_TEST_CONFIGURATION_PATH=@"{snapshot}"',
                       f'-DCG27TB_TEST_DOMAIN=@"{domain}"']
        if sys.platform == "darwin":
            native_tests(temp, definitions, snapshot, domain)
        else:
            syntax_checks(temp, definitions)
            print("SKIP Apple Foundation runtime/native save-read tests: requires macOS; "
                  "source/syntax checks above are NOT runtime execution", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
