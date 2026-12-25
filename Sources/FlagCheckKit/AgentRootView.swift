import SwiftUI
import UIKit

struct AgentRootView: View {
    @StateObject private var model: AgentViewModel
    @Environment(\.dismiss) private var dismiss

    let theme: ResolvedTheme
    let onInsertReply: @MainActor (String) -> Void
    let onEvent: (@MainActor (FlagCheckEvent) -> Void)?

    init(
        configuration: FlagCheckAgent.Configuration,
        context: FlagCheckMatchContext,
        theme: ResolvedTheme,
        onInsertReply: @escaping @MainActor (String) -> Void,
        onEvent: (@MainActor (FlagCheckEvent) -> Void)?
    ) {
        _model = StateObject(wrappedValue: AgentViewModel(configuration: configuration, context: context))
        self.theme = theme
        self.onInsertReply = onInsertReply
        self.onEvent = onEvent
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            content
        }
        .background(theme.background.ignoresSafeArea())
        .tint(theme.accent)
        .modifier(FontDesignModifier(design: theme.fontDesign))
        .onAppear {
            model.onEvent = onEvent
            onEvent?(.presented)
            model.begin()
        }
        .onDisappear {
            model.cancel()
            onEvent?(.dismissed)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.headline)
                if let name = model.matchName {
                    Text("Your conversation with \(name)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Close") { dismiss() }
                .font(.body.weight(.medium))
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .consent:
            ConsentView(theme: theme, onAccept: { model.acceptConsent() }, onDecline: { dismiss() })
        case .working(let caption):
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text(caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        case .failed(let message, let canRetry, _):
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.bubble")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text(message)
                    .multilineTextAlignment(.center)
                if canRetry {
                    PrimaryButton(title: "Try Again", theme: theme, action: { model.retry() })
                        .frame(maxWidth: 240)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .result(let result):
            ResultView(result: result, theme: theme, showsPoweredBy: model.showsPoweredBy) { reply in
                onInsertReply(reply.text)
                onEvent?(.replyInserted(style: reply.style))
                dismiss()
            }
        }
    }
}

// MARK: - Consent

private struct ConsentView: View {
    let theme: ResolvedTheme
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 44))
                    .foregroundStyle(theme.accent)
                Text("Before we look at this chat")
                    .font(.title2.bold())
                Text("To give you a second opinion, this conversation and the profile answers shown to you are sent to an AI model for analysis.")
                VStack(alignment: .leading, spacing: 12) {
                    Point(icon: "eye.slash", text: "Phone numbers, emails, links and @handles are removed on your phone first.", theme: theme)
                    Point(icon: "person.crop.circle.badge.xmark", text: "Your name and your match's name are not sent.", theme: theme)
                    Point(icon: "trash", text: "The conversation is analyzed and then discarded. It is not stored by the agent.", theme: theme)
                    Point(icon: "sparkles", text: "The result is AI-generated and can be wrong. Treat it as one perspective.", theme: theme)
                }
                .padding(16)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous))
                PrimaryButton(title: "Agree and Continue", theme: theme, action: onAccept)
                Button("Not Now", action: onDecline)
                    .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
    }

    private struct Point: View {
        let icon: String
        let text: String
        let theme: ResolvedTheme

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(theme.accent)
                    .frame(width: 24)
                Text(text).font(.subheadline)
            }
        }
    }
}

// MARK: - Result

