"""Turns the patched source into the preview build. Never used for the IPA.

Adds the demo harness, points lyrics at the local stand-in, and removes the few
calls that need the iOS 27 SDK so the build also runs on Xcode 26 machines.
"""
import pathlib, re, shutil

root = pathlib.Path("Player-Yattee/Yattee")


def edit(path, *pairs):
    file = root / path
    text = file.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old[:80])
        text = text.replace(old, new)
    file.write_text(text)


shutil.copy("preview/DemoHarness.swift", root / "Views/DemoHarness.swift")
edit("ContentView.swift", (".playerAmbience(appEnvironment)", ".playerAmbience(appEnvironment)\n                    .modifier(DemoHarnessModifier(environment: appEnvironment))"))
edit("Views/Components/PlayerLyrics.swift", ('"https://lrclib.net/api/"', '"http://127.0.0.1:8123/api/"'))

# The tap test plays sound and picture from this Mac
edit("Services/Player/LocalYouTubeKit.swift", (
    "        let lookupStart = Date()\n        let source = YouTube(videoID: videoID, methods: [.local])",
    """        if let demo = DemoHarness.streams(for: videoID) {
            let now = Date()
            return demo.map { Candidate(stream: $0.stream, availableAt: now.addingTimeInterval($0.delay), expiresAt: now.addingTimeInterval(3600)) }
        }
        let lookupStart = Date()
        let source = YouTube(videoID: videoID, methods: [.local])"""))

# iOS 27 SDK only
hinge = root / "Views/Player/HingeLayoutObserver.swift"
text = hinge.read_text()
text = re.sub(r"        \} else if #available\(iOS 27\.1, \*\) \{.*?\n        \} else \{", "        } else {", text, count=1, flags=re.S)
text = re.sub(r"        if #available\(iOS 27\.1, \*\) \{.*?\n        \} else \{\n            content\n        \}", "        content", text, count=1, flags=re.S)
hinge.write_text(text)

controls = root / "Views/Player/PlayerControlsView.swift"
text = controls.read_text()
text, a = re.subn(r"        guard #available\(iOS 27\.1, \*\), safeAreaTop > 0 else \{ return false \}.*?\n    \}\n", "        false\n    }\n", text, count=1, flags=re.S)
text, b = re.subn(r"        guard #available\(iOS 27\.1, \*\) else \{ return \(0, 0\) \}.*?\n    \}\n", "        (0, 0)\n    }\n", text, count=1, flags=re.S)
assert a == b == 1
controls.write_text(text)

window = root / "Views/Player/ExpandedPlayerWindow.swift"
text = window.read_text()
text, a = re.subn(r"    @available\(iOS 27\.1, \*\)\n    override var preferredVerticalBarBehavior.*?\n    \}\n", "", text, count=1, flags=re.S)
assert a == 1
window.write_text(text)

feed = root / "Views/Subscriptions/SubscriptionsView.swift"
text = feed.read_text()
text, a = re.subn(r"        guard #available\(iOS 27\.1, \*\) else \{ return \[\] \}.*?\n    \}\n", "        []\n    }\n", text, count=1, flags=re.S)
assert a == 1
feed.write_text(text)
print("Preview build prepared.")
