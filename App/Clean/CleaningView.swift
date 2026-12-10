import ClearlyCleaning
import ClearlyCore
import SwiftUI

// Per-item progress; no cancel, no toolbar
struct CleaningView: View {
  let clean: CleanModel

  var body: some View {
    let total = clean.items.count
    let done = clean.outcomes.count
    let current = clean.items.first { clean.outcomes[$0.id] == nil }?.id
    ScrollView {
      VStack(spacing: 10) {
        statusCard(done: done, total: total)
        LazyVStack(spacing: 0) {
          ForEach(clean.items) { finding in
            CleaningRow(
              finding: finding, outcome: clean.outcomes[finding.id],
              isCurrent: finding.id == current,
              toTrash: !finding.trashPaths(home: clean.home).isEmpty)
            if finding.id != clean.items.last?.id { Divider().padding(.leading, 46) }
          }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Items being cleaned"))
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .frame(maxWidth: 1000)
      .frame(maxWidth: .infinity)
    }
    .navigationSubtitle("Cleaning…")
    .onChange(of: done) { _, done in
      if done < total {
        AccessibilityNotification.Announcement(
          String(localized: "Cleaning \(done + 1) of \(total)…")
        )
        .post()
      }
    }
  }

  // Sum of finished non-trash items
  private var freedSoFar: Int64 {
    clean.items.reduce(0) { sum, finding in
      guard finding.action != .trash, case .cleaned(let bytes) = clean.outcomes[finding.id] else {
        return sum
      }
      return sum + bytes
    }
  }

  private func statusCard(done: Int, total: Int) -> some View {
    HStack(alignment: .top, spacing: 14) {
      ProgressView().controlSize(.small).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text("Cleaning \(min(done + 1, total)) of \(total)…")
            .fontWeight(.semibold)
            .lineLimit(1)
          Text("Freed so far: about \(Formatting.size(freedSoFar))")
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        ProgressView(value: Double(done), total: Double(max(total, 1)))
          .progressViewStyle(.linear)
          .accessibilityLabel(Text("Cleaning progress"))
        Text("Items are cleaned one at a time. You can close this window; cleaning carries on.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card()
    .accessibilityElement(children: .combine)
  }
}

private struct CleaningRow: View {
  let finding: Finding
  let outcome: CleanOutcome?
  let isCurrent: Bool
  let toTrash: Bool

  var body: some View {
    let size = Formatting.row(finding.bytes, partial: finding.partiallyMeasured)
    HStack(spacing: 12) {
      icon.frame(width: 20)
      Text(finding.title)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(finding.title)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(status)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
        .help(status)
      Text(size)
        .monospacedDigit()
        .frame(minWidth: 64, alignment: .trailing)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: [finding.title, status, size].joined(separator: ", ")))
  }

  private var status: String {
    switch outcome {
    case nil where isCurrent: String(localized: "Deleting…")
    case nil: toTrash ? String(localized: "Waiting · to Trash") : String(localized: "Waiting")
    case .cleaned: toTrash ? String(localized: "Moved to Trash") : String(localized: "Deleted")
    case .skipped(let reason): String(localized: "Skipped: \(reason)")
    case .failed(let message): String(localized: "Couldn’t clean: \(message)")
    }
  }

  @ViewBuilder private var icon: some View {
    switch outcome {
    case nil where isCurrent: ProgressView().controlSize(.small)
    case nil: Image(systemName: "minus.circle").foregroundStyle(.tertiary)
    case .cleaned: Image(systemName: "checkmark.circle").foregroundStyle(.tint)
    case .skipped: Image(systemName: "info.circle").foregroundStyle(.secondary)
    case .failed: Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary)
    }
  }
}
