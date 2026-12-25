import Foundation

/// The request body. Built on the main actor from a `FlagCheckMatchContext`, after on-device scrubbing.
/// Note what is absent: the match's name and any identifier for the member.
struct AnalyzeRequest: Encodable, Sendable {
    struct Context: Encodable, Sendable {
        struct Prompt: Encodable, Sendable {
            let prompt: String
            let answer: String
        }

        struct Message: Encodable, Sendable {
            let sender: String
            let text: String
        }

        let statedIntent: String?
        let profilePrompts: [Prompt]
        let recentMessages: [Message]
        var screenshotBase64: String?
    }

    var matchContext: Context
    let appVibe: String?

    static let maxMessages = 60
    static let maxMessageCharacters = 2000
    /// Only the most recent messages that fit in this many characters are sent.
    static let maxConversationCharacters = 8000
    static let maxPrompts = 10
    static let maxPromptCharacters = 600
    static let maxIntentCharacters = 120
}

struct APIClient: Sendable {
    let baseURL: URL
    let apiKey: String
    let appIdentifier: String
    let sdkVersion: String

    /// No cache, no cookies, nothing written to disk.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 75
        return URLSession(configuration: configuration)
    }()

    func analyze(_ body: AnalyzeRequest) async throws -> FlagCheckResult {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/agent/analyze"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-Partner-API-Key")
        request.setValue(appIdentifier, forHTTPHeaderField: "X-FlagCheck-App-Id")
        request.setValue("ios/\(sdkVersion)", forHTTPHeaderField: "X-FlagCheck-SDK")

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        request.httpBody = try encoder.encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw FlagCheckError.offline
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard status == 200 else {
            let code = (try? decoder.decode(ErrorEnvelope.self, from: data))?.error.code ?? "http_\(status)"
            throw FlagCheckError.server(code: code, status: status)
        }
        do {
            return try decoder.decode(FlagCheckResult.self, from: data)
        } catch {
            throw FlagCheckError.server(code: "bad_response", status: status)
        }
    }

    /// The partner's saved look and wording, as raw JSON. Colors and labels only.
    func fetchConfigData() async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/config"))
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(apiKey, forHTTPHeaderField: "X-Partner-API-Key")
        request.setValue(appIdentifier, forHTTPHeaderField: "X-FlagCheck-App-Id")
        request.setValue("ios/\(sdkVersion)", forHTTPHeaderField: "X-FlagCheck-SDK")
        let (data, response) = try await Self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw FlagCheckError.server(code: "config_unavailable", status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return data
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
        }

        let error: Detail
    }
}
