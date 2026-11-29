import Foundation

/// Why the outbox gave up on a message, as the chat and the share extension show it;
/// nil when there is no specific reason (a retry may help).
enum SendFailure {
    nonisolated static func reason(_ e: SendError?) -> String? {
        switch e {
        case .forbidden: "keine Berechtigung"
        case .notFound: "Unterhaltung nicht gefunden"
        case .tooLarge: "Datei zu groß"
        case .quotaExceeded: "Speicher voll"
        case .fileMissing: "Datei fehlt"
        default: nil
        }
    }
}
