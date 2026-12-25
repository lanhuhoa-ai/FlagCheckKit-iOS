import Foundation
import UIKit

@MainActor
final class AgentViewModel: ObservableObject {
    enum Phase: Equatable {
        case consent
        case working(String)
        case result(FlagCheckResult)
        case failed(message: String, canRetry: Bool, code: String)
    }

    @Published private(set) var phase: Phase

    let title: String
    let matchName: String?
    let showsPoweredBy: Bool

    private let configuration: FlagCheckAgent.Configuration
    private let context: FlagCheckMatchContext
    private var task: Task<Void, Never>?
    var onEvent: (@MainActor (FlagCheckEvent) -> Void)?

    private static let consentKey = "com.flagcheck.kit.aiConsent.v1"

    init(configuration: FlagCheckAgent.Configuration, context: FlagCheckMatchContext) {
        self.configuration = configuration
        self.context = context
        title = configuration.options.agentTitle
        let name = context.matchFirstName?.trimmingCharacters(in: .whitespacesAndNewlines)
        matchName = (name?.isEmpty == false) ? name : nil
        showsPoweredBy = configuration.options.showsPoweredBy
        let needsConsent = configuration.options.showsConsentNotice
            && !UserDefaults.standard.bool(forKey: Self.consentKey)
        phase = needsConsent ? .consent : .working("Getting ready…")
    }

    /// Called when the sheet appears.
    func begin() {
        if case .working = phase, task == nil { start() }
    }

    func acceptConsent() {
        UserDefaults.standard.set(true, forKey: Self.consentKey)
        start()
    }

    func retry() {
        start()
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func start() {
        task?.cancel()
        phase = .working("Protecting personal details…")
        task = Task { [weak self] in
            await self?.run()
        }
    }

    private func run() async {
        do {
            var request = buildRequest()
            if let image = context.screenshotImage {
                // PNG keeps the screenshot exact for text recognition. Redaction happens off the main thread.
                guard let data = image.pngData() ?? image.jpegData(compressionQuality: 0.95) else {
                    throw FlagCheckError.redactionFailed
                }
                let redacted = try await PrivacyShield.redact(imageData: data)
                request.matchContext.screenshotBase64 = redacted.base64EncodedString()
            }
            guard !request.matchContext.recentMessages.isEmpty || request.matchContext.screenshotBase64 != nil else {
                throw FlagCheckError.nothingToAnalyze
            }
            try Task.checkCancellation()
            phase = .working("Reading the conversation…")

            let client = APIClient(
                baseURL: configuration.options.baseURL,
                apiKey: configuration.apiKey,
                appIdentifier: Bundle.main.bundleIdentifier ?? "",
                sdkVersion: FlagCheckAgent.sdkVersion
            )
            let result = try await client.analyze(request)
            try Task.checkCancellation()
            phase = .result(result)
            onEvent?(.analysisCompleted(compatibilityScore: result.compatibilityPulse.score))
        } catch is CancellationError {
            // The sheet was closed. Nothing to show.
        } catch let error as FlagCheckError {
            phase = .failed(message: error.message, canRetry: error.isRetryable, code: error.code)
            onEvent?(.failed(code: error.code))
        } catch {
            phase = .failed(message: FlagCheckError.server(code: "unknown", status: 0).message, canRetry: true, code: "unknown")
            onEvent?(.failed(code: "unknown"))
        }
    }

    /// Scrubs identifiers from every piece of text on the device and applies the API's size limits.
    private func buildRequest() -> AnalyzeRequest {
        let detector = PIIDetector()
        func clean(_ text: String, limit: Int) -> String {
            detector.scrub(String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit)))
        }

        let allMessages = context.recentMessages
            .suffix(AnalyzeRequest.maxMessages)
            .map { AnalyzeRequest.Context.Message(
                sender: $0.sender == .me ? "user" : "match",
                text: clean($0.text, limit: AnalyzeRequest.maxMessageCharacters)
            ) }
            .filter { !$0.text.isEmpty }

        // Walk back from the newest message and keep as many as fit. The newest one is always kept.
        var messages: [AnalyzeRequest.Context.Message] = []
        var total = 0
        for message in allMessages.reversed() {
            total += message.text.count
            if total > AnalyzeRequest.maxConversationCharacters, !messages.isEmpty { break }
            messages.append(message)
        }
        messages.reverse()

        let prompts = context.profilePrompts
            .prefix(AnalyzeRequest.maxPrompts)
            .map { AnalyzeRequest.Context.Prompt(
                prompt: clean($0.prompt, limit: AnalyzeRequest.maxPromptCharacters),
                answer: clean($0.answer, limit: AnalyzeRequest.maxPromptCharacters)
            ) }
            .filter { !$0.answer.isEmpty }

        let intent = context.statedIntent.map { clean($0, limit: AnalyzeRequest.maxIntentCharacters) }

        return AnalyzeRequest(
            matchContext: .init(
                statedIntent: (intent?.isEmpty == false) ? intent : nil,
                profilePrompts: Array(prompts),
                recentMessages: messages,
                screenshotBase64: nil
            ),
            appVibe: configuration.options.appVibe.map { String($0.prefix(200)) }
        )
    }
}
