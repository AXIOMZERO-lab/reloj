import pathlib, plistlib, subprocess, sys
phone = pathlib.Path(sys.argv[1])
watch = phone / "Watch" / "MORPHWatch.app"
def verify(bundle, platform, arches):
    assert bundle.is_dir(), bundle
    with (bundle / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    exe = bundle / info["CFBundleExecutable"]
    assert exe.is_file(), exe
    arch = subprocess.check_output(["xcrun", "lipo", "-archs", str(exe)], text=True).split()
    assert set(arch) & set(arches), arch
    assert platform in info["CFBundleSupportedPlatforms"], info
    build = subprocess.check_output(["xcrun", "vtool", "-show-build", str(exe)], text=True)
    assert "SIMULATOR" not in build.upper(), build
    assert not (bundle / "embedded.mobileprovision").exists()
    print(bundle.name, info["CFBundleIdentifier"], arch)
    return info
p = verify(phone, "iPhoneOS", ["arm64"])
w = verify(watch, "WatchOS", ["arm64_32", "arm64"])
assert p["CFBundleIdentifier"] == "com.chronos.morph"
assert w["CFBundleIdentifier"] == p["CFBundleIdentifier"] + ".watchkitapp"
assert w["WKCompanionAppBundleIdentifier"] == p["CFBundleIdentifier"]
assert w["WKApplication"] is True
assert w["WKSupportsAlwaysOnDisplay"] is True
assert not (watch / "PlugIns").exists()
assert w["CFBundleVersion"] == p["CFBundleVersion"]
assert w["CFBundleShortVersionString"] == p["CFBundleShortVersionString"]
print("MORPH IPA validated")
