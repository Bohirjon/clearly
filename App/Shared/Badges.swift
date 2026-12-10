import ClearlyCore
import SwiftUI

// Glyph + word, solid fill
struct SafetyBadge: View {
  let safety: Safety

  static func word(_ safety: Safety) -> String {
    switch safety {
    case .safe: String(localized: "SAFE")
    case .review: String(localized: "REVIEW")
    case .keep: String(localized: "KEEP")
    }
  }

  private var symbol: String {
    switch safety {
    case .safe: "checkmark"
    case .review: "eye"
    case .keep: "lock"
    }
  }

  private var colors: (bg: Color, fg: Color) {
    switch safety {
    case .safe: (Color(.safeBg), Color(.safeFg))
    case .review: (Color(.reviewBg), Color(.reviewFg))
    case .keep: (Color(.keepBg), Color(.keepFg))
    }
  }

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).font(.system(size: 9, weight: .heavy))
      Text(Self.word(safety))
    }
    .font(.system(size: 11, weight: .bold))
    .tracking(0.3)
    .lineLimit(1)
    .padding(.horizontal, 8)
    .frame(height: 20)
    .foregroundStyle(colors.fg)
    .background(colors.bg, in: .capsule)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Self.word(safety))
  }
}

// Icon + exact regrowth label
struct RegrowthLabel: View {
  let regrowth: Regrowth

  private var symbol: String {
    switch regrowth {
    case .regenerates: "arrow.clockwise.circle"
    case .redownloads: "arrow.down.circle"
    case .gone: "minus.circle"
    }
  }

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol).accessibilityHidden(true)
      Text(regrowth.label).lineLimit(1).truncationMode(.tail)
    }
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .combine)
  }
}
