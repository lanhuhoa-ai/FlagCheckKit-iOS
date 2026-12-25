import Foundation
import UIKit

// MARK: - Input

/// Everything the agent needs about one match. Build it from data your app already has.
public struct FlagCheckMatchContext {
    /// Shown in the sheet's title only. It is never sent to the server or the AI model.
    public var matchFirstName: String?
    /// The match's stated relationship goal, for example "Life partner" or "Long-term relationship".
    public var statedIntent: String?
    public var profilePrompts: [FlagCheckProfilePrompt]
    /// Oldest first. The most recent 60 are used.
    public var recentMessages: [FlagCheckMessage]
    /// Optional chat screenshot. Personal identifiers are blacked out on-device before upload.
    public var screenshotImage: UIImage?

    public init(
        matchFirstName: String? = nil,
        statedIntent: String? = nil,
        profilePrompts: [FlagCheckProfilePrompt] = [],
        recentMessages: [FlagCheckMessage] = [],
        screenshotImage: UIImage? = nil
    ) {
        self.matchFirstName = matchFirstName
        self.statedIntent = statedIntent
        self.profilePrompts = profilePrompts
        self.recentMessages = recentMessages
        self.screenshotImage = screenshotImage
    }
}

public struct FlagCheckProfilePrompt: Sendable, Equatable {
    public var prompt: String
    public var answer: String

    public init(prompt: String, answer: String) {
        self.prompt = prompt
        self.answer = answer
    }
}

public struct FlagCheckMessage: Sendable, Equatable {
    public enum Sender: String, Sendable {
        /// The member using your app.
        case me
        /// The person they matched with.
        case match
    }

    public var sender: Sender
    public var text: String

    public init(sender: Sender, text: String) {
        self.sender = sender
        self.text = text
    }

    public static func me(_ text: String) -> FlagCheckMessage { .init(sender: .me, text: text) }
    public static func match(_ text: String) -> FlagCheckMessage { .init(sender: .match, text: text) }
}

// MARK: - Output

public struct FlagCheckResult: Decodable, Sendable, Equatable {
    public struct Pulse: Decodable, Sendable, Equatable {
        public let score: Int
        public let headline: String
    }

    public struct GreenFlag: Decodable, Sendable, Equatable, Identifiable {
        public let title: String
        public let evidenceQuote: String
        public let whyItMatters: String
        public var id: String { title + evidenceQuote }
    }

    public struct CautionFlag: Decodable, Sendable, Equatable, Identifiable {
        /// "yellow" or "red".
        public let severity: String
        public let category: String
        public let evidenceQuote: String
        public let explanation: String
        public var id: String { category + evidenceQuote }
        public var isRed: Bool { severity == "red" }
    }

    public struct Consistency: Decodable, Sendable, Equatable {
        public let statedIntent: String?
        /// "aligned", "mixed", "misaligned" or "not_enough_info".
        public let alignment: String
        public let summary: String
    }

    public struct Reply: Decodable, Sendable, Equatable, Identifiable {
        public let style: String
        public let text: String
        public var id: String { style }
    }

    public let compatibilityPulse: Pulse
    public let greenFlags: [GreenFlag]
    public let yellowOrRedFlags: [CautionFlag]
    public let profileVsChatConsistency: Consistency
    public let intentionalReplySuggestions: [Reply]
    public let safetyNote: String?
}

// MARK: - Errors

enum FlagCheckError: Error, Equatable {
    case notConfigured
    case nothingToAnalyze
    case redactionFailed
    case offline
    case server(code: String, status: Int)

    var code: String {
        switch self {
        case .notConfigured: "not_configured"
        case .nothingToAnalyze: "nothing_to_analyze"
        case .redactionFailed: "redaction_failed"
        case .offline: "offline"
        case .server(let code, _): code
        }
    }

    /// Member-facing wording. Never exposes keys, quotas or partner configuration.
    var message: String {
        switch self {
        case .nothingToAnalyze:
            "There isn't a conversation to look at yet. Come back after you've exchanged a few messages."
        case .redactionFailed:
            "We couldn't check that screenshot for personal details, so it was not sent."
        case .offline:
            "You appear to be offline. Check your connection and try again."
        case .server(let code, _) where code == "content_declined":
            "This conversation couldn't be analyzed."
        case .server(let code, _) where code == "rate_limited" || code == "upstream_busy" || code == "upstream_timeout":
            "The agent is busy right now. Please try again in a moment."
        default:
            "The agent isn't available right now. Please try again later."
        }
    }

    var isRetryable: Bool {
        switch self {
        case .offline: true
        case .server(let code, let status): status >= 500 || code == "rate_limited"
        default: false
        }
    }
}
