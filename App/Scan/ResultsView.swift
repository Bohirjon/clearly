import ClearlyCore
import SwiftUI

// Results list; also the scanning, cancelled, failed and nothing-found states
struct ResultsView: View {
  let model: AppModel

  // Categories flipped away from their default open state
  @State private var toggled: Set<ClearlyCore.Category> = []
  @State private var openRows: Set<String> = []
  @FocusState private var focus: ResultsFocus?

  private var scan: ScanModel { model.scan }

  var body: some View {
    let groups = Dictionary(grouping: scan.findings, by: \.category)
    let categories = ClearlyCore.Category.allCases.filter {
      scan.isScanning || groups[$0] != nil
    }
    let nothingFound =
      !scan.isScanning && scan.scannedAt != nil && scan.findings.allSatisfy(\.isInfoOnly)
    let showsBar = !nothingFound && !scan.didFail
    GeometryReader { geo in
      let compact = geo.size.width < 800
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 10) {
            CompactDiskCard(disk: model.disk, selectedBytes: nothingFound ? nil : selectedBytes)
            banners
            if scan.isScanning { statusCard }
            if nothingFound {
              NothingFoundView()
            } else {
              ForEach(categories, id: \.self) { category in
                CategoryCard(
                  category: category, findings: groups[category] ?? [], scan: scan,
                  isOpen: openBinding(category, first: categories.first { groups[$0] != nil }),
                  openRows: $openRows, compact: compact, focus: $focus)
              }
            }
          }
          .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            moveFocus(press.key == .downArrow ? 1 : -1, categories: categories, groups: groups)
            return .handled
          }
          .padding(.horizontal, 20)
          .padding(.top, 12)
          .padding(.bottom, showsBar ? 96 : 24)
          .frame(maxWidth: 1000)
          .frame(maxWidth: .infinity)
        }
        .onChange(of: focus) { _, target in
          if let target { withAnimation { proxy.scrollTo(target) } }
        }
      }
    }
    .overlay(alignment: .bottom) {
      if showsBar {
        SelectionBar(
          bytes: selectedBytes,
          partial: scan.findings.contains {
            scan.selection.ids.contains($0.id) && $0.partiallyMeasured
          },
          count: scan.selection.ids.count, isScanning: scan.isScanning,
          onReview: model.clean.requestReview
        )
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
      }
    }
    .sheet(isPresented: Bindable(model.clean).isReviewing) { CleanConfirmSheet(model: model) }
    .navigationSubtitle(subtitle(nothingFound: nothingFound))
    .toolbar {
      ToolbarItem {
        if scan.isScanning {
          Button("Cancel") { scan.cancel() }
        } else {
          Button {
            model.startScan()
          } label: {
            Label("Scan again", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
          }
        }
      }
      HistoryButton(model: model)
    }
    .onChange(of: scan.isScanning) { _, scanning in
      if scanning {
        toggled = []
        openRows = []
      }
    }
    .onChange(of: scan.area) { _, area in
      if let area {
        AccessibilityNotification.Announcement(String(localized: "Checking \(area)…")).post()
      }
    }
  }

  private var selectedBytes: Int64 { scan.selection.totalBytes(in: scan.findings) }

  // Counts neither KEEP nor info-only (C2)
  private var found: (bytes: Int64, partial: Bool) {
    let found = scan.findings.filter { $0.safety != .keep && !$0.isInfoOnly }
    return (found.reduce(0) { $0 + $1.bytes }, found.contains(where: \.partiallyMeasured))
  }

  @ViewBuilder private var banners: some View {
    if scan.didFail {
      Banner(
        symbol: "exclamationmark.circle", text: "Couldn’t finish the scan. Try again.",
        button: "Scan again", action: model.startScan)
    } else if scan.wasCancelled && !scan.isScanning {
      Banner(
        symbol: "stop.circle", text: "Scan stopped. Some folders weren’t checked.",
        button: "Scan again", action: model.startScan)
    }
    if !model.hasFullDiskAccess {
      Banner(
        symbol: "folder",
        text: "Some folders are hidden from Clearly. Grant Full Disk Access to see everything.",
        button: "Grant Full Disk Access…", action: model.openFullDiskAccessSettings)
    }
  }

  private var statusCard: some View {
    HStack(spacing: 14) {
      ProgressView().controlSize(.small).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Group {
            if let area = scan.area { Text("Checking \(area)…") } else { Text("Starting…") }
          }
          .fontWeight(.semibold)
          .lineLimit(1)
          Text("Found so far: \(Formatting.approx(found.bytes, partial: found.partial))")
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        ProgressView(
          value: Double(scan.progress.completed), total: Double(max(scan.progress.total, 1))
        )
        .progressViewStyle(.linear)
        .accessibilityLabel(Text("Scan progress"))
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card()
    .accessibilityElement(children: .combine)
  }

  private func subtitle(nothingFound: Bool) -> String {
    if scan.isScanning { return String(localized: "Scanning…") }
    if nothingFound, let date = scan.scannedAt {
      if Date.now.timeIntervalSince(date) < 60 { return String(localized: "Scanned just now") }
      return String(localized: "Scanned \(date.formatted(.relative(presentation: .named)))")
    }
    if scan.didFail { return "" }
    let size = Formatting.size(found.bytes)
    return found.partial
      ? String(localized: "At least \(size) found") : String(localized: "About \(size) found")
  }

  // First category with findings starts open
  private func openBinding(_ category: ClearlyCore.Category, first: ClearlyCore.Category?)
    -> Binding<Bool>
  {
    Binding(
      get: { (category == first) != toggled.contains(category) },
      set: { _ in toggled.formSymmetricDifference([category]) })
  }

  // Arrow keys walk headers and visible rows
  private func moveFocus(
    _ step: Int, categories: [ClearlyCore.Category],
    groups: [ClearlyCore.Category: [Finding]]
  ) {
    let first = categories.first { groups[$0] != nil }
    var order: [ResultsFocus] = []
    for category in categories {
      guard let findings = groups[category] else { continue }
      order.append(.category(category))
      if (category == first) != toggled.contains(category) {
        order += CategoryCard.rows(findings).map { .row($0.id) }
      }
    }
    guard !order.isEmpty else { return }
    let index = focus.flatMap { order.firstIndex(of: $0) }
    focus = order[min(max((index ?? -step) + step, 0), order.count - 1)]
  }
}

// Accent-tinted note with one action
private struct Banner: View {
  let symbol: String
  let text: LocalizedStringKey
  let button: LocalizedStringKey
  let action: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.title3)
        .foregroundStyle(.tint)
        .accessibilityHidden(true)
      Text(text)
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button(button, action: action).glass(.button)
    }
    .padding(.leading, 18)
    .padding([.vertical, .trailing], 12)
    .background(Color.accentColor.quaternary, in: .rect(cornerRadius: 16))
    .accessibilityElement(children: .contain)
  }
}

private struct NothingFoundView: View {
  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: "checkmark.circle")
        .font(.system(size: 40, weight: .light))
        .foregroundStyle(.tint)
        .frame(width: 72, height: 72)
        .background(Color.accentColor.quaternary, in: .circle)
        .accessibilityHidden(true)
      VStack(spacing: 6) {
        Text("Your Mac looks tidy.")
          .font(.title.bold())
          .accessibilityAddTraits(.isHeader)
        Text("Nothing worth cleaning right now.").foregroundStyle(.secondary)
      }
      Text(
        "Checked developer tools, caches, apps, leftovers and downloads just now. Caches grow back over time, so a scan every few weeks is plenty."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 380)
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 60)
  }
}
