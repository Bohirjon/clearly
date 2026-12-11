import AppKit
import ClearlyCore
import SwiftUI

// Checkbox, summary line, details panel
struct FindingRow: View {
  let finding: Finding
  let scan: ScanModel
  @Binding var isExpanded: Bool
  let compact: Bool

  private var size: String { Formatting.row(finding.bytes, partial: finding.partiallyMeasured) }
  private var keepReason: String? { finding.safety == .keep ? finding.keepReason : nil }

  private var isSelected: Binding<Bool> {
    Binding(
      get: { scan.selection.ids.contains(finding.id) },
      set: { _ in scan.selection.toggle(finding) })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Toggle(isOn: isSelected) { EmptyView() }
          .toggleStyle(.checkbox)
          .labelsHidden()
          .disabled(!scan.selection.isSelectable(finding))
          .focusable(false)
          .accessibilityLabel(Text("Select \(finding.title)"))
        summary
          .contentShape(.rect)
          .onTapGesture { isExpanded.toggle() }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(accessibilityText)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { isExpanded.toggle() }
      }
      .padding(.leading, 26)
      .padding(.trailing, 18)
      if isExpanded {
        details
          .padding(.leading, 52)
          .padding(.trailing, 18)
          .padding(.bottom, 14)
      }
    }
  }

  private var summary: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(finding.title)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(finding.title)
        if let detail = finding.detail {
          Text(detail)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(detail)
        }
        if compact {
          RegrowthLabel(regrowth: finding.regrowth).font(.subheadline)
        }
        if let keepReason {
          Text(keepReason)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(keepReason)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(size)
        .monospacedDigit()
        .lineLimit(1)
        .frame(minWidth: 64, alignment: .trailing)
      SafetyBadge(safety: finding.safety)
        .frame(width: 82, alignment: .leading)
      if !compact {
        RegrowthLabel(regrowth: finding.regrowth)
          .font(.callout)
          .frame(width: 196, alignment: .leading)
      }
      Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(width: 12)
    }
    .padding(.vertical, 10)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(finding.explanation).foregroundStyle(.primary)
      if !finding.ifDeleted.isEmpty {
        Text("**If you delete it:** \(finding.ifDeleted)")
      }
      if let keepReason {
        Text("**Why you can’t select it:** \(keepReason).")
      }
      // Command findings never list paths
      if finding.action != .command {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(finding.paths, id: \.url) { path in
            PathLine(url: path.url)
          }
        }
        .padding(.top, 2)
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary, in: .rect(cornerRadius: 12))
  }

  private var accessibilityText: String {
    let parts =
      [finding.title, size, SafetyBadge.word(finding.safety), finding.regrowth.label]
      + (keepReason.map { [$0] } ?? [])
    let summary = parts.joined(separator: ", ")
    return isExpanded
      ? String(localized: "\(summary). Hide details")
      : String(localized: "\(summary). Show details")
  }
}

private struct PathLine: View {
  let url: URL

  var body: some View {
    let path = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    HStack(spacing: 12) {
      Text(path)
        .font(.system(.subheadline, design: .monospaced))
        .lineLimit(1)
        .truncationMode(.middle)
        .help(path)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } label: {
        Label("Reveal in Finder", systemImage: "magnifyingglass")
      }
      .controlSize(.small)
      .accessibilityLabel(Text("Reveal \(url.lastPathComponent) in Finder"))
    }
  }
}
