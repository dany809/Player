# A tiny music app, signed in different ways: does a tap on its song in the island and on the lock screen open it?
turn_on
probe="$base/probe"; rm -rf "$probe"; mkdir -p "$probe/Tests"
cat > "$probe/Probe.swift" <<'SWIFT'
import SwiftUI
import AVFoundation
import MediaPlayer
import Darwin

let settings = ProcessInfo.processInfo.environment

func report(_ text: String) {
    let path = settings["PROBE_REPORT"] ?? NSTemporaryDirectory() + "probe.txt"
    let line = Data((text + "\n").utf8)
    if let file = FileHandle(forWritingAtPath: path) { file.seekToEndOfFile(); file.write(line); try? file.close() }
    else { try? line.write(to: URL(fileURLWithPath: path)) }
}

func symbol<T>(_ name: String, _ type: T.Type) -> T? {
    dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
    guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
    return unsafeBitCast(found, to: type)
}

func ownAppID() -> String {
    guard let me = symbol("SecTaskCreateFromSelf", (@convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?).self)?(nil)?.takeRetainedValue(),
          let ask = symbol("SecTaskCopyValueForEntitlement", (@convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?).self),
          let value = ask(me, "application-identifier" as CFString, nil)?.takeRetainedValue() else { return "none" }
    return "\(value)"
}

func setParent(_ id: String) {
    guard let origin = symbol("MRMediaRemoteGetLocalOrigin", (@convention(c) () -> Unmanaged<CFTypeRef>?).self)?(),
          let set = symbol("MRMediaRemoteSetParentApplication", (@convention(c) (CFTypeRef, CFString) -> Void).self) else { return report("no such call") }
    set(origin.takeUnretainedValue(), id as CFString)
    report("parent set to \(id)")
}

@MainActor final class Sound {
    static let shared = Sound()
    var player: AVAudioPlayer?

    func start() {
        let rate = 22050, count = rate * 20
        var wav = Data("RIFF".utf8)
        func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        func put(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        put(UInt32(36 + count * 2)); wav.append(Data("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16)); wav.append(Data("data".utf8)); put(UInt32(count * 2))
        for index in 0..<count { put(UInt16(bitPattern: Int16(3000 * sin(Double(index) * 440 * 2 * .pi / Double(rate))))) }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(data: wav)
            player?.numberOfLoops = -1
            report("plays \(player?.play() ?? false)")
        } catch { report("no sound: \(error)") }
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand, center.previousTrackCommand] {
            command.addTarget { _ in .success }
        }
        tell()
        report("bundle \(Bundle.main.bundleIdentifier ?? "?") app-id \(ownAppID())")
        if let id = settings["PROBE_PARENT"], !id.isEmpty { setParent(id) }
    }

    func tell() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Probe Song", MPMediaItemPropertyArtist: "Probe Artist", MPMediaItemPropertyPlaybackDuration: 1800.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: 5.0, MPNowPlayingInfoPropertyPlaybackRate: 1.0
        ]
        MPNowPlayingInfoCenter.default().playbackState = .playing
    }
}

@main struct ProbeApp: App {
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ZStack { Color.green.ignoresSafeArea(); Text("Probe is open").font(.largeTitle) }.onAppear { Sound.shared.start() }
        }
        .onChange(of: phase) { report("phase \(phase)") }
    }
}
SWIFT
cat > "$probe/Tests/ProbeTests.swift" <<'SWIFT'
import XCTest

@MainActor final class ProbeTests: XCTestCase {
    let environment = ProcessInfo.processInfo.environment
    var folder: URL { URL(fileURLWithPath: environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()).appendingPathComponent("Library/Caches/player-taps") }
    var name_: String { environment["CASE"] ?? "case" }
    func rest(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    func picture(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name_ + "-" + name + ".png")) }
    func note(_ text: String) {
        let file = folder.appendingPathComponent("notes.txt"), old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + "[\(name_)] " + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    func lockButton() { XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")) }

    func testTheSongOpensItsApp() {
        let app = XCUIApplication(bundleIdentifier: "stream.yattee.probe")
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchEnvironment = ["PROBE_REPORT": folder.appendingPathComponent("probe-\(name_).txt").path, "PROBE_PARENT": environment["PARENT"] ?? ""]
        app.launch(); rest(3)
        XCUIDevice.shared.press(.home); rest(3)
        picture("1-home")
        let top = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 29))
        top.tap(); rest(3)
        note("after a tap on the island: \(app.state == .runningForeground ? "OPEN" : "not open (\(app.state.rawValue))")")
        picture("2-island")
        XCUIDevice.shared.press(.home); rest(2)
        for turn in 1...2 {
            lockButton(); rest(2); lockButton(); rest(2.5)
            picture("3-lock\(turn)")
            let song = board.staticTexts["Probe Song"].firstMatch
            note("lock \(turn): the song is \(song.exists ? "there" : "missing")")
            if turn == 2 || song.exists {
                try? board.debugDescription.write(to: folder.appendingPathComponent("tree-\(name_).txt"), atomically: true, encoding: .utf8)
                if song.exists { song.tap() }
                rest(4)
                note("after a tap on the lock screen: \(app.state == .runningForeground ? "OPEN" : "not open (\(app.state.rawValue))")")
                picture("4-lock-after")
                break
            }
        }
        XCUIDevice.shared.press(.home)
    }
}
SWIFT
cp -R "$fresh/preview/taps/Taps.xcodeproj" "$probe/"

