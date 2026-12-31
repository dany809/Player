//
//  PlayerSound.swift
//  Player
//
//  How the music sounds: equalizer, one loudness for all songs, and how songs
//  follow each other.
//

import Foundation

struct PlayerSoundChoices: Codable, Equatable, Sendable {
    /// Seconds that two songs overlap. 0 means they don't.
    var crossfade = 5.0
    /// Songs of one album follow without a pause.
    var joinsAlbums = true
    /// Sound swells and fades when it starts and stops.
    var fades = true
    /// Quiet and loud songs at one loudness.
    var levels = false
    var equalizer = false
    /// In decibels, for `PlayerSound.frequencies`.
    var bands = [Double](repeating: 0, count: PlayerSound.frequencies.count)

    init() {}

    /// What an older version saved may lack something.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let own = PlayerSoundChoices()
        crossfade = min(12, max(0, try saved.decodeIfPresent(Double.self, forKey: .crossfade) ?? own.crossfade))
        joinsAlbums = try saved.decodeIfPresent(Bool.self, forKey: .joinsAlbums) ?? own.joinsAlbums
        fades = try saved.decodeIfPresent(Bool.self, forKey: .fades) ?? own.fades
        levels = try saved.decodeIfPresent(Bool.self, forKey: .levels) ?? own.levels
        equalizer = try saved.decodeIfPresent(Bool.self, forKey: .equalizer) ?? own.equalizer
        let bands = try saved.decodeIfPresent([Double].self, forKey: .bands) ?? own.bands
        self.bands = bands.count == own.bands.count ? bands.map { min(12, max(-12, $0)) } : own.bands
    }
}

@MainActor @Observable
final class PlayerSound {
    static let shared = PlayerSound()
    nonisolated static let frequencies = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    private nonisolated static let key = "player.sound"
    private static let crossfadeKey = "player.sound.crossfadeIsOn"

    var choices: PlayerSoundChoices {
        didSet {
            guard choices != oldValue else { return }
            save()
            onChange?(oldValue)
        }
    }

    /// The player listens, to change the song that is on.
    @ObservationIgnored var onChange: ((PlayerSoundChoices) -> Void)?

    private init() {
        choices = Self.saved()
        // Songs crossing was off at first, and nothing said so. It is turned on once,
        // and stays off for whoever turns it off after that.
        guard !UserDefaults.standard.bool(forKey: Self.crossfadeKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.crossfadeKey)
        guard choices.crossfade == 0 else { return }
        choices.crossfade = PlayerSoundChoices().crossfade
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(choices) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Also for the sound engine, which gets ready off the main thread.
    nonisolated static func saved() -> PlayerSoundChoices {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(PlayerSoundChoices.self, from: $0) } ?? PlayerSoundChoices()
    }

    /// Reads it again, after a backup was put back.
    func reload() { choices = Self.saved() }

    // MARK: - Equalizer

    /// What mpv is told, or nothing when the equalizer is off or flat. The whole
    /// is made quieter by as much as the loudest band is raised, or it distorts.
    nonisolated static func filter(_ choices: PlayerSoundChoices) -> String {
        guard choices.equalizer, choices.bands.contains(where: { abs($0) >= 0.1 }) else { return "" }
        let number = { (value: Double) in String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        var parts = [String]()
        let loudest = max(0, choices.bands.max() ?? 0)
        if loudest >= 0.1 { parts.append("volume=-\(number(loudest))dB") }
        for (frequency, gain) in zip(frequencies, choices.bands) where abs(gain) >= 0.1 {
            parts.append("equalizer=f=\(frequency):t=o:w=1:g=\(number(gain))")
        }
        return "lavfi=[" + parts.joined(separator: ",") + "]"
    }

    struct Preset: Identifiable, Sendable {
        let id: String
        let bands: [Double]
    }

    nonisolated static let presets = [
        Preset(id: "Flat", bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(id: "More bass", bands: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        Preset(id: "Less bass", bands: [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
        Preset(id: "Voices", bands: [-3, -2, -1, 0, 2, 4, 4, 2, 0, -1]),
        Preset(id: "Bright", bands: [0, 0, 0, 0, 0, 0, 2, 3, 5, 6]),
        Preset(id: "Hip-hop", bands: [5, 4, 2, 3, -1, -1, 1, 0, 2, 3]),
        Preset(id: "Electronic", bands: [5, 4, 1, 0, -2, 1, 1, 2, 4, 5]),
        Preset(id: "Rock", bands: [4, 3, 1, 0, -1, 0, 2, 3, 4, 4]),
        Preset(id: "Quiet listening", bands: [5, 3, 1, 0, 0, 0, 0, 1, 3, 4])
    ]

    // MARK: - Loudness

    /// How much to turn a song up or down, in decibels, so that all are as loud
    /// as each other. YouTube says how much louder than the rest one is.
    nonisolated static func gain(forLoudness loudness: Double?) -> Double {
        guard let loudness else { return 0 }
        // Turned up only a little: a quiet song may still have loud moments.
        return min(3, max(-15, -loudness))
    }
}

/// How loud songs are, as YouTube measured them. Remembered, since it never changes.
@MainActor
enum PlayerLoudness {
    private static var known: [String: Double] = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
    private static let key = "player.loudness"

    static func ofKnown(_ id: String) -> Double? { known[id] }

    static func of(_ id: String) async -> Double? {
        if let loudness = known[id] { return loudness }
        guard let loudness = await PlayerMusic.loudness(of: id) else { return nil }
        if known.count > 1000 { known.removeAll() }
        known[id] = loudness
        UserDefaults.standard.set(known, forKey: key)
        return loudness
    }
}
