import CoreServices
import Foundation

public protocol LastOpenedProviding: Sendable {
  func lastOpened(_ url: URL) -> Date?
}

public struct NoLastOpened: LastOpenedProviding {
  public init() {}
  public func lastOpened(_ url: URL) -> Date? { nil }
}

public struct SpotlightLastOpened: LastOpenedProviding {
  public init() {}

  public func lastOpened(_ url: URL) -> Date? {
    guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
    return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
  }
}