make() { # name, app id
  rm -rf "$probe/Probe.app"; mkdir -p "$probe/Probe.app"
  cat > "$probe/ent.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>application-identifier</key><string>$2</string><key>com.apple.developer.team-identifier</key><string>ABCDE12345</string><key>get-task-allow</key><true/></dict></plist>
P
  xcrun derq query -f xml -i "$probe/ent.plist" -o "$probe/ent.der" --raw 2>/dev/null
  local der=(); [ -s "$probe/ent.der" ] && der=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __ents_der -Xlinker "$probe/ent.der")
  xcrun -sdk iphonesimulator swiftc -O -target "$(uname -m)-apple-ios18.0-simulator" -parse-as-library "$probe/Probe.swift" -o "$probe/Probe.app/Probe" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$probe/ent.plist" ${der[@]+"${der[@]}"} 2>&1 | grep -E "error" | head
  cat > "$probe/Probe.app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>stream.yattee.probe</string><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleName</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1</string><key>CFBundleVersion</key><string>1</string><key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array><key>UIDeviceFamily</key><array><integer>1</integer></array><key>LSRequiresIPhoneOS</key><true/><key>UILaunchScreen</key><dict/>
<key>UIBackgroundModes</key><array><string>audio</string></array></dict></plist>
P
  codesign -f -s - --identifier stream.yattee.probe "$probe/Probe.app" 2>&1 | grep -v replacing
  xcrun simctl uninstall "$udid" stream.yattee.probe 2>/dev/null; limit 120 xcrun simctl install "$udid" "$probe/Probe.app" || say "could not install $1"
}
folder="$HOME/Library/Caches/player-taps"; rm -rf "$folder"; mkdir -p "$folder"
run() { # name, app id, parent
  say "== $1: signed as $2, parent '$3'"
  make "$1" "$2"
  since=$(date "+%Y-%m-%d %H:%M:%S")
  ( cd "$probe" && TEST_RUNNER_CASE="$1" TEST_RUNNER_PARENT="$3" limit 600 xcodebuild test -project Taps.xcodeproj -scheme Taps -destination "id=$udid" -only-testing:TapTests/ProbeTests -derivedDataPath "$base/probe-build" ) > "$base/probe-$1.log" 2>&1
  say "test: $?"; grep -aE "error:|TEST (SUCC|FAIL)" "$base/probe-$1.log" | head -5
  cat "$folder/probe-$1.txt"; grep "\[$1\]" "$folder/notes.txt"
  limit 90 xcrun simctl spawn "$udid" log show --start "$since" --info --debug --style compact --predicate 'process == "mediaremoted" AND (eventMessage CONTAINS "yattee.probe" OR eventMessage CONTAINS "ParentApp" OR eventMessage CONTAINS "teamIDIsValid" OR eventMessage CONTAINS "ABCDE12345")' 2>/dev/null | cut -c1-420 | awk '!seen[substr($0,30)]++' | head -40 > "$out/daemon-$1.txt"
  for file in "$folder/$1"-*.png; do [ -f "$file" ] && sips --resampleWidth 400 -s format jpeg -s formatOptions 65 "$file" --out "$out/$(basename "${file%.png}").jpg" >/dev/null; done
  cp "$folder"/tree-$1.txt "$out/" 2>/dev/null; bring
}
run match "ABCDE12345.stream.yattee.probe" ""
run star "ABCDE12345.*" ""
run starfixed "ABCDE12345.*" "stream.yattee.probe"
say "now the app itself"
compile demo
app="$(app_of demo)"
LC_ALL=C perl -pi -e 's/78Z5H3M6RJ\.stream\.yattee\.app/78Z5H3M6RJ.com.somebody.else/g' "$app/Yattee"
codesign -f -s - --preserve-metadata=identifier,flags "$app" 2>&1 | tail -1
taps "ScreenTests/testTheIslandOpensTheApp ScreenTests/testCrossfade ScreenTests/testSongsEndWhole"
say "all done"
