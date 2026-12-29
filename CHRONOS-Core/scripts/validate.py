"""Validate device binaries and bundle relationships before delivering the IPA."""
import pathlib
import plistlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
watch = root / "Watch" / "CHRONOSWatch.app"

def require(condition, explanation):
    if not condition:
        raise SystemExit("ERROR: " + explanation)

def inspect(bundle, expected_platform, expected_arch):
    require(bundle.is_dir(), f"Missing app: {bundle}")
    with (bundle / "Info.plist").open("rb") as f:
        info = plistlib.load(f)
    exe = bundle / info["CFBundleExecutable"]
    require(exe.is_file(), f"Missing executable: {exe}")
    arch = subprocess.check_output(["xcrun", "lipo", "-archs", str(exe)], text=True).split()
    require(any(x in arch for x in expected_arch), f"Invalid architecture {arch}: {exe}")
    details = subprocess.check_output(["xcrun", "vtool", "-show-build", str(exe)], text=True)
    require(expected_platform in info.get("CFBundleSupportedPlatforms", []),
            f"Wrong platform (plist): {info.get('CFBundleSupportedPlatforms')}")
    require(("WATCHOS" if expected_platform == "WatchOS" else "IOS") in details.upper(),
            f"Wrong Mach-O platform: {exe}")
    require("SIMULATOR" not in details.upper(), f"Simulator binary: {exe}")
    require(not (bundle / "embedded.mobileprovision").exists(), f"Unexpected provisioning profile: {bundle}")
    print(f"{bundle.name}: {info['CFBundleIdentifier']} {arch}")
    return info

phone = inspect(root, "iPhoneOS", ["arm64"])
w = inspect(watch, "WatchOS", ["arm64_32", "arm64"])
require(phone.get("CFBundleDisplayName") == "AXIORVAN" and w.get("CFBundleDisplayName") == "AXIORVAN", "Missing AXIORVAN display name")
require(all((b / "Assets.car").is_file() or any(b.glob("AppIcon*.png")) for b in (root, watch)), "Missing compiled app icon resources")
require(w.get("WKApplication") is True, "Missing WKApplication")
require("location" in w.get("UIBackgroundModes", []), "Missing Watch background location mode")
require(w.get("WKCompanionAppBundleIdentifier") == phone["CFBundleIdentifier"], "Companion ID mismatch")
require(w["CFBundleIdentifier"] == phone["CFBundleIdentifier"] + ".watchkitapp", "Watch bundle ID mismatch")
require(w.get("CFBundleVersion") == phone.get("CFBundleVersion"), "Build version mismatch")
require(w.get("CFBundleShortVersionString") == phone.get("CFBundleShortVersionString"), "Marketing version mismatch")
widgets = watch / "PlugIns" / "CHRONOSWidgets.appex"
widget_info = inspect(widgets, "WatchOS", ["arm64_32", "arm64"])
require(widget_info["CFBundleIdentifier"] == w["CFBundleIdentifier"] + ".widgets", "Widget ID mismatch")
require(widget_info.get("NSExtension", {}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension", "Wrong widget extension type")
require(widget_info.get("CFBundleVersion") == w.get("CFBundleVersion"), "Widget build mismatch")
require(widget_info.get("CFBundleShortVersionString") == w.get("CFBundleShortVersionString"), "Widget marketing version mismatch")
require(len(list((watch / "PlugIns").glob("*.appex"))) == 1, "Unexpected additional Watch extensions")
require(any("chronos-module" in item.get("CFBundleURLSchemes", []) for item in w.get("CFBundleURLTypes", [])), "Missing Watch widget deep-link scheme")
# Both device bundles need their own compiled actions, excluding nested companions.
def check_metadata(bundle, label):
    metadata = [x for x in bundle.rglob("extract.actionsdata")
                if x.is_file() and x.stat().st_size > 0
                and "Watch" not in x.relative_to(bundle).parts
                and "PlugIns" not in x.relative_to(bundle).parts]
    require(bool(metadata), "Missing compiled " + label + " App Intents metadata")
    for item in metadata:
        print(f"{label} App Intents: {item.relative_to(bundle)} ({item.stat().st_size} bytes)")

check_metadata(root, "iPhone")
check_metadata(watch, "Watch")
print("CHRONOS Native: device IPA, WidgetKit extension, URLs and App Intents metadata validated.")
