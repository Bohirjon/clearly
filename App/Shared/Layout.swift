import SwiftUI

extension View {
  // Solid content card
  func card(radius: CGFloat = 16) -> some View {
    background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.separator, lineWidth: 0.5))
  }
}

// Centres content, scrolls when the window is too short
struct CenteredScroll<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    GeometryReader { geo in
      ScrollView {
        content
          .padding(.horizontal, 32)
          .padding(.vertical, 40)
          .frame(maxWidth: .infinity, minHeight: geo.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }
}

struct HistoryButton: ToolbarContent {
  let model: AppModel

  var body: some ToolbarContent {
    ToolbarItem {
      Button {
        model.path.append(.history)
      } label: {
        Label("History", systemImage: "clock.arrow.circlepath")
      }
      .help("History")
    }
  }
}
