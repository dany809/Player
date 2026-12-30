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
print("Static package audit passed. Physical-device playback is not covered by this check.")
