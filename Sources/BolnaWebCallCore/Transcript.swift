import Foundation

/// What a call asks for: each line once it's complete (`final`), or also while it's being spoken (`interim`).
public enum TranscriptMode: String, Equatable {
    case final, interim
}

public enum TranscriptRole: String, Equatable {
    case user, assistant
}

/// One line of the live transcript: something the caller (`user`) or the agent (`assistant`) said.
public struct TranscriptLine: Equatable {
    public let id: Int
    public let role: TranscriptRole
    public let text: String
    /// The caller cut the agent off; `text` is the part the caller heard.
    public let interrupted: Bool
    /// Still being spoken (`TranscriptMode.interim`).
    public let interim: Bool
}

/// A change to the live transcript. An event for an id you already have replaces that line.
public struct TranscriptEvent: Equatable {
    /// Counts the call's events from 1; an update older than the one you hold is stale.
    public let seq: Int
    public let id: Int
    public let role: TranscriptRole
    public let text: String?
    public let interrupted: Bool
    /// The line is gone: merged into a later caller line, or a reply the caller never heard.
    public let removed: Bool
    /// Still being spoken; the final text replaces it under the same id.
    public let interim: Bool
    /// Server time of the change, epoch milliseconds.
    public let ts: Int64
}

extension TranscriptEvent {
    /// The transcript event in a SIP INFO body from FreeSWITCH, or nil for anything else.
    public init?(contentType: String?, body: String) {
        guard contentType?.lowercased().hasPrefix("application/json") == true,
              let data = body.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              json["type"] as? String == "transcript",
              let id = json["id"] as? Int,
              let seq = json["seq"] as? Int,
              let role = (json["role"] as? String).flatMap(TranscriptRole.init(rawValue:))
        else { return nil }
        self.init(
            seq: seq, id: id, role: role, text: json["text"] as? String,
            interrupted: json["interrupted"] as? Bool ?? false, removed: json["removed"] as? Bool ?? false,
            interim: json["interim"] as? Bool ?? false, ts: json["ts"] as? Int64 ?? 0
        )
    }
}

/// The live transcript: applies events and keeps the lines oldest first.
public struct Transcript {
    private var held: [Int: (line: TranscriptLine, seq: Int)] = [:]
    // line id -> seq of its removal: an older update for that line arriving late must not bring it back
    private var removed: [Int: Int] = [:]

    public init() {}

    public var lines: [TranscriptLine] { held.keys.sorted().compactMap { held[$0]?.line } }

    /// Applies `event`; false when it's older than the line it would change.
    @discardableResult
    public mutating func apply(_ event: TranscriptEvent) -> Bool {
        if let seen = held[event.id]?.seq ?? removed[event.id], seen > event.seq { return false }
        if event.removed {
            held[event.id] = nil
            removed[event.id] = event.seq
        } else {
            let line = TranscriptLine(id: event.id, role: event.role, text: event.text ?? "",
                                      interrupted: event.interrupted, interim: event.interim)
            held[event.id] = (line, event.seq)
        }
        return true
    }
}
