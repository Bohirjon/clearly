import SwiftUI

struct FullDiskAccessView: View {
  let model: AppModel

  var body: some View {
    CenteredScroll {
      VStack(spacing: 22) {
        AppIcon(size: 84)
        VStack(spacing: 10) {
          Text("Let Clearly see your whole disk")
            .font(.title.bold())
            .accessibilityAddTraits(.isHeader)
          Text(
            "Clearly needs Full Disk Access to find caches, app leftovers and backups in protected folders. It only reads file names and sizes, and never deletes anything without asking."
          )
          .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        SettingsMock()
        Label {
          Text(
            "Clearly only connects to the internet to check for updates. You can turn that off in Settings."
          )
        } icon: {
          Image(systemName: "globe")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: 420, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 12) {
          Button("Continue without") { model.finishOnboarding() }
            .buttonStyle(.bordered)
          Button("Open System Settings") { model.openFullDiskAccessSettings() }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
      }
      .frame(maxWidth: 480)
    }
  }
}

// Picture of the System Settings switch; not interactive
private struct SettingsMock: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("System Settings › Privacy & Security › **Full Disk Access**")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
      HStack(spacing: 10) {
        AppIcon(size: 22)
        Text("Clearly")
        Spacer()
        Toggle("Clearly", isOn: .constant(true))
          .toggleStyle(.switch)
          .labelsHidden()
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(.fill.quaternary, in: .rect(cornerRadius: 10))
      .padding(.horizontal, 8)
      .padding(.bottom, 8)
      Text("Turn on the switch next to Clearly, then come back here.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
    .frame(maxWidth: 380, alignment: .leading)
    .card()
    .accessibilityElement(children: .combine)
  }
}

private struct AppIcon: View {
  let size: CGFloat

  var body: some View {
    Image(nsImage: NSApplication.shared.applicationIconImage)
      .resizable()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
