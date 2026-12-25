import SwiftUI
import UIKit

/// How the agent looks inside your app.
public struct FlagCheckTheme {
    enum Kind {
        case auto
        case fixed(accent: UIColor, background: UIColor?, surface: UIColor?, interfaceStyle: UIUserInterfaceStyle?)
    }

    let kind: Kind
    var cornerRadius: CGFloat = 20
    var fontDesign: Font.Design = .default
    /// Forces light or dark for the auto theme. Set from saved settings.
    var interfaceStyleOverride: UIUserInterfaceStyle?

    /// Picks up your app's tint color, light or dark appearance and system backgrounds automatically.
    public static var autoMatchParentApp: FlagCheckTheme { FlagCheckTheme(kind: .auto) }

    /// FlagCheck's own dark look.
    public static var flagCheck: FlagCheckTheme {
        FlagCheckTheme(kind: .fixed(
            accent: UIColor(red: 1.0, green: 0.36, blue: 0.52, alpha: 1),
            background: UIColor(red: 0.05, green: 0.05, blue: 0.09, alpha: 1),
            surface: UIColor(red: 0.11, green: 0.11, blue: 0.15, alpha: 1),
            interfaceStyle: .dark
        ))
    }

    /// Full control. Leave a color `nil` to keep the system default for it.
    public static func custom(
        accent: UIColor,
        background: UIColor? = nil,
        surface: UIColor? = nil,
        interfaceStyle: UIUserInterfaceStyle? = nil,
        cornerRadius: CGFloat = 20,
        fontDesign: Font.Design = .default
    ) -> FlagCheckTheme {
        var theme = FlagCheckTheme(kind: .fixed(accent: accent, background: background, surface: surface, interfaceStyle: interfaceStyle))
        theme.cornerRadius = cornerRadius
        theme.fontDesign = fontDesign
        return theme
    }

    @MainActor
    func resolved(matching presenter: UIViewController?) -> ResolvedTheme {
        switch kind {
        case .auto:
            let tint: UIColor? = presenter?.view.tintColor
            let style: UIUserInterfaceStyle? = interfaceStyleOverride ?? presenter.map { $0.traitCollection.userInterfaceStyle }
            return ResolvedTheme(
                accent: tint.map { Color(uiColor: $0) } ?? .accentColor,
                onAccent: tint.map { ResolvedTheme.readableColor(on: $0, style: style) } ?? .white,
                background: Color(uiColor: .systemGroupedBackground),
                surface: Color(uiColor: .secondarySystemGroupedBackground),
                interfaceStyle: style == .unspecified ? nil : style,
                cornerRadius: cornerRadius,
                fontDesign: fontDesign
            )
        case .fixed(let accent, let background, let surface, let interfaceStyle):
            return ResolvedTheme(
                accent: Color(uiColor: accent),
                onAccent: ResolvedTheme.readableColor(on: accent, style: interfaceStyle),
                background: Color(uiColor: background ?? .systemGroupedBackground),
                surface: Color(uiColor: surface ?? .secondarySystemGroupedBackground),
                interfaceStyle: interfaceStyle,
                cornerRadius: cornerRadius,
                fontDesign: fontDesign
            )
        }
    }
}

struct ResolvedTheme {
    let accent: Color
    let onAccent: Color
    let background: Color
    let surface: Color
    let interfaceStyle: UIUserInterfaceStyle?
    let cornerRadius: CGFloat
    let fontDesign: Font.Design

    let positive = Color(uiColor: .systemGreen)
    let caution = Color(uiColor: .systemOrange)
    let danger = Color(uiColor: .systemRed)

    func scoreColor(_ score: Int) -> Color {
        score >= 70 ? positive : (score >= 40 ? caution : danger)
    }

    /// Black or white, whichever reads better on the given color.
    @MainActor
    static func readableColor(on color: UIColor, style: UIUserInterfaceStyle?) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: style ?? .unspecified)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.6 ? .black : .white
    }
}
