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
      UsageBar(disk: disk)
        .frame(height: 8)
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

// Results, Nothing found and Done; nil selection hides that segment
struct CompactDiskCard: View {
  let disk: DiskInfo
  var selectedBytes: Int64?

  var body: some View {
    let used = Formatting.size(disk.usedBytes)
    let free = Formatting.size(disk.freeBytes)
    HStack(spacing: 14) {
      Image(systemName: "internaldrive")
        .font(.title2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 7) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(disk.name)
            .fontWeight(.semibold)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(disk.name)
          Text("\(used) used · \(free) free")
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        UsageBar(disk: disk, selectedBytes: selectedBytes ?? 0)
          .frame(height: 6)
        if selectedBytes != nil {
          HStack(spacing: 14) {
            LegendDot(label: "Other files", style: AnyShapeStyle(.tertiary))
            LegendDot(label: "Selected to clean", style: AnyShapeStyle(.tint))
            LegendDot(label: "Free", style: AnyShapeStyle(.quaternary))
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card()
  }
}

// Other files, then selected, then free
private struct UsageBar: View {
  let disk: DiskInfo
  var selectedBytes: Int64 = 0

  var body: some View {
    let total = Double(max(disk.totalBytes, 1))
    let used = min(Double(disk.usedBytes) / total, 1)
    let selected = min(Double(max(selectedBytes, 0)) / total, used)
    GeometryReader { geo in
      HStack(spacing: 0) {
        Rectangle().fill(.tertiary).frame(width: geo.size.width * (used - selected))
        Rectangle().fill(.tint).frame(width: geo.size.width * selected)
        Spacer(minLength: 0)
      }
      .background(.quaternary)
      .clipShape(.capsule)
    }
    .accessibilityElement()
    .accessibilityLabel(
      Text("\(Formatting.size(disk.usedBytes)) of \(Formatting.size(disk.totalBytes)) used"))
  }
}

private struct LegendDot: View {
  let label: LocalizedStringKey
  let style: AnyShapeStyle

  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(style).frame(width: 8, height: 8).accessibilityHidden(true)
      Text(label)
    }
  }
}
