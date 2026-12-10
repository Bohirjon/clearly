import SwiftUI

struct HomeView: View {
  let model: AppModel

  var body: some View {
    CenteredScroll {
      VStack(spacing: 20) {
        DiskCard(disk: model.disk)
        VStack(spacing: 12) {
          Button {
            model.startScan()
          } label: {
            Text("Scan").fontWeight(.semibold).frame(minWidth: 120)
          }
          .glass(.prominentButton)
          .controlSize(.extraLarge)
          .keyboardShortcut(.defaultAction)
          Text(
            "Clearly looks through developer tools, caches, apps you don’t use, leftovers and downloads. Nothing is deleted until you’ve reviewed it."
          )
          .font(.callout)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 420)
        .padding(.top, 10)
        if let last = model.history.lastCleanup {
          HStack(spacing: 4) {
            Group {
              Text(
                "Last cleanup: \(last.date.formatted(date: .long, time: .omitted)) · freed \(Formatting.approx(last.freedBytes, partial: false))"
              )
              Text(verbatim: "·").accessibilityHidden(true)
            }
            .foregroundStyle(.secondary)
            Button("See history") { model.path.append(.history) }
              .buttonStyle(.link)
          }
          .font(.callout)
        }
      }
    }
    .navigationSubtitle("Ready to scan")
    .toolbar { HistoryButton(model: model) }
  }
}