private struct ResultView: View {
    let result: FlagCheckResult
    let theme: ResolvedTheme
    let showsPoweredBy: Bool
    let onUse: (FlagCheckResult.Reply) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pulse
                if let note = result.safetyNote {
                    Card(theme: theme, tint: theme.danger) {
                        Label("Safety", systemImage: "exclamationmark.shield.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(theme.danger)
                        Text(note).font(.subheadline)
                    }
                }
                consistency
                if !result.greenFlags.isEmpty {
                    SectionTitle("What's working")
                    ForEach(result.greenFlags) { flag in
                        FlagCard(label: flag.title, quote: flag.evidenceQuote, detail: flag.whyItMatters, color: theme.positive, theme: theme)
                    }
                }
                if !result.yellowOrRedFlags.isEmpty {
                    SectionTitle("Worth a closer look")
                    ForEach(result.yellowOrRedFlags) { flag in
                        FlagCard(
                            label: Self.title(for: flag.category),
                            quote: flag.evidenceQuote,
                            detail: flag.explanation,
                            color: flag.isRed ? theme.danger : theme.caution,
                            theme: theme
                        )
                    }
                }
                SectionTitle("Ways to reply")
                ForEach(result.intentionalReplySuggestions) { reply in
                    ReplyCard(reply: reply, theme: theme) { onUse(reply) }
                }
                Text("AI-generated from this conversation only. It can be wrong and is not a judgment of anyone's character." + (showsPoweredBy ? "\nPowered by FlagCheck" : ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(20)
        }
    }

    private var pulse: some View {
        let score = result.compatibilityPulse.score
        let color = theme.scoreColor(score)
        return Card(theme: theme) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(color.opacity(0.18), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: CGFloat(score) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(score)").font(.title2.bold()).foregroundStyle(color)
                }
                .frame(width: 76, height: 76)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Compatibility Pulse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(result.compatibilityPulse.headline)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Compatibility Pulse \(score) out of 100. \(result.compatibilityPulse.headline)")
        }
    }

    private var consistency: some View {
        let info = result.profileVsChatConsistency
        let (label, color): (String, Color) = switch info.alignment {
        case "aligned": ("Matches what they say they want", theme.positive)
        case "mixed": ("Partly matches what they say they want", theme.caution)
        case "misaligned": ("Doesn't match what they say they want", theme.danger)
        default: ("Too early to tell", Color.secondary)
        }
        return Card(theme: theme) {
            if let intent = info.statedIntent, !intent.isEmpty {
                Text("Looking for: \(intent)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(label).font(.subheadline.bold()).foregroundStyle(color)
            Text(info.summary).font(.subheadline)
        }
    }

    private static func title(for category: String) -> String {
        switch category {
        case "love_bombing": "Love bombing"
        case "breadcrumbing": "Breadcrumbing"
        case "emotional_unavailability": "Emotionally unavailable"
        case "low_effort": "Low effort"
        case "boundary_pushing": "Pushing a boundary"
        case "pressure_or_urgency": "Pressure or urgency"
        case "inconsistency": "Inconsistent"
        case "disrespect": "Disrespect"
        case "scam_or_catfish": "Possible scam signal"
        default: "Worth noticing"
        }
    }
}

// MARK: - Building blocks

private struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.title3.bold())
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct Card<Content: View>: View {
    let theme: ResolvedTheme
    let tint: Color?
    let content: Content

    init(theme: ResolvedTheme, tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.theme = theme
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                    .fill(theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                    .stroke((tint ?? .clear).opacity(0.5), lineWidth: 1)
            )
    }
}

private struct FlagCard: View {
    let label: String
    let quote: String
    let detail: String
    let color: Color
    let theme: ResolvedTheme

    var body: some View {
        Card(theme: theme) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(label).font(.subheadline.bold()).foregroundStyle(color)
            }
            Text("“\(quote)”").font(.body.italic())
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct ReplyCard: View {
    let reply: FlagCheckResult.Reply
    let theme: ResolvedTheme
    let onUse: () -> Void

    var body: some View {
        Card(theme: theme) {
            Text(reply.style)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .textCase(.uppercase)
            Text(reply.text)
                .font(.body)
                .textSelection(.enabled)
            HStack(spacing: 12) {
                PrimaryButton(title: "Use This Reply", theme: theme, action: onUse)
                Button {
                    UIPasteboard.general.string = reply.text
                } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Copy reply")
            }
            .padding(.top, 4)
        }
    }
}

private struct PrimaryButton: View {
    let title: String
    let theme: ResolvedTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(theme.onAccent)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: min(theme.cornerRadius, 14), style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// `fontDesign` needs iOS 16.1. On 16.0 the system design is used.
private struct FontDesignModifier: ViewModifier {
    let design: Font.Design

    func body(content: Content) -> some View {
        if #available(iOS 16.1, *) {
            content.fontDesign(design)
        } else {
            content
        }
    }
}
