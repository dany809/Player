//
//  String+HTMLEntities.swift
//  Player
//
//  YouTube's search spells titles the way web pages do: "Rock &amp; Roll", "Don&#39;t".
//

import Foundation

extension String {
    /// The text as it is meant to be read, with "&amp;" as "&".
    var decodingHTMLEntities: String {
        guard contains("&") else { return self }
        var result = ""
        var rest = self[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            // Names are short, so a lone "&" doesn't look far for its end.
            if let end = rest.prefix(12).firstIndex(of: ";"),
               let text = HTMLEntity.text(for: rest[rest.index(after: start)..<end]) {
                result += text
                rest = rest[rest.index(after: end)...]
            } else {
                result.append("&")
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }
}

private enum HTMLEntity {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "hellip": "…",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "ndash": "–", "mdash": "—", "middot": "·", "bull": "•",
        "lrm": "\u{200E}", "rlm": "\u{200F}"
    ]

    /// What stands between "&" and ";", as in "amp", "#39" or "#x27".
    static func text(for name: Substring) -> String? {
        guard name.first == "#" else { return named[String(name)] }
        let digits = name.dropFirst()
        let isHex = digits.first == "x" || digits.first == "X"
        guard let code = isHex ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits),
              code >= 32, let scalar = Unicode.Scalar(code) else { return nil }
        return String(Character(scalar))
    }
}
