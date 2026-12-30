import Foundation

@main
struct ReadinessTests {
    struct Item {
        let kind: String
        let available: Date
        let expires: Date
    }
    static func main() {
        let t = Date(timeIntervalSince1970: 1000)
        func item(_ kind: String, _ delay: Double, _ expires: Double = 1000) -> Item {
            Item(kind: kind, available: t.addingTimeInterval(delay), expires: t.addingTimeInterval(expires))
        }
        func plan(_ items: [Item], _ canPlay: ([Item]) -> Bool) -> (time: Date, items: [Item])? {
            PlayerReadiness.earliest(items, now: t, availableAt: { $0.available }, expiresAt: { $0.expires }, playable: canPlay)
        }
        func playable(_ items: [Item]) -> Bool {
            items.contains { $0.kind == "combined" } ||
              (items.contains { $0.kind == "audio" } && items.contains { $0.kind == "video" })
        }
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fatalError("FAIL: " + label) }
            print("PASS: " + label)
        }
        check(plan([item("combined",0),item("video",108.23)],playable)?.time == t,"ready combined stream is not held by delayed unused video")
        check(plan([item("video",0),item("audio",5)],playable)?.time == t.addingTimeInterval(5),"split tracks wait until both are available")
        check(plan([item("combined",4.91)],playable)?.time == t.addingTimeInterval(4.91),"required provider wait is preserved")
        check(plan([item("combined",5,4)],playable) == nil,"expired before available is rejected")
        check(plan([item("video",0,2),item("audio",3)],playable) == nil,"nonoverlapping split streams are rejected")
        check(plan([item("combined",0,0),item("combined",2)],playable)?.time == t.addingTimeInterval(2),"expired candidate does not mask valid later stream")
        check(plan([],playable) == nil,"empty input does not start playback")
        check(plan([item("audio",0),item("video",8)],{ $0.contains { $0.kind == "audio" } })?.time == t,"audio-only selection respects its own availability")
        print("8 readiness cases passed. These are logic tests, not network or device latency tests.")
    }
}
