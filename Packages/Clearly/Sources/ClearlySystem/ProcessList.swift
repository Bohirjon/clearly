import AppKit
import Darwin

public protocol ProcessListing: Sendable {
  func runningBundleIDs() -> Set<String>
  func runningExecutableNames() -> Set<String>
  /// Nil if any matching process's arguments can't be read.
  func arguments(ofExecutablesWithPrefix prefix: String) -> [[String]]?
}

public struct SystemProcessList: ProcessListing {
  public init() {}

  public func runningBundleIDs() -> Set<String> {
    Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
  }

  public func runningExecutableNames() -> Set<String> {
    Set(Self.processes().map(\.name))
  }

  public func arguments(ofExecutablesWithPrefix prefix: String) -> [[String]]? {
    var result: [[String]] = []
    for process in Self.processes() where process.name.hasPrefix(prefix) {
      guard let args = Self.arguments(pid: process.pid) else { return nil }
      result.append(args)
    }
    return result
  }

  private static func processes() -> [(pid: pid_t, name: String)] {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return [] }
    var pids = [pid_t](repeating: 0, count: Int(count) * 2)
    let bytes = Int32(pids.count * MemoryLayout<pid_t>.size)
    let filled = Int(proc_listallpids(&pids, bytes))
    guard filled > 0 else { return [] }
    var out: [(pid_t, String)] = []
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    for pid in pids.prefix(filled) where pid > 0 {
      guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { continue }
      let full = String(cString: path)
      out.append((pid, (full as NSString).lastPathComponent))
    }
    return out
  }

  // KERN_PROCARGS2 layout: argc, exec path, NUL padding, argv strings
  private static func arguments(pid: pid_t) -> [String]? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
      return nil
    }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
      return nil
    }
    let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
    var index = MemoryLayout<Int32>.size
    while index < size, buffer[index] != 0 { index += 1 }  // exec path
    while index < size, buffer[index] == 0 { index += 1 }  // padding
    var args: [String] = []
    while args.count < Int(argc), index < size {
      var end = index
      while end < size, buffer[end] != 0 { end += 1 }
      args.append(String(decoding: buffer[index..<end], as: UTF8.self))
      index = end + 1
    }
    return args.count == Int(argc) ? args : nil
  }
}
