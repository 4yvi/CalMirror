import Foundation

/// 64-bit FNV-1a, hex. Deterministic across runs (unlike `Hasher`).
func fnv1a(_ string: String) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in string.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    let hex = String(hash, radix: 16)
    return String(repeating: "0", count: 16 - hex.count) + hex
}

/// Every event created by CalMirror carries `[calmirror:<dir>:<hash>]` at the end of its notes.
/// The marker is the only state: it tells mirrors from real events and links a mirror to its source.
enum Marker {
    // The pattern is a constant, so compiling it cannot fail.
    // swiftlint:disable:next force_try
    private static let regex = try! NSRegularExpression(pattern: "\\[calmirror:(p2c|c2p):([0-9a-f]{16})\\]")

    static func make(_ direction: Direction, hash: String) -> String {
        return "[calmirror:\(direction.rawValue):\(hash)]"
    }

    static func parse(_ notes: String?) -> (direction: Direction, hash: String)? {
        guard let notes = notes else { return nil }
        let range = NSRange(notes.startIndex..., in: notes)
        guard let match = regex.firstMatch(in: notes, range: range),
              let dirRange = Range(match.range(at: 1), in: notes),
              let hashRange = Range(match.range(at: 2), in: notes),
              let direction = Direction(rawValue: String(notes[dirRange])) else { return nil }
        return (direction, String(notes[hashRange]))
    }

    static func contains(_ notes: String?) -> Bool {
        return notes?.contains("[calmirror:") ?? false
    }
}
