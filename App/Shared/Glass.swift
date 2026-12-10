import SwiftUI

enum GlassStyle {
  case button, prominentButton, capsule
}

// Liquid Glass on macOS 26, bordered or material below
private struct Glass: ViewModifier {
  let style: GlassStyle

  func body(content: Content) -> some View {
    if #available(macOS 26, *) {
      switch style {
      case .button: content.buttonStyle(.glass)
      case .prominentButton: content.buttonStyle(.glassProminent)
      case .capsule: content.glassEffect(.regular, in: .capsule)
      }
    } else {
      switch style {
      case .button: content.buttonStyle(.bordered)
      case .prominentButton: content.buttonStyle(.borderedProminent)
      case .capsule: content.background(.regularMaterial, in: .capsule)
      }
    }
  }
}

extension View {
  func glass(_ style: GlassStyle) -> some View {
    modifier(Glass(style: style))
  }
}
