import Foundation
import SwiftUI

// Shared building blocks. Screens compose these instead of styling views ad hoc.

// MARK: - Surfaces

extension View {
    /// A card: surface background, continuous corners, hairline edge. The standard container for a
    /// group of content on a canvas screen.
    func surfaceCard(padding: CGFloat = Theme.Space.l) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }

    /// A well inside a card (inputs, nested tiles).
    func raisedWell(padding: CGFloat = Theme.Space.m) -> some View {
        self
            .padding(padding)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous))
    }

    /// Lists and forms on the app's canvas with surface-coloured rows.
    func canvasList() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
    }

    /// Shows `error` in an alert and clears it when dismissed.
    func errorAlert(_ error: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error.wrappedValue ?? "")
        }
    }

    /// iOS-only inline navigation titles; a no-op elsewhere.
    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Decimal keyboard on iOS.
    @ViewBuilder func decimalKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    /// Grouped list style on iOS (inset elsewhere).
    @ViewBuilder func groupedList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }
}

// MARK: - Headers

/// The title above a card or group, in the serif voice: "Rhythms ········ 2 of 5  See all ›".
struct SectionHeader: View {
    let title: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Typo.sectionTitle)
            if let detail {
                Text(detail)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: Theme.Space.s)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(Theme.Typo.rowSubtitle.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, Theme.Space.xs)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Small uppercase label ("THIS WEEK").
struct Eyebrow: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text.uppercased())
            .font(Theme.Typo.eyebrow)
            .tracking(0.6)
            .foregroundStyle(tint)
    }
}

// MARK: - Icons and badges

/// A symbol on a soft tinted square: the app's one icon treatment.
struct IconBadge: View {
    enum Size { case small, regular, large }

    let symbol: String
    let tint: Color
    var size: Size = .regular

    init(_ symbol: String, tint: Color, size: Size = .regular) {
        self.symbol = symbol
        self.tint = tint
        self.size = size
    }

    init(_ kind: LifeKind, size: Size = .regular) {
        self.init(kind.symbol, tint: kind.tint, size: size)
    }

    private var side: CGFloat { Self.side(size) }

    static func side(_ size: Size) -> CGFloat {
        switch size {
        case .small: return 26
        case .regular: return 34
        case .large: return 48
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: side * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Who did something: "You" or the agent's name with a sparkle, in the agent colour.
struct ActorTag: View {
    let name: String
    let isAgent: Bool

    init(_ actor: ActorRef) {
        name = actor.name
        isAgent = actor.isAgent
    }

    init(name: String, isAgent: Bool) {
        self.name = name
        self.isAgent = isAgent
    }

    var body: some View {
        if isAgent {
            HStack(spacing: 3) {
                Image(systemName: "sparkles").imageScale(.small)
                Text(name).lineLimit(1)
            }
            .font(Theme.Typo.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.agent)
            .background(Theme.agent.opacity(0.12), in: Capsule())
            .accessibilityLabel("by \(name)")
        } else {
            Text("You")
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("by you")
        }
    }
}

/// A tinted capsule for counts and states ("Pending", "3").
struct Pill: View {
    let text: String
    var tint: Color = .secondary
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .font(Theme.Typo.caption.weight(.semibold))
        .monospacedDigit()
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .foregroundStyle(tint)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

/// A choice. Selected is filled with ink (paper text); unselected is a surface with a hairline.
/// `tint` colours the symbol only, so an area chip keeps its hue without competing with the ink.
struct Chip: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = .secondary
    var isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.xs) {
                if let symbol {
                    Image(systemName: symbol)
                        .imageScale(.small)
                        .foregroundStyle(isSelected ? Theme.canvas : tint)
                }
                Text(title)
            }
            .font(Theme.Typo.rowSubtitle.weight(.medium))
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .foregroundStyle(isSelected ? Theme.canvas : Theme.ink)
            .background(isSelected ? Theme.ink : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : Theme.hairline, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(Theme.animation, value: isSelected)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A label pill using the server's light/dark colour pair.
struct LabelChip: View {
    let name: String
    let label: RelayLabel?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let bg = label.map { Color(hex: scheme == .dark ? $0.darkColor : $0.color) } ?? Theme.raised
        let fg = label.map { Color(hex: scheme == .dark ? $0.darkTextColor : $0.textColor) } ?? Color.secondary
        Text(name)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
            .foregroundStyle(fg)
    }
}

extension Color {
    /// "#rrggbb" from the server (label colours).
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x888888
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

// MARK: - Rows

/// A divider between rows, inset to line up with the text after the icon badge.
struct RowDivider: View {
    var badge: IconBadge.Size = .regular

    var body: some View {
        Divider().padding(.leading, IconBadge.side(badge) + Theme.Space.m)
    }
}

/// The standard row: icon badge, title, subtitle, optional trailing content. Used for entries,
/// tasks, settings links — anything in a list.
struct RowView<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(symbol: String, tint: Color, title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol, tint: tint)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title)
                    .font(Theme.Typo.rowTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: Theme.Space.s)
            trailing()
        }
        .contentShape(Rectangle())
    }
}

