import ClearlyCleaning
import Foundation
import Observation
import os

@MainActor @Observable final class HistoryModel {
  struct Item: Identifiable {
    // Last entry for the finding
    let entry: HistoryEntry
    // Size when cleaning started
    let size: Int64

    var id: String { entry.findingID }
    var isEmptyTrash: Bool { entry.findingID == HistoryModel.emptyTrashID }
  }

  struct Cleanup: Identifiable {
    let id: UUID
    let date: Date
    let entries: [Item]
    let freedBytes: Int64
    let trashedBytes: Int64
    let cleaned: Int
    let skipped: Int
    let failed: Int

    var itemCount: Int { cleaned + skipped + failed }
  }

  // Cleaner's id for "Empty from Trash" entries
  nonisolated static let emptyTrashID = "trash.empty"

  private(set) var cleanups: [Cleanup] = []
  var lastCleanup: Cleanup? { cleanups.first }

  // Read-only; the Cleaner owns writes
  private let store = HistoryStore.live()

  func reload() async {
    do {
      cleanups = Self.group(try await store.load())
    } catch {
      Logger.app.error("History load failed: \(error)")
    }
  }

  // Newest first
  static func group(_ log: [HistoryEntry]) -> [Cleanup] {
    Dictionary(grouping: log, by: \.cleanupID)
      .map { cleanup($0.key, $0.value) }
      .sorted { $0.date > $1.date }
  }

  // Final phase per finding; totals are estimates (D9)
  private static func cleanup(_ id: UUID, _ log: [HistoryEntry]) -> Cleanup {
    var order: [String] = []
    var last: [String: HistoryEntry] = [:]
    var size: [String: Int64] = [:]
    for entry in log {
      if last.updateValue(entry, forKey: entry.findingID) == nil { order.append(entry.findingID) }
      if entry.phase == .started { size[entry.findingID] = entry.bytes }
    }
    let entries = order.compactMap { id in
      last[id].map { Item(entry: $0, size: size[id] ?? $0.bytes) }
    }
    let items = entries.filter { !$0.isEmptyTrash }.map(\.entry)
    let done = items.filter { $0.phase == .cleaned }
    let trashed = done.filter { $0.action == .trash }.reduce(0) { $0 + $1.bytes }
    let deleted = done.filter { $0.action != .trash }.reduce(0) { $0 + $1.bytes }
    // Emptying the Trash frees what went there
    let emptied = last[emptyTrashID]?.phase == .cleaned
    let skipped = items.count(where: { $0.phase == .skipped })
    return Cleanup(
      id: id, date: log.map(\.date).min() ?? .distantPast, entries: entries,
      freedBytes: deleted + (emptied ? trashed : 0), trashedBytes: trashed,
      cleaned: done.count, skipped: skipped, failed: items.count - done.count - skipped)
  }
}
