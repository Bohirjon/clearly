import ClearlyCore
import SwiftUI

// Lists every selected item and what happens to it
struct CleanConfirmSheet: View {
  let model: AppModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let findings = model.selectedFindings
    let home = model.clean.home
    let selection = model.scan.selection
    let total = Formatting.approx(
      selection.totalBytes(in: findings), partial: findings.contains(where: \.partiallyMeasured))
    let toTrash = findings.filter { !$0.trashPaths(home: home).isEmpty }
    let trashBytes = selection.trashBytes(in: findings, home: home)
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Review & clean")
          .font(.title2.bold())
          .accessibilityAddTraits(.isHeader)
        Text("Delete \(findings.count) items (\(total)).").foregroundStyle(.secondary)
      }
      if trashBytes > 0 {
        Label {
          Text(
            "\(toTrash.count) items (about \(Formatting.size(trashBytes))) go to Trash — empty them from Trash to get that space back."
          )
          .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "info.circle").foregroundStyle(.tint)
        }
        .font(.callout)
      }
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(findings) { finding in
            ConfirmRow(finding: finding, action: Action(finding, home: home))
            if finding.id != findings.last?.id { Divider() }
          }
        }
        .padding(.horizontal, 14)
      }
      // ponytail: row height estimated; scrolls past 300 pt anyway
      .frame(height: min(300, CGFloat(findings.count) * 34 + 4))
      .scrollBounceBehavior(.basedOnSize)
      .card(radius: 12)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text("Items to clean"))
      Text(
        "Right before deleting, Clearly checks again that nothing is in use. Anything that is gets skipped."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button("Clean") { model.startClean() }
          .keyboardShortcut(.defaultAction)
          .disabled(findings.isEmpty)
      }
      .controlSize(.large)
    }
    .padding(24)
    .frame(width: 520)
  }
}

// Per-item action, from the Trash split (C3)
private enum Action {
  case delete, trash, trashCacheDeleted

  init(_ finding: Finding, home: URL) {
    let trashCount = finding.trashPaths(home: home).count
    if trashCount == 0 {
      self = .delete
    } else if trashCount == finding.paths.count {
      self = .trash
    } else {
      self = .trashCacheDeleted
    }
  }

  var label: String {
    switch self {
    case .delete: String(localized: "Delete")
    case .trash: String(localized: "Move to Trash")
    case .trashCacheDeleted: String(localized: "Move to Trash (cache deleted)")
    }
  }

  var symbol: String { self == .delete ? "xmark" : "trash" }
}

private struct ConfirmRow: View {
  let finding: Finding
  let action: Action

  var body: some View {
    let size = Formatting.row(finding.bytes, partial: finding.partiallyMeasured)
    HStack(spacing: 12) {
      Text(finding.title)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(finding.title)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(size)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(minWidth: 64, alignment: .trailing)
      Label(action.label, systemImage: action.symbol)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .frame(width: 190, alignment: .leading)
    }
    .padding(.vertical, 8)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(verbatim: [finding.title, size, action.label].joined(separator: ", ")))
  }
}
