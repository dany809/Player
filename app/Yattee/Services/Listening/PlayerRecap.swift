//
//  PlayerRecap.swift
//  Player
//
//  A month in music, counted from the plays on this iPhone.
//

import Foundation

struct PlayerRecap: Equatable, Sendable {
    /// A song or an artist at the top of the month.
    struct Top: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let detail: String
        /// The song itself, or the artist's song that was played most.
        let song: PlayerBackup.Song
        let plays: Int
        let minutes: Int
    }

    /// The first moment of the month.
    let month: Date
    let minutes: Int
    let plays: Int
    let songs: [Top]
    let artists: [Top]
    /// Songs that weren't played in the months before. Nil when nothing is known of them.
    let discoveries: Int?
    /// 0…23, when most was heard.
    let hour: Int?
    let bestDay: Date?
    let bestDayMinutes: Int
    /// On how many days there was music.
    let days: Int

    /// Enough to tell something.
    private static let least = 5

    /// The months that can be told, the newest first.
    static func months(in plays: [PlayerPlay], _ calendar: Calendar = .current) -> [Date] {
        var months: [Date] = [], span: DateInterval?, count = 0
        func close() { if let span, count >= least { months.append(span.start) } }
        // They are in order, so each month is one piece.
        for play in plays {
            if let current = span, current.contains(play.date), play.date < current.end { count += 1; continue }
            close()
            (span, count) = (calendar.dateInterval(of: .month, for: play.date), 1)
        }
        close()
        return months.reversed()
    }

    init?(of month: Date, in all: [PlayerPlay], _ calendar: Calendar = .current) {
        guard let span = calendar.dateInterval(of: .month, for: month) else { return nil }
        let plays = all.filter { $0.date >= span.start && $0.date < span.end }
        guard plays.count >= Self.least else { return nil }
        self.month = span.start
        self.minutes = Self.minutes(plays)
        self.plays = plays.count

        let bySong = Dictionary(grouping: plays, by: \.id)
        songs = bySong.map { id, plays in
            let last = plays[plays.count - 1]
            return Top(
                id: id, name: PlayerSongText.title(last.title, channel: last.artist), detail: PlayerSongText.artist(last.artist),
                song: last.song, plays: plays.count, minutes: Self.minutes(plays)
            )
        }.sorted { one, other in
            one.plays != other.plays ? one.plays > other.plays : one.minutes != other.minutes ? one.minutes > other.minutes : one.name < other.name
        }

        // An artist is known by the name: the same one can have several channels.
        var byArtist = Dictionary(grouping: plays) { PlayerSongText.artist($0.artist) }
        byArtist[""] = nil
        artists = byArtist.map { name, plays in
            let songs = Dictionary(grouping: plays, by: \.id)
            // The one played most, and the latest of those: always the same picture
            let favorite = songs.values.max { one, other in
                (one.count, one[one.count - 1].date, one[0].id) < (other.count, other[other.count - 1].date, other[0].id)
            }?.last ?? plays[0]
            return Top(
                id: name, name: name, detail: songs.count == 1 ? String(localized: "1 song") : String(localized: "\(songs.count) songs"),
                song: favorite.song, plays: plays.count, minutes: Self.minutes(plays)
            )
        }.sorted { one, other in
            one.minutes != other.minutes ? one.minutes > other.minutes : one.plays != other.plays ? one.plays > other.plays : one.name < other.name
        }

        let before = Set(all.lazy.filter { $0.date < span.start }.map(\.id))
        discoveries = before.isEmpty ? nil : bySong.keys.filter { !before.contains($0) }.count

        var byHour: [Int: Double] = [:], byDay: [Date: Double] = [:]
        for play in plays {
            byHour[calendar.component(.hour, from: play.date), default: 0] += play.heard
            byDay[calendar.startOfDay(for: play.date), default: 0] += play.heard
        }
        hour = byHour.max { one, other in one.value != other.value ? one.value < other.value : one.key > other.key }?.key
        let best = byDay.max { one, other in one.value != other.value ? one.value < other.value : one.key > other.key }
        bestDay = best?.key
        bestDayMinutes = Int(((best?.value ?? 0) / 60).rounded())
        days = byDay.count
    }

    private static func minutes(_ plays: [PlayerPlay]) -> Int { Int((plays.reduce(0) { $0 + $1.heard } / 60).rounded()) }

    /// Counting thousands of plays takes a moment, so it stays off the main thread.
    @concurrent static func read(_ plays: [PlayerPlay], month: Date? = nil) async -> (recap: PlayerRecap?, months: [Date]) {
        let months = months(in: plays)
        guard let month = month ?? months.first else { return (nil, months) }
        return (PlayerRecap(of: month, in: plays), months)
    }

    /// "December"
    var name: String { month.formatted(.dateTime.month(.wide)) }
    var isOver: Bool { !Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month) }
    /// "Your December so far"
    var title: String {
        isOver ? String(localized: "Your \(name)") : String(localized: "Your \(name) so far")
    }
}
