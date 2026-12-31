"""Turns the source into the preview build. Never used for the IPA.

Adds the demo harness, points lyrics at the local stand-in, and removes the few
calls that need the iOS 27 SDK, so that the build also runs on Xcode 26.
"""
import pathlib, plistlib, runpy, shutil

root = pathlib.Path("app/Yattee")


def edit(path, *pairs):
    file = root / path
    text = file.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old[:80])
        text = text.replace(old, new)
    file.write_text(text)


shutil.copy("preview/DemoHarness.swift", root / "Views/DemoHarness.swift")
edit("ContentView.swift", (".playerAmbience(appEnvironment)", ".playerAmbience(appEnvironment)\n                    .modifier(DemoHarnessModifier(environment: appEnvironment))"))
edit("Views/Components/PlayerLyrics.swift", ('"https://lrclib.net/api/"', '"http://127.0.0.1:8123/api/"'), ('"https://clashgram.org/v1/"', '"http://127.0.0.1:8123/v1/"'))

# A test can damage the library before the app opens it
edit("AppDelegate.swift", ("        DataManager.didFinishLaunching = true\n", "        DemoHarness.beforeLibrary()\n        DataManager.didFinishLaunching = true\n"))

# The made-up songs have covers of their own on this Mac
edit("Views/Components/VideoThumbnailView.swift", ('["ytimg.com", "googleusercontent.com", "ggpht.com"]', '["ytimg.com", "googleusercontent.com", "ggpht.com", "127.0.0.1"]'))

# The tap test plays sound and picture from this Mac
edit("Services/Player/LocalYouTubeKit.swift", (
    "        let lookupStart = Date()\n        let source = YouTube(videoID: videoID, methods: [.local])",
    """        if let demo = try await DemoHarness.streams(for: videoID) {
            let now = Date()
            return demo.map { Candidate(stream: $0.stream, availableAt: now.addingTimeInterval($0.delay), expiresAt: now.addingTimeInterval(3600)) }
        }
        let lookupStart = Date()
        let source = YouTube(videoID: videoID, methods: [.local])"""))

# A test can ask what mpv itself is doing, for each of two songs that cross
edit("Services/Player/MPV/MPVClient.swift", ("    /// Internal property setter (must be called on mpvQueue).\n", """    func demoTrack() -> String {
        mpvQueue.sync {
            guard let mpv, !isDestroyed, let text = mpv_get_property_string(mpv, "vid") else { return "no" }
            defer { mpv_free(text) }
            return String(cString: text)
        }
    }

    func demoPath() -> String {
        mpvQueue.sync {
            guard let mpv, !isDestroyed, let text = mpv_get_property_string(mpv, "path") else { return "" }
            defer { mpv_free(text) }
            return String(cString: text)
        }
    }

    func demoSound() -> [String: String] {
        mpvQueue.sync {
            guard let mpv, !isDestroyed else { return [:] }
            var found: [String: String] = [:]
            for name in ["time-pos", "duration", "pause", "core-idle", "eof-reached", "ao-volume", "ao-mute", "volume", "current-ao", "af", "vid", "avsync", "mc", "autosync", "audio-pts", "frame-drop-count", "container-fps"] {
                if let text = mpv_get_property_string(mpv, name) { found[name] = String(cString: text); mpv_free(text) }
            }
            return found
        }
    }

    /// Internal property setter (must be called on mpvQueue).
"""))
edit("Services/Player/MPVBackend.swift", ("    // MARK: - Sound\n", """    var demoHasPicture: Bool { mpvClient?.demoTrack() ?? "no" != "no" }
    var demoPath: String { mpvClient?.demoPath() ?? "" }
    var demoFrameAge: Double { mpvClient.map { (ContinuousClock.now - $0.lastFrame) / .seconds(1) } ?? 0 }

    func demoSound() -> [String: Any] {
        var found: [String: Any] = mpvClient?.demoSound() ?? [:]
        for (name, value) in ["time": currentTime, "left": timeLeft.isFinite ? timeLeft : -1, "level": Double(fadeLevel)] as [String: Double] { found[name] = value }
        found["plays"] = isPlaying
        return found
    }

    // MARK: - Sound
"""))

# YouTube Music is a made-up one on this Mac, and so are its pictures
edit("Services/API/PlayerMusicCatalog.swift", ('"https://music.youtube.com/youtubei/v1/', '"http://127.0.0.1:8123/youtubei/v1/'))
edit("Services/API/PlayerMusicSong+Video.swift",
     ('.url.host()?.hasSuffix("ytimg.com") == true', '.url.path().hasPrefix("/vi/") == true'),
     ('.url.host()?.hasSuffix("googleusercontent.com") == true', '.url.path().hasPrefix("/cover") == true'),
     ('"https://i.ytimg.com/vi/', '"http://127.0.0.1:8123/vi/'))

# A test can take the connection away and give it back
edit("Services/Navigation/ConnectivityMonitor.swift",
     ("self?.isOnline = path.status == .satisfied\n", "self?.isOnline = path.status == .satisfied && !DemoHarness.isCutOff\n"),
     ("if wasOffline, path.status == .satisfied {", "if wasOffline, self?.isOnline == true {"),
     ("    /// Stop monitoring network connectivity.\n", """    @MainActor func pretend(online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        if online { NotificationCenter.default.post(name: .connectivityDidReturn, object: nil) }
    }

    /// Stop monitoring network connectivity.
"""))

# The search with a key asks this Mac too
catalog = root / "Services/API/PlayerDirectCatalog.swift"
text = catalog.read_text()
assert text.count('"https://www.googleapis.com/youtube/v3/') == 1 and 'credentials.value(forKey: "api-key")' in text
catalog.write_text(text.replace('"https://www.googleapis.com/youtube/v3/', '"http://127.0.0.1:8123/youtube/v3/')
                   .replace('credentials.value(forKey: "api-key")', "DemoHarness.searchKey"))

# The widgets, on a page of the app, so that they can be photographed
widgets = pathlib.Path("app/PlayerWidgets/PlayerWidgets.swift").read_text()
for old, new, count in (("@main\n", "", 1), (".containerBackground(for: .widget) {", ".demoWidgetBackground {", 3), ("@Environment(\\.widgetFamily)", "@Environment(\\.demoWidgetFamily)", 3)):
    assert widgets.count(old) == count, (old, widgets.count(old))
    widgets = widgets.replace(old, new)
(root / "Views/DemoWidgets.swift").write_text(widgets)

# This Mac answers without a certificate, which the real app never accepts
info = root / "Info.plist"
plist = plistlib.loads(info.read_bytes())
plist["NSAppTransportSecurity"] = {"NSAllowsArbitraryLoads": True}
info.write_bytes(plistlib.dumps(plist))

runpy.run_path("ipa/xcode26.py")
print("Preview build prepared.")
