#!/bin/bash
# On a Mac: compiles the icons, and draws them beside Apple's.
set -uo pipefail
out="$PWD/shots"; mkdir -p "$out"
xcodebuild -version | head -2
dev=$(xcode-select -p); ls "$dev/../Applications"
tool="$dev/../Applications/Icon Composer.app/Contents/Executables/ictool"; [ -x "$tool" ] || tool=$(find "$dev/.." -path "*Icon Composer.app*" -type f -perm +111 2>/dev/null | grep -i tool | head -1); echo "ictool: $tool"
"$tool" --help 2>&1 | head -50
for icon in Player PlayerNight PlayerPaper PlayerAmber PlayerDusk; do for look in Default Dark TintedDark; do
  "$tool" "$PWD/app/Icons/$icon.icon" --export-image --output-file "$out/appicon-$icon-$look.png" --platform iOS --rendition "$look" --width 512 --height 512 --scale 1 2>&1 | tr -d '\n'
done; done; echo
ls "$out"
mkdir -p t/Assets.xcassets t/Test.bundle/Contents/Resources; cp -R app/Yattee/Assets.xcassets/Icons t/Assets.xcassets/; echo '{"info":{"author":"xcode","version":1}}' > t/Assets.xcassets/Contents.json
xcrun actool t/Assets.xcassets app/Icons/Player.icon app/Icons/PlayerNight.icon app/Icons/PlayerPaper.icon --compile t/Test.bundle/Contents/Resources --platform macosx --minimum-deployment-target 15.0 --include-all-app-icons --app-icon Player --alternate-app-icon PlayerNight --alternate-app-icon PlayerPaper --output-partial-info-plist t/p.plist --errors --warnings --notices --output-format human-readable-text 2>&1 | tail -30
cat > t/Test.bundle/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>x.icons</string></dict></plist>
P
cat > t/draw.swift <<'S'
import AppKit
let bundle = Bundle(path: "t/Test.bundle")!
let pairs = CommandLine.arguments.dropFirst().map { $0.split(separator: "=").map(String.init) }
let cell = CGSize(width: 300, height: 170), columns = 5
let rows = (pairs.count + columns - 1) / columns
let image = NSImage(size: CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows)))
image.lockFocus()
NSColor(white: 0.12, alpha: 1).setFill(); CGRect(origin: .zero, size: image.size).fill()
for (i, pair) in pairs.enumerated() {
    let x = CGFloat(i % columns) * cell.width, y = image.size.height - CGFloat(i / columns + 1) * cell.height
    let config = NSImage.SymbolConfiguration(pointSize: 72, weight: .medium, scale: .medium).applying(.init(paletteColors: [.white]))
    let own = bundle.image(forResource: "icon." + pair[0])?.withSymbolConfiguration(config)
    let apple = NSImage(systemSymbolName: pair[1], accessibilityDescription: nil)?.withSymbolConfiguration(config)
    print(pair[0], own.map { "\($0.size) \($0.alignmentRect)" } ?? "MISSING", "|", pair[1], apple.map { "\($0.size) \($0.alignmentRect)" } ?? "MISSING")
    for (k, picture) in [own, apple].enumerated() {
        guard let picture else { continue }
        picture.draw(at: CGPoint(x: x + 20 + CGFloat(k) * 140, y: y + (cell.height - picture.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
    }
}
image.unlockFocus()
let data = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: "shots/icons-beside.png"))
S
swift t/draw.swift $(cat icons-pairs.txt) 2>&1 | tail -60
cp "$out"/appicon-*-Default.png keep/ 2>/dev/null
for f in "$out"/*.png; do sips -s format jpeg -s formatOptions 85 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"; done; ls "$out"
