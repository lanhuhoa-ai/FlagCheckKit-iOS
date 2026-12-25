import Foundation
import UIKit

/// Look and wording saved in the FlagCheck builder. Lets a partner restyle the agent without an app update.
struct RemoteConfig: Decodable, Sendable, Equatable {
    struct Theme: Decodable, Sendable, Equatable {
        /// "auto", "flagcheck" or "custom".
        var mode: String
        var accent: String?
        var background: String?
        var surface: String?
        /// "system", "light" or "dark".
        var colorScheme: String
        var cornerRadius: Int
    }

    var theme: Theme
    var agentTitle: String?
    var appVibe: String?
    var showsPoweredBy: Bool
    /// Nil until the partner has saved settings at least once. Unsaved settings never override code.
    var updatedAt: String?

    static func decode(_ data: Data) -> RemoteConfig? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(RemoteConfig.self, from: data)
    }
}

/// Keeps the last settings fetched, in memory and in UserDefaults, so the sheet opens instantly and offline.
/// The settings contain colors and labels only, nothing personal.
@MainActor
enum RemoteConfigStore {
    private static let cacheKey = "com.flagcheck.kit.remoteConfig.v1"
    private(set) static var current: RemoteConfig?
    private static var refreshTask: Task<Void, Never>?

    static func start(with configuration: FlagCheckAgent.Configuration) {
        current = UserDefaults.standard.data(forKey: cacheKey).flatMap(RemoteConfig.decode)
        refreshTask?.cancel()
        let client = APIClient(
            baseURL: configuration.options.baseURL,
            apiKey: configuration.apiKey,
            appIdentifier: Bundle.main.bundleIdentifier ?? "",
            sdkVersion: FlagCheckAgent.sdkVersion
        )
        refreshTask = Task {
            // A failed fetch is fine: the cached or coded settings stay in use.
            guard let data = try? await client.fetchConfigData(), !Task.isCancelled,
                  let fresh = RemoteConfig.decode(data) else { return }
            current = fresh
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    static func reset() {
        refreshTask?.cancel()
        refreshTask = nil
        current = nil
    }
}

extension FlagCheckAgent.Configuration {
    /// This configuration with the partner's saved settings laid over it.
    @MainActor
    func applyingSavedSettings() -> FlagCheckAgent.Configuration {
        guard options.usesSavedSettings, let saved = RemoteConfigStore.current, saved.updatedAt != nil else { return self }
        var result = self

        let style: UIUserInterfaceStyle?
        if saved.theme.colorScheme == "light" {
            style = .light
        } else if saved.theme.colorScheme == "dark" {
            style = .dark
        } else {
            style = nil
        }
        let radius = CGFloat(min(max(saved.theme.cornerRadius, 0), 28))

        switch saved.theme.mode {
        case "custom":
            if let accent = saved.theme.accent.flatMap(UIColor.init(flagCheckHex:)) {
                result.theme = .custom(
                    accent: accent,
                    background: saved.theme.background.flatMap(UIColor.init(flagCheckHex:)),
                    surface: saved.theme.surface.flatMap(UIColor.init(flagCheckHex:)),
                    interfaceStyle: style,
                    cornerRadius: radius,
                    fontDesign: theme.fontDesign
                )
            }
        case "flagcheck":
            var flagCheck = FlagCheckTheme.flagCheck
            flagCheck.cornerRadius = radius
            flagCheck.fontDesign = theme.fontDesign
            result.theme = flagCheck
        default:
            var auto = FlagCheckTheme.autoMatchParentApp
            auto.cornerRadius = radius
            auto.fontDesign = theme.fontDesign
            auto.interfaceStyleOverride = style
            result.theme = auto
        }

        if let title = saved.agentTitle, !title.isEmpty { result.options.agentTitle = title }
        if let vibe = saved.appVibe, !vibe.isEmpty { result.options.appVibe = vibe }
        result.options.showsPoweredBy = saved.showsPoweredBy
        return result
    }
}

extension UIColor {
    /// "#RRGGBB" to a color. Returns nil for anything else.
    convenience init?(flagCheckHex hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
