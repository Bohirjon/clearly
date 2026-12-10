import Sparkle
import SwiftUI

struct SettingsView: View {
  let updater: SPUUpdater
  // Sparkle isn't observable; mirror and write back
  @State private var checksAutomatically: Bool

  init(updater: SPUUpdater) {
    self.updater = updater
    _checksAutomatically = State(initialValue: updater.automaticallyChecksForUpdates)
  }

  var body: some View {
    TabView {
      Form {
        Section {
          Toggle("Check for updates automatically", isOn: $checksAutomatically)
          LabeledContent("Clearly \(AppModel.appVersion)") {
            Button("Check for Updates…") { updater.checkForUpdates() }
          }
        } footer: {
          Text(
            "This is the only time Clearly connects to the internet. Turn it off to keep Clearly fully offline."
          )
          .font(.footnote)
          .foregroundStyle(.secondary)
        }
      }
      .formStyle(.grouped)
      .tabItem { Label("General", systemImage: "gearshape") }
    }
    .frame(width: 480)
    .onChange(of: checksAutomatically) { updater.automaticallyChecksForUpdates = $1 }
  }
}
