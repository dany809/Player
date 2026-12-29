import Foundation

@main
struct LyricsTests {
    static func main() {
        let track = LyricIdentity(title: "Mira Vale – Afterlight (Official Music Video) [4K]",
                                  artist: "Mira Vale - Topic", duration: 210)!
        precondition(track.title == "Afterlight" && track.artist == "Mira Vale")
        precondition(LyricIdentity(title: "  ", artist: "Unknown", duration: 3) == nil)
        precondition(LyricIdentity(title: "Afterlight", artist: "Mira Vale", duration: .nan) == nil)
        precondition(LyricIdentity(title: "A+B", artist: "C & D", duration: 25)!.endpoint!.absoluteString.contains("%2B"))
        func row(_ title: String = "Afterlight", _ artist: String = "Mira Vale", _ duration: Double = 210,
                 _ lyrics: String? = "[offset:100]\r\n[00:04.10][00:08.1]alpha\r\n[00:06.100]beta\r\n[00:12.00]", _ plain: String? = nil, _ instrumental: Bool = false) -> LyricRecord {
            LyricRecord(trackName: title, artistName: artist, duration: duration, instrumental: instrumental,
                        plainLyrics: plain, syncedLyrics: lyrics)
        }
        let document = track.select([row(), row()])!
        precondition(document.lines.count == 3 && document.active(at: 3) == nil)
        precondition(document.active(at: 4.001) == 0 && document.active(at: 6.01) == 1)
        precondition(document.active(at: 8.1) == 2 && document.active(at: 5) == 0)
        precondition(document.active(at: .nan) == nil)
        precondition(track.select([row("Afterlight (Live)")]) == nil)
        precondition(track.select([row("Afterlight", "Somebody else")]) == nil)
        precondition(track.select([row("Afterlight", "Mira Vale", 212.01)]) == nil)
        precondition(track.select([row("Afterlight", "Mira Vale", 210, nil, nil, true)]) == nil)
        precondition(track.select([row(), row("Afterlight", "Mira Vale", 210, nil, "different")]) == nil)
        precondition(track.select([row("Afterlight", "Mira Vale", 210, "[99:50]invalid", "plain")])?.text == "plain")
        precondition(track.select([row("Afterlight", "Mira Vale", 210, "[03:45]late", nil)]) == nil)
        precondition(LyricIdentity(title:"Afterlight [Remix]", artist:"MiraValeVEVO",duration:210)!.select([row()]) == nil)
        let other = row("Afterlight", "Mira Vale", 210, "[00:05]alpha\n[00:06]beta\n[00:09]alpha")
        precondition(track.select([row(),other])?.lines.isEmpty == true)
        print("Lyrics identity, ambiguity, timing, fallback and seek tests passed.")
    }
}
