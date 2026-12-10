import AppKit
import Sparkle
import SwiftUI

@main
struct ClearlyApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    Window("Clearly", id: "main") {
      RootView(model: delegate.model)
        .frame(minWidth: 720, minHeight: 520)
    }
    .defaultSize(width: 900, height: 640)
    .windowResizability(.contentMinSize)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(after: .appInfo) {
        Button("Check for Updates…") { delegate.updater.updater.checkForUpdates() }
          .disabled(!AppDelegate.updatesEnabled)
      }
      CommandGroup(replacing: .help) {
        Button("Copy Diagnostics") { delegate.model.copyDiagnostics() }
      }
    }

    Settings { SettingsView(updater: delegate.updater.updater) }
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = AppModel()
  // Off while SUPublicEDKey is missing or the placeholder
  static let updatesEnabled: Bool = {
    let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
    return !key.isEmpty && key != "REPLACE_WITH_generate_keys_PUBLIC_KEY"
  }()
  // Daily check per Info.plist
  let updater = SPUStandardUpdaterController(
    startingUpdater: updatesEnabled, updaterDelegate: nil, userDriverDelegate: nil)

  // Cleaning carries on with the window closed
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    model.phase != .cleaning
  }

  // Not in the view: cleaning runs with the window closed
  func applicationDidBecomeActive(_ notification: Notification) {
    model.refreshAccess()
    model.refreshDisk()
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    model.phase == .cleaning ? .terminateCancel : .terminateNow
  }
}

private struct RootView: View {
  @Bindable var model: AppModel

  var body: some View {
    NavigationStack(path: $model.path) {
      Group {
        switch model.phase {
        case .onboarding: FullDiskAccessView(model: model)
        case .idle: HomeView(model: model)
        case .scanning, .results: ResultsView(model: model)
        case .cleaning: CleaningView(clean: model.clean)
        case .done: DoneView(model: model)
        }
      }
      .navigationTitle("Clearly")
      .navigationDestination(for: AppModel.Route.self) { _ in
        HistoryView(history: model.history)
      }
    }
  }
}
