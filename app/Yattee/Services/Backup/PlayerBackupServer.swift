//
//  PlayerBackupServer.swift
//  Player
//
//  Talks to the small server that keeps locked backups. Its code is in the
//  folder "server" of this project.
//

import Foundation

enum PlayerBackupServer {
    enum Problem: LocalizedError, Equatable {
        case notSetUp, noAnswer, nothingThere, tooManyTries, tooBig, refused

        var errorDescription: String? {
            switch self {
            case .notSetUp: String(localized: "Backup with a code isn’t switched on yet. A backup as a file works.")
            case .noAnswer: String(localized: "The backup server doesn’t answer. Check the connection and try again.")
            case .nothingThere: String(localized: "There is no backup with this code. Check it for a typo.")
            case .tooManyTries: String(localized: "Too many tries. Wait an hour and try again.")
            case .tooBig: String(localized: "This library is too big for a code. Save it as a file.")
            case .refused: String(localized: "The server didn’t accept the backup.")
            }
        }
    }

    // MARK: - Where it is

    /// Its address stands in this project on GitHub, so that it can move without
    /// a new version of the app.
    private static let notes = ["main", "player-5.1"].compactMap {
        URL(string: "https://raw.githubusercontent.com/dany809/Player/\($0)/server/address.txt")
    }
    private static let key = "player.backup.server"

    static var known: URL? { UserDefaults.standard.string(forKey: key).flatMap(address) }

    /// Looks it up again, and falls back to what it was.
    static func find() async -> URL? {
        for note in notes {
            var request = URLRequest(url: note, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
            request.httpShouldHandleCookies = false
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, let server = address(String(decoding: data, as: UTF8.self)) else { continue }
            UserDefaults.standard.set(server.absoluteString, forKey: key)
            return server
        }
        return known
    }

    /// Only a safe address counts.
    static func address(_ text: String) -> URL? {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let url = URL(string: line), url.scheme == "https", let host = url.host(), host.contains(".") else { return nil }
        return url
    }

    // MARK: - Asking

    static func save(_ data: Data, with keys: PlayerBackupCode.Keys) async throws {
        let locked = try PlayerBackupCode.lock(data, with: keys)
        guard locked.count < 1_500_000 else { throw Problem.tooBig }
        _ = try await ask("PUT", keys, body: locked)
    }

    static func load(with keys: PlayerBackupCode.Keys) async throws -> Data {
        try PlayerBackupCode.unlock(try await ask("GET", keys), with: keys)
    }

    static func erase(with keys: PlayerBackupCode.Keys) async throws {
        do { _ = try await ask("DELETE", keys) } catch Problem.nothingThere {}
    }

    private static func ask(_ method: String, _ keys: PlayerBackupCode.Keys, body: Data? = nil) async throws -> Data {
        var server = known
        if server == nil { server = await find() }
        guard let server else { throw Problem.notSetUp }
        var request = URLRequest(url: server.appending(path: "v1/" + keys.place), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        // Only who writes has to prove something.
        if method != "GET" { request.setValue("Bearer " + keys.token, forHTTPHeaderField: "Authorization") }
        request.httpBody = body
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { throw Problem.noAnswer }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: throw Problem.nothingThere
        case 413: throw Problem.tooBig
        case 429: throw Problem.tooManyTries
        case 401, 403: throw Problem.refused
        default: throw Problem.noAnswer
        }
    }
}
