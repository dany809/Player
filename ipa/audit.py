#!/usr/bin/env python3
"""Inspect the actual packaged iOS app before publishing."""
import pathlib, plistlib, subprocess, zipfile
ipa=pathlib.Path("Player.ipa")
with zipfile.ZipFile(ipa) as z:
    bad=z.testzip()
    assert bad is None, f"Corrupt ZIP member: {bad}"
    path="Payload/Yattee.app/Info.plist"
    info=plistlib.loads(z.read(path))
    executable=info["CFBundleExecutable"]
    assert f"Payload/Yattee.app/{executable}" in z.namelist(), "App executable missing"
    assert "audio" in info.get("UIBackgroundModes", []), "Background audio capability missing"
    assert info.get("CFBundleIdentifier"), "Bundle identity missing"
    assert info.get("CFBundleURLTypes"), "URL registration missing"
    security=info.get("NSAppTransportSecurity", {})
    assert not security.get("NSAllowsArbitraryLoads"), "Insecure connections are allowed everywhere"
    print("Bundle:",info["CFBundleIdentifier"],"version:",info.get("CFBundleShortVersionString"))
    print("IPA integrity OK; executable, URL registration, and background audio present.")
    print("Bundle contains",len(z.namelist()),"entries")
    app=pathlib.Path("Payload/Yattee.app")
    archs=subprocess.check_output(["lipo","-archs",str(app/executable)],text=True).strip()
    assert "arm64" in archs.split(), f"Expected device architecture: {archs}"
    print("Device architectures:",archs)
    # The share menu and the widgets come inside the app, with IDs that begin with its own.
    for plug in sorted((app/"PlugIns").glob("*.appex")):
        inside=plistlib.loads((plug/"Info.plist").read_bytes())
        assert inside["CFBundleIdentifier"].startswith(info["CFBundleIdentifier"]+"."), inside["CFBundleIdentifier"]
        assert inside["CFBundleShortVersionString"]==info["CFBundleShortVersionString"], f"{plug.name} has another version"
        assert (plug/inside["CFBundleExecutable"]).is_file(), f"{plug.name} has no executable"
        print("Inside:",plug.name,inside["CFBundleIdentifier"],inside["NSExtension"]["NSExtensionPointIdentifier"])
    points={plistlib.loads((plug/"Info.plist").read_bytes())["NSExtension"]["NSExtensionPointIdentifier"] for plug in (app/"PlugIns").glob("*.appex")}
    assert {"com.apple.widgetkit-extension","com.apple.share-services"}<=points, f"Missing: widgets or share menu, found {points}"
    # Nothing of the test build may be in it.
    words=subprocess.run(["strings","-a",str(app/executable)],capture_output=True,text=True,errors="replace").stdout
    for word in ("DemoHarness","PLAYER_DEMO","127.0.0.1:8123"): assert word not in words, f"{word} is in the app"
    assert (app/"Assets.car").is_file(), "Pictures and icons are missing"
    assert not [name for name in ("remote-notification","fetch") if name in info["UIBackgroundModes"]], info["UIBackgroundModes"]
    print("Background modes:",info["UIBackgroundModes"],"needs iOS",info["MinimumOSVersion"],"build",info["CFBundleVersion"])
print("Static package audit passed. Physical-device playback is not covered by this check.")
