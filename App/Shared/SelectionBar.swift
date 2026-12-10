import SwiftUI

// Floating capsule with the selection total
struct SelectionBar: View {
  let bytes: Int64
  let partial: Bool
  let count: Int
  let isScanning: Bool
  let onReview: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Group {
        if count == 0 {
          Text("Selected: nothing yet")
        } else {
          Text("Selected: \(Formatting.approx(bytes, partial: partial))")
        }
      }
      .fontWeight(.semibold)
      .lineLimit(1)
      .layoutPriority(1)
      Group {
        if isScanning {
          Text("Cleaning opens when the scan finishes")
        } else if count > 0 {
          Text("\(count) items")
        }
      }
      .font(.callout)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      Spacer(minLength: 0)
      Button(action: onReview) {
        Text("Review & clean…").fontWeight(.semibold).padding(.horizontal, 6)
      }
      .glass(.prominentButton)
      .controlSize(.large)
      .disabled(isScanning || count == 0)
    }
    .padding(.leading, 22)
    .padding(.trailing, 9)
    .frame(height: 56)
    .frame(maxWidth: 600)
    .glass(.capsule)
    .accessibilityElement(children: .contain)
  }
}
