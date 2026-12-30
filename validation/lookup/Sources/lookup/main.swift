import Foundation
@testable import YouTubeKit

/// Stands in for YouTube and counts what is asked of it.
final class FakeYouTube: URLProtocol {
    static let lock = NSLock()
    static var asked: [String: Int] = [:]
    static var visitors: [String] = []
    /// How YouTube behaves: refuses visitors that did not just load the watch page.
    static var refusesOldVisitors = false
    static var visitorNumber = 0

    static func reset() { lock.lock(); asked = [:]; visitors = []; lock.unlock() }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        var body = Data(), delay = 0.0
        Self.lock.lock()
        if url.path == "/watch" {
            Self.asked["page", default: 0] += 1
            Self.visitorNumber += 1
            delay = 0.5
            body = Data("""
            <html><script>ytcfg.set({"VISITOR_DATA":"visitor\(Self.visitorNumber)","INNERTUBE_CONTEXT":{"client":{"visitorData":"visitor\(Self.visitorNumber)","userAgent":"Test"}},"PLAYER_JS_URL":"/s/player/0a1b2c3d/player_ias.vflset/en_US/base.js"});</script></html>
            """.utf8)
        } else if url.path.hasPrefix("/s/player/") {
            Self.asked["code", default: 0] += 1
            delay = 0.4
            body = Data("var a={signatureTimestamp:20512};".utf8)
        } else if url.path.hasSuffix("/player") {
            Self.asked["player", default: 0] += 1
            let visitor = request.value(forHTTPHeaderField: "X-Goog-Visitor-Id") ?? ""
            Self.visitors.append(visitor)
            let sent = request.httpBody ?? request.httpBodyStream.map { stream -> Data in
                stream.open(); defer { stream.close() }
                var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: 4096); if n <= 0 { break }; data.append(buffer, count: n) }
                return data
            } ?? Data()
            let id = ((try? JSONSerialization.jsonObject(with: sent)) as? [String: Any])?["videoId"] as? String ?? "?"
            let refuses = id.hasPrefix("gone") || (Self.refusesOldVisitors && visitor != "visitor\(Self.visitorNumber)")
            delay = 0.2
            let formats = #""streamingData":{"expiresInSeconds":"21540","adaptiveFormats":[{"itag":140,"url":"https://rr1.googlevideo.com/videoplayback?itag=140&id=\#(id)","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","bitrate":130000}]},"#
            body = Data(#"{"playabilityStatus":{"status":"\#(refuses ? "LOGIN_REQUIRED" : "OK")"},\#(refuses ? "" : formats)"videoDetails":{"videoId":"\#(id)","thumbnail":{"thumbnails":[]}}}"#.utf8)
        } else {
            Self.asked["other", default: 0] += 1
        }
        Self.lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

enum Tally { static var passed = 0 }
func check(_ condition: Bool, _ label: String) {
    guard condition else { print("FAIL: \(label)  asked: \(FakeYouTube.asked)"); exit(1) }
    Tally.passed += 1
    print("PASS: \(label)")
}
/// Looks a song up and says how long it took.
func look(_ id: String) async -> (found: [YouTubeKit.Stream], seconds: Double) {
    FakeYouTube.reset()
    let start = Date()
    let found = (try? await YouTube(videoID: id, methods: [.local]).streams) ?? []
    return (found, Date().timeIntervalSince(start))
}

URLProtocol.registerClass(FakeYouTube.self)
Session.forget()
Session.relaunch()

let first = await look("song0000001")
check(first.found.map(\.itag.itag) == [140], "the first song is found")
check(FakeYouTube.asked["page"] == 1 && FakeYouTube.asked["code"] == 1, "the first song needs the page and the player code")
let second = await look("song0000002")
check(second.found.first?.url.absoluteString.contains("song0000002") == true, "the next song is found")
check(FakeYouTube.asked["page"] == nil && FakeYouTube.asked["code"] == nil && FakeYouTube.asked["player"] == 3, "the next song asks only for its streams")
check(Set(FakeYouTube.visitors) == ["visitor1"], "it is still the same visitor")
print(String(format: "      first %.2f s, next %.2f s", first.seconds, second.seconds))
check(second.seconds < first.seconds * 0.5, "the next song is found in less than half the time")

Session.relaunch()
let third = await look("song0000003")
check(third.found.count == 1 && FakeYouTube.asked["page"] == nil && FakeYouTube.asked["code"] == nil, "after a launch the first song is quick too")

FakeYouTube.refusesOldVisitors = true
FakeYouTube.visitorNumber += 1 // YouTube forgot the visitor
let fourth = await look("song0000004")
check(fourth.found.count == 1 && FakeYouTube.asked["page"] == 1, "when YouTube turns the old visitor down, the complete lookup finds the song")
let fifth = await look("song0000005")
check(fifth.found.count == 1 && FakeYouTube.asked["page"] == nil, "and the song after it is quick again")

FakeYouTube.refusesOldVisitors = false
let gone = await look("gone0000001")
check(gone.found.isEmpty, "a song that is gone is reported, not waited for")
let after = await look("song0000006")
check(after.found.count == 1 && FakeYouTube.asked["page"] == nil, "a song that is gone doesn't slow down the next one")

FakeYouTube.refusesOldVisitors = true
for n in 0..<4 {
    FakeYouTube.visitorNumber += 1
    let song = await look("song000001\(n)")
    check(song.found.count == 1, "song \(n + 1) is found while YouTube turns every old visitor down")
}
// The complete lookup asks once more, for formats with sound and picture together.
check(FakeYouTube.asked["player"] == 4, "after three misses it goes straight to the complete lookup")
print("\(Tally.passed) lookup checks passed.")
