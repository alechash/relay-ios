import SwiftUI

// Progress and stat visuals: bars and tiles (no rings or gauges; see DESIGN.md). All take a
// LifeKind tint so the same measure always has the same hue on Today, in Trends and in Days.

/// A rounded horizontal bar (0…1).
struct ProgressCapsule: View {
    let progress: Double
    var tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule().fill(tint)
                    .frame(width: max(height, geo.size.width * max(0, min(progress, 1))))
                    .opacity(progress > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(Theme.animation, value: progress)
        .accessibilityHidden(true)
    }
}

/// Labelled progress toward a target ("Protein ······ 84 / 140 g").
struct TargetBar: View {
    let title: String
    let value: Double
    let target: Double?
    let unitKey: String
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Theme.Typo.rowSubtitle.weight(.medium))
                Spacer()
                HStack(spacing: 0) {
                    if let target {
                        Text(Fmt.num(value)).foregroundStyle(.primary)
                        Text(" / \(Fmt.amount(target, key: unitKey))").foregroundStyle(.secondary)
                    } else {
                        Text(Fmt.amount(value, key: unitKey)).foregroundStyle(.primary)
                    }
                }
                .font(Theme.Typo.rowSubtitle)
                .monospacedDigit()
            }
            if let target, target > 0 {
                ProgressCapsule(progress: value / target, tint: value >= target ? Theme.positive : tint)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A compact stat: eyebrow title, big number, unit and a caption. Lay out 2–3 in a row.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String? = nil
    var caption: String? = nil
    var symbol: String? = nil
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                if let symbol {
                    Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(tint)
                }
                Eyebrow(text: title)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(Theme.Typo.figure)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit).font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            }
            if let caption {
                Text(caption)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedWell()
        .accessibilityElement(children: .combine)
    }
}

/// "+4%" / "−1.2 kg" change indicator.
struct DeltaLabel: View {
    let delta: Double
    var unit: String = ""
    /// Whether going up is good (moss) or not (ember). nil = neutral.
    var upIsGood: Bool? = true

    var body: some View {
        let up = delta > 0
        let color: Color = delta == 0 || upIsGood == nil ? .secondary : (up == upIsGood! ? Theme.positive : Theme.warning)
        HStack(spacing: 2) {
            Image(systemName: delta == 0 ? "equal" : (up ? "arrow.up.right" : "arrow.down.right"))
                .imageScale(.small)
            Text((up ? "+" : "") + Fmt.num(delta) + (unit.isEmpty ? "" : " \(unit)"))
        }
        .font(Theme.Typo.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(color)
    }
}
