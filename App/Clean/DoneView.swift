import ClearlyCleaning
import ClearlyCore
import SwiftUI

// Result of a cleanup, with Trash and follow-up actions
struct DoneView: View {
  let model: AppModel

  @State private var confirmingEmpty = false
  @State private var isEmptying = false
  @State private var emptyError: String?

  private var clean: CleanModel { model.clean }
  private var trashedURLs: [URL] { clean.report?.trashedURLs ?? [] }

  var body: some View {
    let failed = outcomes { if case .failed(let message) = $0 { message } else { nil } }
    let skipped = outcomes { if case .skipped(let reason) = $0 { reason } else { nil } }
    ScrollView {
      VStack(spacing: 14) {
        headline
        CompactDiskCard(disk: model.disk)
        if !trashedURLs.isEmpty && !clean.trashEmptied { trashCard }
        appsCard
        if !skipped.isEmpty {
          OutcomeList(title: "Skipped (\(skipped.count))", rows: skipped)
        }
        if !failed.isEmpty {
          OutcomeList(title: "Couldn’t clean (\(failed.count))", rows: failed)
          if !model.hasFullDiskAccess {
            Button("Grant Full Disk Access…", action: model.openFullDiskAccessSettings)
              .glass(.button)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 16)
      .frame(maxWidth: 1000)
      .frame(maxWidth: .infinity)
    }
    .safeAreaInset(edge: .bottom) { footer }
    .navigationSubtitle("Cleanup finished")
    .toolbar {
      ToolbarItem {
        Button {
          model.startScan()
        } label: {
          Label("Scan again", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
        }
      }
      HistoryButton(model: model)
    }
    // C5: emptying the Trash can't be undone
    .confirmationDialog(
      "Delete these \(trashedURLs.count) items permanently?", isPresented: $confirmingEmpty,
      titleVisibility: .visible
    ) {
      Button("Empty from Trash", action: emptyTrash)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("You can’t undo this.")
    }
    .alert(
      "Couldn’t empty from Trash",
      isPresented: Binding(get: { emptyError != nil }, set: { if !$0 { emptyError = nil } }),
      presenting: emptyError
    ) { _ in
      Button("OK") {}
    } message: { message in
      Text(message)
    }
  }

  // Findings with the given outcome, paired with its note
  private func outcomes(_ note: (CleanOutcome) -> String?) -> [(Finding, String)] {
    clean.items.compactMap { finding in
      clean.outcomes[finding.id].flatMap(note).map { (finding, $0) }
    }
  }

  private var headline: some View {
    let freed = max(0, clean.freedAfterTrash)
    let cleaned = clean.items.count(where: {
      if case .cleaned = clean.outcomes[$0.id] { true } else { false }
    })
    return HStack(spacing: 16) {
      Image(systemName: "checkmark.circle")
        .font(.system(size: 42, weight: .light))
        .foregroundStyle(.tint)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Group {
          if freed < 1_000_000 && !trashedURLs.isEmpty {
            Text("Cleanup finished")
          } else {
            Text("Freed about \(Formatting.size(freed))")
          }
        }
        .font(.largeTitle.bold())
        .accessibilityAddTraits(.isHeader)
        Text(
          "\(cleaned) of \(clean.items.count) items cleaned. \(model.disk.name) now has \(Formatting.size(model.disk.freeBytes)) free."
        )
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 8)
    .accessibilityElement(children: .combine)
  }

  private var trashCard: some View {
    HStack(spacing: 14) {
      Image(systemName: "trash")
        .font(.title2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text("About \(Formatting.size(clean.trashedBytes)) is in the Trash").fontWeight(.semibold)
        Text(
          "\(trashedURLs.count) items went to the Trash. Empty them from Trash to get that space back."
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button("Empty these from Trash") { confirmingEmpty = true }
        .glass(.button)
        .disabled(isEmptying)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
    .card()
    .accessibilityElement(children: .contain)
  }

  // Removed apps may leave files behind
  @ViewBuilder private var appsCard: some View {
    let apps = clean.trashedFindings.filter { $0.category == .apps }.map(\.title)
    if !apps.isEmpty {
      let names = ListFormatter.localizedString(byJoining: apps)
      HStack(spacing: 14) {
        Image(systemName: "square.grid.2x2")
          .font(.title3)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Group {
          if apps.count == 1 {
            Text("\(names) was removed. Scan again to find what \(names) left behind.")
          } else {
            Text("\(names) were removed. Scan again to find what they left behind.")
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        Button("Scan again", action: model.startScan).glass(.button)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 14)
      .card()
      .accessibilityElement(children: .contain)
    }
  }

  private var footer: some View {
    HStack {
      Button("See all cleanups") { model.path.append(.history) }
        .buttonStyle(.link)
      Spacer()
      Button {
        model.phase = .idle
      } label: {
        Text("Done").frame(minWidth: 60)
      }
      .glass(.prominentButton)
      .controlSize(.large)
      .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
    .frame(maxWidth: 1000)
    .frame(maxWidth: .infinity)
    .background(.bar)
  }

  private func emptyTrash() {
    isEmptying = true
    Task {
      do {
        try await clean.emptyTrashedItems()
      } catch {
        emptyError = error.localizedDescription
      }
      model.refreshDisk()
      await model.history.reload()
      isEmptying = false
    }
  }
}

// Title, note and size per finding
private struct OutcomeList: View {
  let title: LocalizedStringKey
  let rows: [(Finding, String)]

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(rows, id: \.0.id) { finding, note in
          let size = Formatting.row(finding.bytes, partial: finding.partiallyMeasured)
          HStack(spacing: 12) {
            Text(finding.title)
              .lineLimit(1)
              .truncationMode(.middle)
              .help(finding.title)
            Text(note)
              .font(.callout)
              .foregroundStyle(.secondary)
              .lineLimit(2)
              .help(note)
              .frame(maxWidth: .infinity, alignment: .leading)
            Text(size)
              .monospacedDigit()
              .frame(minWidth: 64, alignment: .trailing)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(verbatim: [finding.title, note, size].joined(separator: ", ")))
          if finding.id != rows.last?.0.id { Divider().padding(.leading, 14) }
        }
      }
      .card()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
