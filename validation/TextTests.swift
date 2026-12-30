import Foundation

/// Checks how names are read and shown. Runs with the real source files.
@main
struct TextTests {
    nonisolated(unsafe) static var passed = 0

    static func check(_ found: String, _ expected: String, _ label: String) {
        guard found == expected else {
            print("FAIL: \(label): \"\(found)\" instead of \"\(expected)\"")
            exit(1)
        }
        passed += 1
    }

    static func main() {
        check("Rock &amp; Roll".decodingHTMLEntities, "Rock & Roll", "ampersand")
        check("Don&#39;t Stop Me Now".decodingHTMLEntities, "Don't Stop Me Now", "apostrophe by number")
        check("&quot;Heroes&quot;".decodingHTMLEntities, "\"Heroes\"", "quotes")
        check("I &lt;3 U".decodingHTMLEntities, "I <3 U", "less than")
        check("&#x5E9;&#x5DC;&#x5D5;&#x5DD;".decodingHTMLEntities, "שלום", "Hebrew by number")
        check("עומר אדם &amp; אביהו פנחסוב".decodingHTMLEntities, "עומר אדם & אביהו פנחסוב", "Hebrew around it")
        check("Simon & Garfunkel".decodingHTMLEntities, "Simon & Garfunkel", "a plain ampersand stays")
        check("R&B; Soul".decodingHTMLEntities, "R&B; Soul", "an unknown name stays")
        check("&amp;lt;".decodingHTMLEntities, "&lt;", "read once, not twice")
        check("Tom & Jerry &amp; Co &".decodingHTMLEntities, "Tom & Jerry & Co &", "both kinds, and one at the end")
        check("&#0;&#xFFFFFFFF;&#;".decodingHTMLEntities, "&#0;&#xFFFFFFFF;&#;", "numbers that are no letter stay")
        check("".decodingHTMLEntities, "", "nothing")

        // While typing a search
        let recents = ["omer adam", "Central Cee", "עומר אדם", "The Weeknd", "central park mix"]
        check(PlayerRecentSearches.fitting("cent", in: recents).joined(separator: ", "), "Central Cee, central park mix", "recent searches that fit")
        check(PlayerRecentSearches.fitting("עומר", in: recents).joined(separator: ", "), "עומר אדם", "in Hebrew too")
        check(PlayerRecentSearches.fitting("adam omer", in: recents).joined(separator: ", "), "omer adam", "words in any order")
        check(PlayerRecentSearches.fitting("beyonce", in: recents, limit: 2).joined(separator: ", "), "omer adam, Central Cee", "the latest when none fits")
        check(PlayerRecentSearches.fitting("beyonce", in: []).joined(separator: ", "), "", "nothing without recent searches")
        print("\(passed) text checks passed.")
    }
}
