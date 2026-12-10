import ClearlyCore
import Foundation

public struct HistoryEntry: Codable, Sendable, Equatable {
  public enum Phase: String, Codable, Sendable { case started, cleaned, skipped, failed }

  public let date: Date
  public let cleanupID: UUID
  public let findingID: String
  public let title: String
  public let action: ActionKind
  public let paths: [String]
  public let commands: [CleanCommand]
  public let bytes: Int64
  public let phase: Phase
  public let note: String?
  // Part of bytes moved to Trash; nil in entries written before it existed
  public let trashedBytes: Int64?

  public init(
    date: Date = Date(), cleanupID: UUID, findingID: String, title: String, action: ActionKind,
    paths: [String], commands: [CleanCommand], bytes: Int64, phase: Phase, note: String? = nil,
    trashedBytes: Int64? = nil
  ) {
    self.date = date
    self.cleanupID = cleanupID
    self.findingID = findingID
    self.title = title
    self.action = action
    self.paths = paths
    self.commands = commands
    self.bytes = bytes
    self.phase = phase
    self.note = note
    self.trashedBytes = trashedBytes
  }
}

/// Append-only JSON Lines log of cleanups.
public actor HistoryStore {
  private let fileURL: URL

  public init(fileURL: URL) { self.fileURL = fileURL }

  public static func live() -> HistoryStore {
    HistoryStore(fileURL: .applicationSupportDirectory.appending(path: "Clearly/history.jsonl"))
  }

  public func append(_ entry: HistoryEntry) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let line = try encoder.encode(entry) + Data("\n".utf8)
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let handle = try? FileHandle(forWritingTo: fileURL) else {
      try line.write(to: fileURL, options: .withoutOverwriting)
      return
    }
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: line)
  }

  public func load() throws -> [HistoryEntry] {
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    // A torn last line must not hide the rest
    return try Data(contentsOf: fileURL).split(separator: UInt8(ascii: "\n")).compactMap {
      try? decoder.decode(HistoryEntry.self, from: Data($0))
    }
  }
}
