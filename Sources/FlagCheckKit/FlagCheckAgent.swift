import SwiftUI
import UIKit

/// The whole public surface of the SDK.
///
/// ```swift
/// FlagCheckAgent.configure(apiKey: "fc_live_...", theme: .autoMatchParentApp)
/// FlagCheckAgent.present(from: self, matchContext: context) { reply in
///     chatInputBar.text = reply
/// }
/// ```
@MainActor
public enum FlagCheckAgent {
    public static let sdkVersion = "1.0.0"

    struct Configuration {
        var apiKey: String
        var theme: FlagCheckTheme
        var options: FlagCheckOptions
    }

    static var configuration: Configuration?

    /// Call once, for example in `application(_:didFinishLaunchingWithOptions:)`.
    public static func configure(
        apiKey: String,
        theme: FlagCheckTheme = .autoMatchParentApp,
        options: FlagCheckOptions = FlagCheckOptions()
    ) {
        let new = Configuration(apiKey: apiKey, theme: theme, options: options)
        configuration = new
        if options.usesSavedSettings {
            RemoteConfigStore.start(with: new)
        } else {
            RemoteConfigStore.reset()
        }
    }

    /// The configuration in effect: what was passed to `configure`, with any settings saved in the
    /// FlagCheck builder laid over it.
    static var effectiveConfiguration: Configuration? {
        configuration?.applyingSavedSettings()
    }

    /// Presents the agent as a sheet over `viewController`.
    /// - Parameters:
    ///   - onInsertReply: Called with the reply the member chose. Put it in your chat input bar.
    ///     The sheet dismisses itself right after.
    ///   - onEvent: Optional, content-free lifecycle events for your own analytics.
    public static func present(
        from viewController: UIViewController,
        matchContext: FlagCheckMatchContext,
        onInsertReply: @escaping @MainActor (String) -> Void,
        onEvent: (@MainActor (FlagCheckEvent) -> Void)? = nil
    ) {
        guard let configuration = effectiveConfiguration else {
            assertionFailure("Call FlagCheckAgent.configure(apiKey:) before present(from:matchContext:).")
            return
        }
        let theme = configuration.theme.resolved(matching: viewController)
        let root = AgentRootView(
            configuration: configuration,
            context: matchContext,
            theme: theme,
            onInsertReply: onInsertReply,
            onEvent: onEvent
        )
        let host = UIHostingController(rootView: root)
        host.modalPresentationStyle = .pageSheet
        host.view.tintColor = UIColor(theme.accent)
        if let style = theme.interfaceStyle {
            host.overrideUserInterfaceStyle = style
        }
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        viewController.present(host, animated: true)
    }
}

/// SwiftUI entry point. Use inside your own `.sheet`, or use `.flagCheckAgent(...)`.
public struct FlagCheckAgentView: View {
    private let matchContext: FlagCheckMatchContext
    private let onInsertReply: @MainActor (String) -> Void
    private let onEvent: (@MainActor (FlagCheckEvent) -> Void)?

    public init(
        matchContext: FlagCheckMatchContext,
        onInsertReply: @escaping @MainActor (String) -> Void,
        onEvent: (@MainActor (FlagCheckEvent) -> Void)? = nil
    ) {
        self.matchContext = matchContext
        self.onInsertReply = onInsertReply
        self.onEvent = onEvent
    }

    public var body: some View {
        if let configuration = FlagCheckAgent.effectiveConfiguration {
            AgentRootView(
                configuration: configuration,
                context: matchContext,
                theme: configuration.theme.resolved(matching: nil),
                onInsertReply: onInsertReply,
                onEvent: onEvent
            )
        } else {
            Text("FlagCheckAgent.configure(apiKey:) has not been called.")
                .padding()
        }
    }
}

public extension View {
    /// Presents the agent as a sheet from SwiftUI.
    func flagCheckAgent(
        isPresented: Binding<Bool>,
        matchContext: FlagCheckMatchContext,
        onInsertReply: @escaping @MainActor (String) -> Void,
        onEvent: (@MainActor (FlagCheckEvent) -> Void)? = nil
    ) -> some View {
        sheet(isPresented: isPresented) {
            FlagCheckAgentView(matchContext: matchContext, onInsertReply: onInsertReply, onEvent: onEvent)
        }
    }
}

/// Optional settings. The defaults are right for most apps.
public struct FlagCheckOptions {
    /// Your FlagCheck API endpoint. Change only if FlagCheck gave you a dedicated host,
    /// or you proxy requests through your own backend to keep the API key off the device.
    public var baseURL: URL
    /// A short description of your app's voice, used to tune reply suggestions,
    /// for example "Thoughtful and a little witty. Never crude."
    public var appVibe: String?
    /// Title shown at the top of the sheet. Rename it to fit your premium tier.
    public var agentTitle: String
    /// Show the built-in one-time notice explaining AI processing. Turn off only if your own
    /// onboarding already collects this consent.
    public var showsConsentNotice: Bool
    /// Show the small "Powered by FlagCheck" line in the footer.
    public var showsPoweredBy: Bool
    /// Use the look and wording saved in the FlagCheck builder for your account. Saved settings override
    /// the theme and options set in code, so you can restyle the agent without an app update.
    public var usesSavedSettings: Bool

    public init(
        baseURL: URL = URL(string: "https://flagcheck-agent-api.lanhuhoa.workers.dev")!,
        appVibe: String? = nil,
        agentTitle: String = "Relationship Agent",
        showsConsentNotice: Bool = true,
        showsPoweredBy: Bool = true,
        usesSavedSettings: Bool = true
    ) {
        self.baseURL = baseURL
        self.appVibe = appVibe
        self.agentTitle = agentTitle
        self.showsConsentNotice = showsConsentNotice
        self.showsPoweredBy = showsPoweredBy
        self.usesSavedSettings = usesSavedSettings
    }
}

/// Lifecycle events for your analytics. They never contain message or profile content.
public enum FlagCheckEvent: Sendable, Equatable {
    case presented
    case analysisCompleted(compatibilityScore: Int)
    case replyInserted(style: String)
    case failed(code: String)
    case dismissed
}
