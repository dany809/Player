import Foundation

/// Saved orders of tabs and shortcuts must survive when the app drops one of
/// them. Runs with the real source file.
@main
struct SavedChoicesTests {
    /// What an earlier version of the app could save.
    enum Before: String, Codable { case home, channels, search, library }
    /// What this one knows.
    enum Now: String, Codable { case home, search, library }

    /// Shortcuts carry more than a name.
    enum ShortcutBefore: Codable, Hashable { case history, feed, server(id: Int, name: String) }
    enum ShortcutNow: Codable, Hashable { case history, server(id: Int, name: String) }

    nonisolated(unsafe) static var passed = 0

    static func check<Value: Equatable>(_ found: Value, _ expected: Value, _ label: String) {
        guard found == expected else {
            print("FAIL: \(label): \(found) instead of \(expected)")
            exit(1)
        }
        passed += 1
    }

    static func main() throws {
        let encoder = JSONEncoder()

        let order = try encoder.encode([Before.search, .channels, .library, .home])
        check(SavedChoices.list(Now.self, from: order), [.search, .library, .home], "the order stays, without the tab that is gone")
        check(try? JSONDecoder().decode([Now].self, from: order), nil, "the plain way loses the whole order")
        check(SavedChoices.list(Now.self, from: try encoder.encode([Before]())), [], "an empty order stays empty")
        check(SavedChoices.list(Now.self, from: Data("nonsense".utf8)), nil, "no order in something else")

        let visible = try encoder.encode([Before.home: true, .channels: true, .search: false, .library: true])
        check(SavedChoices.switches(Now.self, from: visible), [.home: true, .search: false, .library: true], "every switch stays, without the one that is gone")

        let shortcuts = try encoder.encode([ShortcutBefore.server(id: 7, name: "Home"), .feed, .history])
        check(SavedChoices.list(ShortcutNow.self, from: shortcuts), [.server(id: 7, name: "Home"), .history], "shortcuts keep what they carry")
        let shown = try encoder.encode([ShortcutBefore.feed: true, .server(id: 7, name: "Home"): false, .history: true])
        check(SavedChoices.switches(ShortcutNow.self, from: shown), [.server(id: 7, name: "Home"): false, .history: true], "and their switches")
        print("\(passed) checks of saved choices passed.")
    }
}