extension RowView where Trailing == EmptyView {
    init(symbol: String, tint: Color, title: String, subtitle: String? = nil) {
        self.init(symbol: symbol, tint: tint, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A life-log entry: kind badge, title, summary, time and who logged it.
struct EntryRow: View {
    let entry: LogEntry
    var showTime = true

    var body: some View {
        RowView(symbol: entry.lifeKind.symbol, tint: entry.lifeKind.tint, title: entry.title, subtitle: entry.subtitle) {
            VStack(alignment: .trailing, spacing: 3) {
                if showTime {
                    Text(RelayDate.time(entry.occurredAt))
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if entry.createdBy.isAgent { ActorTag(entry.createdBy) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Empty and loading states

/// Centred icon, title, message and an optional action.
struct EmptyState: View {
    let symbol: String
    let title: String
    var message: String? = nil
    var tint: Color = .secondary
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.bottom, Theme.Space.xs)
            Text(title)
                .font(Theme.Typo.sectionTitle)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.relaySecondary)
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity)
    }
}

/// Kept for screens that still use the system empty view; prefer `EmptyState`.
struct EmptyHint: View {
    let title: String
    let systemImage: String
    var message: String? = nil

    var body: some View {
        EmptyState(symbol: systemImage, title: title, message: message)
    }
}

/// A full-width spinner placeholder for a card that's loading.
struct LoadingCard: View {
    var height: CGFloat = 120

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity, minHeight: height)
            .surfaceCard()
    }
}

// MARK: - Buttons

/// Ink capsule with paper text, full width: the one primary action on a screen or sheet.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
            .frame(maxWidth: .infinity)
            .foregroundStyle(Theme.canvas)
            .background(Theme.ink.opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.3), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Theme.animation, value: configuration.isPressed)
    }
}

/// Secondary actions. Without a tint: a raised capsule with ink text ("Write", "Set intention").
/// With an area tint it's a *quick button* ("+250 ml"); with `Theme.danger` it's destructive.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typo.rowSubtitle.weight(.semibold))
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .frame(minHeight: 36)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .foregroundStyle(tint ?? Theme.ink)
            .background(fill(pressed: configuration.isPressed), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.animation, value: configuration.isPressed)
    }

    private func fill(pressed: Bool) -> Color {
        if let tint { return tint.opacity(pressed ? 0.22 : 0.13) }
        return pressed ? Theme.hairline : Theme.raised
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var relayPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var relaySecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static func relaySecondary(fullWidth: Bool) -> SecondaryButtonStyle {
        SecondaryButtonStyle(tint: nil, fullWidth: fullWidth)
    }
    static func relaySecondary(_ tint: Color, fullWidth: Bool = false) -> SecondaryButtonStyle {
        SecondaryButtonStyle(tint: tint, fullWidth: fullWidth)
    }
}

/// Runs an async action with a spinner and routes errors to an alert binding.
struct AsyncButton<LabelView: View>: View {
    var role: ButtonRole? = nil
    let action: () async throws -> Void
    @Binding var error: String?
    @ViewBuilder let label: () -> LabelView
    @State private var running = false

    var body: some View {
        Button(role: role) {
            running = true
            Task {
                defer { running = false }
                do { try await action() } catch { self.error = error.localizedDescription }
            }
        } label: {
            if running { ProgressView() } else { label() }
        }
        .disabled(running)
    }
}

// MARK: - Tasks

let priorities = ["none", "low", "medium", "high", "urgent"]

func priorityColor(_ p: String) -> Color {
    switch p {
    case "urgent": return Theme.danger
    case "high": return Theme.warning
    case "medium": return Theme.ochre
    case "low": return Theme.lake
    default: return .secondary
    }
}
