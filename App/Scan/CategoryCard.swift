import AppKit
import ClearlyCore
import SwiftUI

// Keyboard focus targets on the Results list
enum ResultsFocus: Hashable {
  case category(ClearlyCore.Category)
  case row(String)
}

struct CategoryCard: View {
  let category: ClearlyCore.Category
  let findings: [Finding]
  let scan: ScanModel
  @Binding var isOpen: Bool
  @Binding var openRows: Set<String>
  let compact: Bool
  var focus: FocusState<ResultsFocus?>.Binding

  // Selectable or KEEP rows, oldest then largest
  static func rows(_ findings: [Finding]) -> [Finding] {
    findings.displayOrder()
  }

  private var rows: [Finding] { Self.rows(findings) }
  private var infos: [Finding] { findings.filter(\.isInfoOnly) }
  private var isWaiting: Bool { findings.isEmpty }

  var body: some View {
    VStack(spacing: 0) {
      header
      if isOpen && !isWaiting {
        LazyVStack(spacing: 0) {
          ForEach(rows) { finding in
            FindingRow(
              finding: finding, scan: scan, isExpanded: rowBinding(finding.id), compact: compact
            )
            .overlay(alignment: .top) { Divider() }
            .padding(.leading, 16)
            .focusable()
            .focused(focus, equals: .row(finding.id))
            .onKeyPress(.space) {
              scan.selection.toggle(finding)
              return .handled
            }
            .onKeyPress(.return) {
              openRows.formSymmetricDifference([finding.id])
              return .handled
            }
            .id(ResultsFocus.row(finding.id))
          }
        }
        let system = infos.filter { $0.category == .system }
        if !system.isEmpty { SystemDataPanel(findings: system) }
        ForEach(infos.filter { $0.category != .system }) { InfoCard(finding: $0) }
      }
    }
    .card()
  }

  private var header: some View {
    HStack(spacing: 10) {
      Image(systemName: isOpen && !isWaiting ? "chevron.down" : "chevron.forward")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(width: 12)
      Image(systemName: Self.symbol(category))
        .font(.system(size: 15))
        .foregroundStyle(isWaiting ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
        .frame(width: 20)
      Text(category.title)
        .fontWeight(.semibold)
        .lineLimit(1)
        .truncationMode(.tail)
        .help(category.title)
        .frame(maxWidth: .infinity, alignment: .leading)
      Group {
        if isWaiting {
          Text("waiting")
        } else if !rows.isEmpty {
          Text("\(rows.count) items")
        }
      }
      .font(.callout)
      .foregroundStyle(.secondary)
      Text(totalLabel)
        .fontWeight(.semibold)
        .monospacedDigit()
        .lineLimit(1)
        .frame(minWidth: 104, alignment: .trailing)
    }
    .foregroundStyle(isWaiting ? .secondary : .primary)
    .padding(.leading, 16)
    .padding(.trailing, 18)
    .frame(height: 46)
    .contentShape(.rect)
    .onTapGesture { if !isWaiting { isOpen.toggle() } }
    .focusable(!isWaiting)
    .focused(focus, equals: .category(category))
    .onKeyPress(keys: [.space, .return]) { _ in
      isOpen.toggle()
      return .handled
    }
    .id(ResultsFocus.category(category))
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isWaiting ? .isHeader : [.isHeader, .isButton])
    .accessibilityValue(
      isWaiting ? Text(verbatim: "") : isOpen ? Text("Expanded") : Text("Collapsed")
    )
    .accessibilityAction { if !isWaiting { isOpen.toggle() } }
  }

  private var totalLabel: String {
    if isWaiting { return "—" }
    if rows.isEmpty { return String(localized: "info only") }
    let bytes = rows.reduce(0) { $0 + $1.bytes }
    return Formatting.approx(bytes, partial: rows.contains(where: \.partiallyMeasured))
  }

  private func rowBinding(_ id: String) -> Binding<Bool> {
    Binding(
      get: { openRows.contains(id) },
      set: { if $0 { openRows.insert(id) } else { openRows.remove(id) } })
  }

  static func symbol(_ category: ClearlyCore.Category) -> String {
    switch category {
    case .developer: "chevron.left.forwardslash.chevron.right"
    case .caches: "square.stack.3d.up"
    case .apps: "square.grid.2x2"
    case .leftovers: "shippingbox"
    case .downloads: "arrow.down.to.line"
    case .system: "info.circle"
    case .bigFiles: "doc.badge.arrow.up"
    }
  }
}

// Titles and explanations only, no sizes
private struct SystemDataPanel: View {
  let findings: [Finding]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "System Data is space macOS uses for itself. Clearly can’t remove these yet, but here’s what’s in it."
      )
      ForEach(findings) { finding in
        VStack(alignment: .leading, spacing: 2) {
          Text(finding.title).fontWeight(.semibold).foregroundStyle(.primary)
          Text(finding.explanation)
        }
        .accessibilityElement(children: .combine)
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary, in: .rect(cornerRadius: 12))
    .padding(.leading, 42)
    .padding(.trailing, 18)
    .padding(.bottom, 16)
  }
}

// Dashed card for a tool Clearly couldn't measure
private struct InfoCard: View {
  let finding: Finding

  private static let dockerID = "com.docker.docker"

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "cube.box")
        .font(.title3)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(finding.title).fontWeight(.semibold)
        Text(finding.explanation).font(.callout).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      if finding.id == "docker:not-running",
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.dockerID)
      {
        Button("Open Docker") { NSWorkspace.shared.open(app) }
          .glass(.button)
      }
    }
    .padding(.leading, 16)
    .padding([.vertical, .trailing], 12)
    .overlay(
      RoundedRectangle(cornerRadius: 12)
        .strokeBorder(.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    )
    .padding(.top, 4)
    .padding(.leading, 42)
    .padding(.trailing, 18)
    .padding(.bottom, 16)
  }
}
