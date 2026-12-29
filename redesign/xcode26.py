"""Lets the app compile with Xcode 26. Run after assemble.sh, from the repository root.

Removes the few calls that need the iOS 27 SDK. They only place the player on
iPhones that fold, so other iPhones get the same app.
"""
import pathlib, re

root = pathlib.Path("Player-Yattee/Yattee")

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

feed = root / "Views/Subscriptions/SubscriptionsView.swift"  # gone since the channels were removed
text = feed.read_text() if feed.exists() else None
if text:
    text, a = re.subn(r"        guard #available\(iOS 27\.1, \*\) else \{ return \[\] \}.*?\n    \}\n", "        []\n    }\n", text, count=1, flags=re.S)
    assert a == 1
    feed.write_text(text)
print("Ready for Xcode 26.")
