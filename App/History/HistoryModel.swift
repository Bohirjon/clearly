import Foundation
import Observation

// Stub; filled in T20
@MainActor @Observable final class HistoryModel {
  struct Cleanup {
    let date: Date
    let freedBytes: Int64
  }

  var lastCleanup: Cleanup? { nil }
}
