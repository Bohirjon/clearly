import ClearlyCleaning
import SwiftUI

// Every cleanup, newest first and open
struct HistoryView: View {
  let history: HistoryModel

  // Cleanups flipped away from their default open state
  @State private var toggled: Set<UUID> = []

  var body: some View {
    let cleanups = history.cleanups
    Group {
      if cleanups.isEmpty {
        ContentUnavailableView("No cleanups yet", systemImage: "clock.arrow.circlepath")
      } else {
        ScrollView {
          VStack(spacing: 10) {
            ForEach(cleanups) { cleanup in
              CleanupCard(
                cleanup: cleanup,
                isExpanded: Binding(
                  get: { (cleanup.id == cleanups.first?.id) != toggled.contains(cleanup.id) },
                  set: { _ in toggled.formSymmetricDifference([cleanup.id]) }))
            }
          }
          .padding(.horizontal, 20)
          .padding(.vertical, 12)
          .frame(maxWidth: 1000)
          .frame(maxWidth: .infinity)
        }
      }
    }
    .navigationTitle("History")
    .navigationSubtitle(subtitle(cleanups))
    .task { await history.reload() }
  }

  private func subtitle(_ cleanups: [HistoryModel.Cleanup]) -> String {
    guard !cleanups.isEmpty else { return "" }
    let freed = Formatting.size(cleanups.reduce(0) { $0 + $1.freedBytes })
    return String(localized: "About \(freed) freed in \(cleanups.count) cleanups")
  }
}

private struct CleanupCard: View {
  let cleanup: HistoryModel.Cleanup
  @Binding var isExpanded: Bool

  var body: some View {
    DisclosureGroup(isExpanded: $isExpanded) {
      table.padding(.top, 10)
    } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(cleanup.date.formatted(date: .long, time: .shortened)).fontWeight(.semibold)
          Text(summary).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text("Freed about \(Formatting.size(cleanup.freedBytes))")
          .fontWeight(.semibold)
          .lineLimit(1)
      }
      .contentShape(.rect)
      .onTapGesture { withAnimation { isExpanded.toggle() } }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
    .card()
  }

  // Zero parts are left out
  private var summary: String {
    var parts = [String(localized: "\(cleanup.itemCount) items")]
    if cleanup.skipped == 0 && cleanup.failed == 0 {
      parts.append(String(localized: "all cleaned"))
    } else {
      if cleanup.cleaned > 0 { parts.append(String(localized: "\(cleanup.cleaned) cleaned")) }
      if cleanup.skipped > 0 { parts.append(String(localized: "\(cleanup.skipped) skipped")) }
      if cleanup.failed > 0 {
        parts.append(String(localized: "\(cleanup.failed) couldn’t be cleaned"))
      }
    }
    if cleanup.trashedBytes > 0 {
      parts.append(String(localized: "\(Formatting.size(cleanup.trashedBytes)) moved to Trash"))
    }
    return parts.joined(separator: " · ")
  }

  private var table: some View {
    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
      GridRow {
        Text("Item")
        Text("Size").gridColumnAlignment(.trailing)
        Text("Result")
      }
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
      Divider()
      ForEach(cleanup.entries) { item in
        let title = item.isEmptyTrash ? String(localized: "Empty from Trash") : item.entry.title
        let paths = item.entry.paths.map { ($0 as NSString).abbreviatingWithTildeInPath }
        GridRow {
          Text(title)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(([title] + paths).joined(separator: "\n"))
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(item.isEmptyTrash ? "" : Formatting.size(item.size)).monospacedDigit()
          Text(Self.result(item)).foregroundStyle(.secondary).lineLimit(2)
        }
      }
    }
    .font(.callout)
  }

  static func result(_ item: HistoryModel.Item) -> String {
    let entry = item.entry
    let note = entry.note ?? ""
    switch entry.phase {
    case .cleaned:
      if item.isEmptyTrash { return String(localized: "Emptied from Trash") }
      return entry.action == .trash
        ? String(localized: "Moved to Trash") : String(localized: "Deleted")
    case .skipped:
      return note.isEmpty ? String(localized: "Skipped") : String(localized: "Skipped — \(note)")
    case .failed:
      return note.isEmpty
        ? String(localized: "Couldn’t clean") : String(localized: "Couldn’t clean — \(note)")
    case .started:
      return String(localized: "Didn’t finish")
    }
  }
}
