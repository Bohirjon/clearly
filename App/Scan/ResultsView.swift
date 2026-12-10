import SwiftUI

// Temporary findings list; T19 replaces it
struct ResultsView: View {
  let model: AppModel

  private var scan: ScanModel { model.scan }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if scan.isScanning {
        VStack(alignment: .leading, spacing: 8) {
          Text("Checking \(scan.area ?? "")…").fontWeight(.semibold)
          ProgressView(
            value: Double(scan.progress.completed), total: Double(max(scan.progress.total, 1))
          )
          .accessibilityLabel("Scan progress")
        }
        .padding()
        .card()
        .accessibilityElement(children: .combine)
      }
      List(scan.findings) { finding in
        HStack {
          Text(finding.title).lineLimit(1).truncationMode(.middle).help(finding.title)
          Spacer()
          Text(Formatting.row(finding.bytes, partial: finding.partiallyMeasured))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
      }
    }
    .padding()
    .navigationSubtitle(scan.isScanning ? String(localized: "Scanning…") : "")
    .toolbar {
      ToolbarItem {
        if scan.isScanning {
          Button("Cancel") { scan.cancel() }
        } else {
          Button("Scan again", systemImage: "arrow.clockwise") { model.startScan() }
        }
      }
      HistoryButton(model: model)
    }
  }
}
