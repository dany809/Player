//
//  PlayerBackupCode.swift
//  Player
//
//  The code of a backup, and the lock made from it. The code never leaves the
//  iPhone: the server gets a place, a write token and a locked file, and can't
//  get back from any of them to the code or the key.
//

import CommonCrypto
import CryptoKit
import Foundation

struct PlayerBackupCode: Equatable, Sendable {
    /// Twelve signs, without the ones that look alike (I, O, 0, 1). That is one
    /// of 1,152,921,504,606,846,976 codes.
    let signs: String
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let length = 12

    /// A new one, from the system's source of true randomness.
    init() {
        var random = SystemRandomNumberGenerator()
        signs = String((0..<Self.length).map { _ in Self.alphabet.randomElement(using: &random)! })
    }

    /// One that somebody typed or pasted, with or without the lines in between.
    init?(_ text: String) {
        let signs = text.uppercased().replacing("0", with: "O").replacing("1", with: "I").filter { $0.isLetter || $0.isNumber }
        guard signs.count == Self.length, signs.allSatisfy({ Self.alphabet.contains($0) }) else { return nil }
        self.signs = signs
    }

    /// "ABCD-EFGH-JKLM"
    var shown: String {
        stride(from: 0, to: signs.count, by: 4).map { start in String(Array(signs)[start..<min(start + 4, signs.count)]) }.joined(separator: "-")
    }

    struct Keys: Sendable {
        /// Where the server keeps it.
        let place: String
        /// Proves that this iPhone may change it.
        let token: String
        fileprivate let lock: SymmetricKey
    }

    enum Problem: LocalizedError {
        case cannotLock, wrongCode
        var errorDescription: String? {
            switch self {
            case .cannotLock: String(localized: "The backup couldn’t be locked.")
            case .wrongCode: String(localized: "This backup doesn’t open with this code.")
            }
        }
    }

    /// Slow on purpose, so that nobody can try many codes.
    @concurrent func keys() async throws -> Keys {
        let salt = Data("player.backup.1".utf8)
        var bytes = [UInt8](repeating: 0, count: 80)
        let secret = Array(signs.utf8).map(Int8.init(bitPattern:))
        let result = salt.withUnsafeBytes { salt in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &bytes, bytes.count
            )
        }
        guard result == kCCSuccess else { throw Problem.cannotLock }
        let hex = { (part: ArraySlice<UInt8>) in part.map { String(format: "%02x", $0) }.joined() }
        return Keys(place: hex(bytes[0..<16]), token: hex(bytes[16..<48]), lock: SymmetricKey(data: bytes[48..<80]))
    }

    static func lock(_ data: Data, with keys: Keys) throws -> Data {
        let small = try (data as NSData).compressed(using: .zlib) as Data
        guard let locked = try AES.GCM.seal(small, using: keys.lock).combined else { throw Problem.cannotLock }
        return locked
    }

    static func unlock(_ data: Data, with keys: Keys) throws -> Data {
        guard let box = try? AES.GCM.SealedBox(combined: data), let small = try? AES.GCM.open(box, using: keys.lock),
              let data = try? (small as NSData).decompressed(using: .zlib) as Data else { throw Problem.wrongCode }
        return data
    }
}
