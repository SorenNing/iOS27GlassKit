#!/usr/bin/env python3
"""Build LiquidAlert dual-architecture iOS tweak packages (arm64 rootless + arm64e RootHide)."""

import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess

from mkdeb import build_deb

PACKAGE_ID = "com.ning.liquidalert"
PACKAGE_NAME = "LiquidAlert"
VERSION = "0.2.23"
MIN_IOS = "15.0"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def run(cmd, cwd=None):
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, cwd=cwd, check=True)


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fp:
        for chunk in iter(lambda: fp.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def read_macho_cpusubtype(path: str) -> int:
    with open(path, "rb") as fp:
        hdr = fp.read(16)
    magic, cputype, cpusubtype = struct.unpack("<III", hdr[:12])
    if magic != 0xFEEDFACF:
        raise RuntimeError(f"Expected 64-bit Mach-O in {path}, got magic {hex(magic)}")
    if cputype != 0x0100000C:
        raise RuntimeError(f"Expected ARM64 cputype in {path}, got {hex(cputype)}")
    return cpusubtype


def build_variant(arch: str, dist_dir: str) -> dict:
    assert arch in ("arm64", "arm64e"), f"Unsupported arch: {arch}"
    is_roothide = (arch == "arm64e")
    deb_arch = "iphoneos-arm64e" if is_roothide else "iphoneos-arm64"
    prefix = "" if is_roothide else "var/jb"

    work = os.path.join(dist_dir, f"_work_{arch}")
    stage = os.path.join(work, "stage")
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(stage, exist_ok=True)

    sdk_path = subprocess.check_output(
        ["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True
    ).strip()

    dylib_out = os.path.join(work, "LiquidAlert.dylib")
    prefs_out = os.path.join(work, "LiquidAlertPrefs")

    common_flags = [
        "xcrun", "-sdk", "iphoneos", "clang",
        "-arch", arch,
        "-isysroot", sdk_path,
        f"-miphoneos-version-min={MIN_IOS}",
        "-fobjc-arc",
        "-O2",
        "-Wall", "-Wextra", "-Werror",
    ]

    # 1. Compile main tweak dylib
    tweak_sources = [
        os.path.join(ROOT, "Sources", "LiquidAlertRuntime.m"),
        os.path.join(ROOT, "Sources", "LiquidAlertGlassView.m"),
        os.path.join(ROOT, "Sources", "Tweak.m"),
    ]
    run(common_flags + [
        "-dynamiclib",
        "-install_name", "@rpath/LiquidAlert.dylib",
        "-framework", "Foundation",
        "-framework", "UIKit",
        "-framework", "QuartzCore",
        "-framework", "CoreGraphics",
        "-o", dylib_out,
    ] + tweak_sources)

    # 2. Compile PreferenceLoader bundle binary
    prefs_sources = [
        os.path.join(ROOT, "Sources", "LiquidAlertRuntime.m"),
        os.path.join(ROOT, "Prefs", "LiquidAlertPrefsController.m"),
    ]
    stub_fw_dir = os.path.join(ROOT, "Prefs", "Stubs")
    run(common_flags + [
        "-bundle",
        f"-F{stub_fw_dir}",
        "-framework", "Foundation",
        "-framework", "UIKit",
        "-framework", "CoreGraphics",  # CGRectZero in the diagnostic report view.
        "-framework", "Preferences",
        "-o", prefs_out,
    ] + prefs_sources)

    # 3. Ad-hoc sign & strict verify
    for bin_path in (dylib_out, prefs_out):
        run(["codesign", "--force", "--sign", "-", "--timestamp=none", bin_path])
        run(["codesign", "--verify", "--strict", "--verbose=2", bin_path])

    # 4. Assert exact Mach-O cpusubtype
    expected_sub = 0x80000002 if is_roothide else 0x0
    sub_dylib = read_macho_cpusubtype(dylib_out)
    sub_prefs = read_macho_cpusubtype(prefs_out)
    if sub_dylib != expected_sub or sub_prefs != expected_sub:
        raise RuntimeError(
            f"{arch} cpusubtype mismatch: dylib={hex(sub_dylib)}, prefs={hex(sub_prefs)}, expected={hex(expected_sub)}"
        )

    # 5. Stage package tree
    def sjoin(*parts):
        return os.path.join(stage, prefix, *parts) if prefix else os.path.join(stage, *parts)

    dyn_dir = sjoin("Library", "MobileSubstrate", "DynamicLibraries")
    prefs_bundle_dir = sjoin("Library", "PreferenceBundles", "LiquidAlertPrefs.bundle")
    prefs_loader_dir = sjoin("Library", "PreferenceLoader", "Preferences")
    sandy_dir = sjoin("Library", "libSandySupport", "Profiles")
    doc_dir = sjoin("usr", "share", "doc", PACKAGE_ID)
    debian_dir = os.path.join(stage, "DEBIAN")

    for d in (dyn_dir, prefs_bundle_dir, prefs_loader_dir, sandy_dir, doc_dir, debian_dir):
        os.makedirs(d, exist_ok=True)

    shutil.copy2(dylib_out, os.path.join(dyn_dir, "LiquidAlert.dylib"))
    shutil.copy2(
        os.path.join(ROOT, "Packaging", "LiquidAlert.plist"),
        os.path.join(dyn_dir, "LiquidAlert.plist"),
    )
    for filename in ("LICENSE-GlassDialog", "LICENSE-GlassPlatter", "NOTICE-GlassPlatter"):
        shutil.copy2(os.path.join(ROOT, filename), os.path.join(doc_dir, filename))

    shutil.copy2(prefs_out, os.path.join(prefs_bundle_dir, "LiquidAlertPrefs"))
    shutil.copy2(
        os.path.join(ROOT, "Prefs", "Resources", "Info.plist"),
        os.path.join(prefs_bundle_dir, "Info.plist"),
    )
    shutil.copy2(
        os.path.join(ROOT, "Prefs", "Resources", "Root.plist"),
        os.path.join(prefs_bundle_dir, "Root.plist"),
    )
    shutil.copy2(
        os.path.join(ROOT, "Prefs", "entry.plist"),
        os.path.join(prefs_loader_dir, "LiquidAlert.plist"),
    )

    sandy_src = os.path.join(
        ROOT, "Packaging",
        "libSandy_roothide.plist" if is_roothide else "libSandy_rootless.plist",
    )
    shutil.copy2(sandy_src, os.path.join(sandy_dir, "LiquidAlert_ReadConfig.plist"))

    os.chmod(os.path.join(dyn_dir, "LiquidAlert.dylib"), 0o755)
    os.chmod(os.path.join(prefs_bundle_dir, "LiquidAlertPrefs"), 0o755)

    # 6. Write DEBIAN/control
    control = (
        f"Package: {PACKAGE_ID}\n"
        f"Name: {PACKAGE_NAME}\n"
        f"Version: {VERSION}\n"
        f"Architecture: {deb_arch}\n"
        "Description: iOS 系统居中弹窗液态玻璃样式（实时模糊）\n"
        "Maintainer: Ning\n"
        "Author: Ning\n"
        f"Section: Tweaks\n"
        f"Depends: firmware (>= {MIN_IOS}), mobilesubstrate, preferenceloader\n"
    )
    with open(os.path.join(debian_dir, "control"), "w", encoding="utf-8") as fp:
        fp.write(control)

    deb_name = f"{PACKAGE_ID}_{VERSION}_{deb_arch}.deb"
    deb_path = os.path.join(dist_dir, deb_name)
    build_deb(stage, deb_path)

    return {
        "arch": arch,
        "deb_arch": deb_arch,
        "deb_name": deb_name,
        "size": os.path.getsize(deb_path),
        "sha256": sha256_file(deb_path),
        "dylib_cpusubtype": hex(sub_dylib),
        "prefs_cpusubtype": hex(sub_prefs),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--arch", choices=["arm64", "arm64e", "all"], default="all")
    parser.add_argument("--out", default=os.path.join(ROOT, "dist"))
    args = parser.parse_args()

    os.makedirs(args.out, exist_ok=True)

    arches = ["arm64", "arm64e"] if args.arch == "all" else [args.arch]
    results = []
    for a in arches:
        results.append(build_variant(a, args.out))

    # Write SHA256SUMS and verification report
    sums_lines = [f"{r['sha256']}  {r['deb_name']}" for r in results]
    with open(os.path.join(args.out, "SHA256SUMS"), "w", encoding="utf-8") as fp:
        fp.write("\n".join(sums_lines) + "\n")

    report = {
        "package": PACKAGE_ID,
        "version": VERSION,
        "passed": True,
        "artifacts": results,
    }
    with open(os.path.join(args.out, "verify-report.json"), "w", encoding="utf-8") as fp:
        json.dump(report, fp, indent=2, ensure_ascii=False)

    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
