import Foundation

@main
struct LyricsTests {
    static func main() {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fatalError("FAIL: " + label) }
            passed += 1
            print("PASS: " + label)
        }
        func record(_ song: String, _ artist: String, _ length: Double, synced: String? = nil, plain: String? = nil, instrumental: Bool = false) -> PlayerLyricsRecord {
            PlayerLyricsRecord(trackName: song, artistName: artist, duration: length, instrumental: instrumental, plainLyrics: plain, syncedLyrics: synced)
        }
        typealias M = PlayerLyricsMatcher
        let timed = "[00:01.00] one\n[00:03.50] two\n[00:10.00]\n[00:20.00] three"

        // Titles
        check(M.cleanTitle("Paper Moon (Official Video) [4K]") == "Paper Moon", "upload noise is removed")
        check(M.cleanTitle("Paper Moon | Official Lyric Video") == "Paper Moon", "noise after a bar is removed")
        check(M.cleanTitle("Paper Moon Official Music Video") == "Paper Moon", "unbracketed noise is removed")
        check(M.cleanTitle("Video Killed It") == "Video Killed It", "a song title that starts with a noise word survives")
        check(M.cleanTitle("Audio") == "Audio", "a title that is only a noise word survives")
        check(M.cleanTitle("Paper Moon (Live at the Dome)") == "Paper Moon (Live at the Dome)", "a live label is kept")
        check(M.cleanTitle("נועה - ירח (הקליפ הרשמי)") == "נועה - ירח", "Hebrew upload noise is removed")
        check(M.cleanChannel("Nova Lane - Topic") == "Nova Lane", "topic channels give the artist")
        check(M.cleanChannel("NovaLaneVEVO") == "NovaLane", "VEVO channels give the artist")
        check(M.displayTitle(title: "Nova Lane - Paper Moon (Audio)", channel: "Nova Lane") == "Paper Moon", "the artist is not shown twice")
        check(M.displayTitle(title: "Nova Lane - Paper Moon", channel: "Some Label") == "Nova Lane - Paper Moon", "the artist stays when the channel is not the artist")

        // Names
        check(M.names(title: "Nova Lane - Paper Moon", channel: "Some Label").first == PlayerSongName(song: "Paper Moon", artist: "Nova Lane"), "artist comes before the dash")
        check(M.names(title: "Paper Moon - Nova Lane", channel: "Nova Lane").first == PlayerSongName(song: "Paper Moon", artist: "Nova Lane"), "the channel settles a swapped title")
        check(M.names(title: "Paper Moon", channel: "Nova Lane - Topic").first == PlayerSongName(song: "Paper Moon", artist: "Nova Lane"), "a plain title uses the channel")
        check(M.names(title: "NOVA 'Paper Moon' M/V", channel: "Label").first == PlayerSongName(song: "Paper Moon", artist: "NOVA"), "a quoted title is read")
        check(M.names(title: "Nova Lane - Paper Moon ft. Rue", channel: "x").first == PlayerSongName(song: "Paper Moon", artist: "Nova Lane"), "features are dropped")

        // Matching
        let name = [PlayerSongName(song: "Paper Moon", artist: "Nova Lane")]
        check(M.best(in: [record("Paper Moon", "Nova Lane", 201, synced: timed, plain: "p")], for: name, duration: 200) == .synced(M.parse(timed)), "equal lengths give timed lyrics")
        check(M.best(in: [record("Paper Moon", "Nova Lane", 230, synced: timed, plain: "p")], for: name, duration: 200) == .plain("p"), "different lengths give untimed lyrics")
        check(M.best(in: [record("Paper Moon", "Nova Lane", 230, synced: timed)], for: name, duration: 200) == .plain("one\ntwo\n♪\nthree"), "timed text is shown untimed when lengths differ")
        check(M.best(in: [record("Paper Moon", "Someone Else", 200, synced: timed)], for: name, duration: 200) == nil, "another artist is rejected")
        check(M.best(in: [record("Paper Moons", "Nova Lane", 200, synced: timed)], for: name, duration: 200) == nil, "another song is rejected")
        check(M.best(in: [record("Paper Moon", "Nova Lane & Rue", 200, synced: timed)], for: name, duration: 200) != nil, "a shared credit matches")
        check(M.best(in: [record("Paper Moon - Remastered 2011", "Nova Lane", 200, synced: timed)], for: name, duration: 200) != nil, "a remaster matches")
        check(M.best(in: [record("Paper Moon", "Nova Lane", 201.5, synced: timed, plain: "p")], for: name, duration: 200, isVariant: true) == .plain("p"), "live and remix versions stay untimed")
        check(M.best(in: [record("Paper Moon", "Nova Lane", 200, instrumental: true)], for: name, duration: 200) == .instrumental, "instrumentals are labelled")
        check(M.best(in: [record("Paper Moon", "Nova Lane", 200, synced: timed, plain: "p")], for: name, duration: 0) == .plain("p"), "an unknown length is never timed")
        check(M.best(in: [], for: name, duration: 200) == nil, "no records gives nothing")
        check(!M.sharesArtist("Eve", "Steve"), "an artist inside another name does not match")
        check(M.sharesArtist("The Lanterns", "Lanterns"), "a leading The is ignored")

        // Timed lines
        let lines = M.parse(timed)
        check(lines.map(\.text) == ["one", "two", "♪", "three"], "a long pause is kept")
        check(M.parse("[00:01.00] a\n[00:02.00]\n[00:03.00] b").map(\.text) == ["a", "b"], "a short pause is dropped")
        check(M.parse("[00:01.00][00:09.00] hook\n[00:05.00] verse").map(\.text) == ["hook", "verse", "hook"], "repeated times are expanded in order")
        check(M.parse("[ar: Nova]\nno time here").isEmpty, "untimed text is not timed")
        // Words
        let paired = M.parse("[00:10.00] Paper moon, hold on a little longer\n[00:14.00] next")
        let sung = paired[0].words
        check(sung.map(\.text) == ["Paper", "moon,", "hold", "on", "a", "little", "longer"], "a line is split into words")
        check(sung.first?.start == 10 && (sung.last?.end ?? 99) <= 14, "words fit between two lines")
        check(zip(sung, sung.dropFirst()).allSatisfy { $0.end <= $1.start + 0.001 && $0.start < $0.end }, "words follow each other")
        check(sung[2].start - sung[1].end > 0.05, "a comma leaves a breath")
        let slow = M.estimatedWords("hold on", from: 0, to: 30)
        check((slow.last?.end ?? 99) < 4, "a long gap after a short line is not filled")
        let tagged = M.parse("[00:01.00] <00:01.20> Paper <00:01.80> moon <00:02.50>\n[00:05.00] b")
        check(tagged[0].text == "Paper moon" && tagged[0].words.map(\.start) == [1.2, 1.8] && tagged[0].words[1].end == 2.5, "word times in a record are used")
        check(M.estimatedWords("春の夜", from: 0, to: 3).map(\.text) == ["春", "の", "夜"], "scripts without spaces are split")
        check(M.estimatedWords("ירח מלא", from: 0, to: 3).allSatisfy(\.isRightToLeft), "Hebrew words read right to left")
        check(M.parse("[00:01.00] a\n[00:01.00] b\n[00:03.00] c")[0].words.last?.end ?? 0 > 1.1, "two lines at one time still get a length")
        check(M.beats("beautiful") == 3 && M.beats("hold") == 1 && M.beats("little") == 2, "syllables are counted")

        check(M.activeLine(in: lines, at: 0) == nil, "nothing is active before the first line")
        check(M.activeLine(in: lines, at: 3.4) == 1, "the line is active as it starts")
        check(M.activeLine(in: lines, at: 500) == 3, "the last line stays active")
        check(M.isRightToLeft("♪ שלום"), "Hebrew reads right to left")
        check(!M.isRightToLeft("Hello שלום"), "English reads left to right")
        print("\(passed) lyrics cases passed.")
    }
}
