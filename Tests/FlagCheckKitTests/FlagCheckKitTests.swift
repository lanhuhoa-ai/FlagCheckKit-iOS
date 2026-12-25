import UIKit
import XCTest
@testable import FlagCheckKit

final class FlagCheckKitTests: XCTestCase {
    func testScrubRemovesIdentifiersButKeepsTimesAndPrices() {
        let out = PrivacyShield.scrub("call +1 (415) 555-0199 or a@b.co, ig: sam_r, @sam at 7:30 for $25")
        XCTAssertEqual(out, "call [redacted] or [redacted], [redacted], [redacted] at 7:30 for $25")
    }

    func testScrubMergesOverlappingMatches() {
        let out = PrivacyShield.scrub("see www.example.com/@sam")
        XCTAssertEqual(out, "see [redacted]")
    }

    func testStatusBarNoise() {
        XCTAssertTrue(PIIDetector.isStatusBarNoise("9:41"))
        XCTAssertTrue(PIIDetector.isStatusBarNoise("LTE"))
        XCTAssertFalse(PIIDetector.isStatusBarNoise("Alex"))
    }

    func testDecodesServerResponse() throws {
        let json = """
        {"compatibility_pulse":{"score":64,"headline":"Warm but vague."},
         "green_flags":[{"title":"Remembers details","evidence_quote":"How did it go?","why_it_matters":"Attention."}],
         "yellow_or_red_flags":[{"severity":"red","category":"scam_or_catfish","evidence_quote":"send me $200","explanation":"Money request."}],
         "profile_vs_chat_consistency":{"stated_intent":"Life partner","alignment":"mixed","summary":"Avoids plans."},
         "intentional_reply_suggestions":[{"style":"Curious & Warm","text":"A"},{"style":"Direct & Intentional","text":"B"},{"style":"Playful Lightness","text":"C"}],
         "safety_note":null,
         "meta":{"request_id":"x"}}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(FlagCheckResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.compatibilityPulse.score, 64)
        XCTAssertEqual(result.greenFlags.first?.evidenceQuote, "How did it go?")
        XCTAssertTrue(result.yellowOrRedFlags[0].isRed)
        XCTAssertEqual(result.profileVsChatConsistency.statedIntent, "Life partner")
        XCTAssertEqual(result.intentionalReplySuggestions.map(\.style), ["Curious & Warm", "Direct & Intentional", "Playful Lightness"])
        XCTAssertNil(result.safetyNote)
    }

    func testDecodesSavedSettingsAndHexColors() {
        let json = """
        {"theme":{"mode":"custom","accent":"#0B5F58","background":null,"surface":null,"color_scheme":"light","corner_radius":14},
         "agent_title":"Your Dating Coach","app_vibe":null,"shows_powered_by":false,"updated_at":"2026-12-25T15:00:00Z"}
        """
        let config = RemoteConfig.decode(Data(json.utf8))
        XCTAssertEqual(config?.theme.mode, "custom")
        XCTAssertEqual(config?.theme.cornerRadius, 14)
        XCTAssertEqual(config?.agentTitle, "Your Dating Coach")
        XCTAssertEqual(config?.showsPoweredBy, false)
        XCTAssertNotNil(UIColor(flagCheckHex: "#0B5F58"))
        XCTAssertNil(UIColor(flagCheckHex: "teal"))
        XCTAssertNil(RemoteConfig.decode(Data("{}".utf8)))
    }

    func testRequestEncodingOmitsNamesAndUsesSnakeCase() throws {
        let request = AnalyzeRequest(
            matchContext: .init(statedIntent: "Life partner", profilePrompts: [], recentMessages: [.init(sender: "match", text: "hi")], screenshotBase64: nil),
            appVibe: "Warm"
        )
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let text = String(decoding: try encoder.encode(request), as: UTF8.self)
        XCTAssertTrue(text.contains("\"match_context\""))
        XCTAssertTrue(text.contains("\"recent_messages\""))
        XCTAssertTrue(text.contains("\"app_vibe\""))
        XCTAssertFalse(text.lowercased().contains("name"))
    }
}
