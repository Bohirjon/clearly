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
            .disabled(!AppDelegate.updatesEnabled)
          LabeledContent("Clearly \(AppModel.appVersion)") {
            Button("Check for Updates…") { updater.checkForUpdates() }
              .disabled(!AppDelegate.updatesEnabled)
          }
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Text(
              "This is the only time Clearly connects to the internet. Turn it off to keep Clearly fully offline."
            )
            if !AppDelegate.updatesEnabled { Text("Updates are off in this build.") }
          }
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
