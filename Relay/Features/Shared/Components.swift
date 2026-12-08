import SwiftUI

extension Color {
    /// "#rrggbb" from the server (label colours).
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x888888
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// A label pill using the server's light/dark colour pair.
struct LabelChip: View {
    let name: String
    let label: RelayLabel?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let bg = label.map { Color(hex: scheme == .dark ? $0.darkColor : $0.color) } ?? Color.secondary.opacity(0.15)
        let fg = label.map { Color(hex: scheme == .dark ? $0.darkTextColor : $0.textColor) } ?? Color.primary
        Text(name)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
            .foregroundStyle(fg)
    }
}

/// Horizontal progress toward a target ("1,240 / 2,000 kcal").
struct TargetBar: View {
    let title: String
    let value: Double
    let target: Double?
    let unitKey: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(target.map { "\(Fmt.num(value)) / \(Fmt.amount($0, key: unitKey))" } ?? Fmt.amount(value, key: unitKey))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let target, target > 0 {
                ProgressView(value: min(value, target), total: target)
                    .tint(value >= target ? .green : .accentColor)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Empty-state helper.
struct EmptyHint: View {
    let title: String
    let systemImage: String
    var message: String? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        }
    }
}

extension View {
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

let priorities = ["none", "low", "medium", "high", "urgent"]

func priorityColor(_ p: String) -> Color {
    switch p {
    case "urgent": return .red
    case "high": return .orange
    case "medium": return .yellow
    case "low": return .blue
    default: return .secondary
    }
}
