import SwiftUI

// Large variant for Home
struct DiskCard: View {
  let disk: DiskInfo

  var body: some View {
    let used = Formatting.size(disk.usedBytes)
    let free = Formatting.size(disk.freeBytes)
    let total = Formatting.size(disk.totalBytes)
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: "internaldrive")
          .font(.title2)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Text(disk.name)
          .font(.title2.bold())
          .lineLimit(1)
          .truncationMode(.middle)
          .help(disk.name)
          .accessibilityAddTraits(.isHeader)
      }
      UsageBar(fraction: Double(disk.usedBytes) / Double(max(disk.totalBytes, 1)))
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel(Text("\(used) of \(total) used"))
      HStack(spacing: 12) {
        Text("\(Text(used).fontWeight(.semibold).foregroundStyle(.primary)) used")
        Spacer(minLength: 0)
        Text("\(Text(free).fontWeight(.semibold).foregroundStyle(.primary)) free")
        Spacer(minLength: 0)
        Text("\(total) total")
      }
      .font(.callout)
      .foregroundStyle(.secondary)
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 22)
    .frame(maxWidth: 480)
    .card()
  }
}

private struct UsageBar: View {
  let fraction: Double

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(.quaternary)
        Capsule().fill(.tertiary).frame(width: geo.size.width * min(max(fraction, 0), 1))
      }
    }
  }
}
