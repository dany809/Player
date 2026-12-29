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

# The tap test compares the button row and lyrics card with how they were in build 5b0116c.
OLD_BODY = """    var body: some View {
        Button(action: open) {
            content
                .frame(maxWidth: .infinity, minHeight: hasWords ? 58 : 22, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .playerEdge(RoundedRectangle(cornerRadius: 22, style: .continuous), strength: 0.6)
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.translation.height < -40, abs(value.translation.width) < 60 { open() }
        })
        .loadsLyrics(for: player)
        .accessibilityLabel("Lyrics")
        .accessibilityHint("Opens the lyrics")
    }

"""
lyrics = root / "Views/Components/PlayerLyrics.swift"
text = lyrics.read_text()
strip = text[text.index("struct PlayerLyricStrip: View {"):text.index("// MARK: - Styles")]
body = strip[strip.index("    var body: some View {"):strip.index("    /// The line being sung, for VoiceOver.")]
strip = strip.replace(body, OLD_BODY).replace("struct PlayerLyricStrip", "struct OldLyricStrip")
lyrics.write_text(text.replace("// MARK: - Styles", strip + "// MARK: - Styles", 1))
edit("Views/Components/PlayerVisualStyle.swift",
     ("PlayerLyricStrip(player: player, video: currentVideo) {", "DemoStrip(player: player, video: currentVideo) {"),
     (".zIndex(1)\n            if let currentVideo", ".zIndex(DemoHarness.usesOldLayout ? 0 : 1)\n            if let currentVideo"),
     (".background { Color.clear.glassBackground(.regular, in: .capsule, fallback: .ultraThinMaterial).allowsHitTesting(false) }", ".modifier(DemoRowGlass())"))
edit("Views/Components/PlayerKaraoke.swift",
     ("var displayPadding: EdgeInsets { EdgeInsets(top: 40, leading: 0, bottom: 40, trailing: 0) }",
      "var displayPadding: EdgeInsets { let side: CGFloat = DemoHarness.usesOldLayout ? 40 : 0; return EdgeInsets(top: 40, leading: side, bottom: 40, trailing: side) }"))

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
