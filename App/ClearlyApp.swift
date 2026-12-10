import AppKit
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
    .commands { CommandGroup(replacing: .newItem) {} }

    // Filled in T21
    Settings { EmptyView() }
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = AppModel()

  // Cleaning carries on with the window closed
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    model.phase != .cleaning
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
        case .cleaning, .done: EmptyView()  // T20
        }
      }
      .navigationTitle("Clearly")
      .navigationDestination(for: AppModel.Route.self) { _ in
        Color.clear.navigationTitle("History")  // T20
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      model.refreshAccess()
      model.refreshDisk()
    }
  }
}
