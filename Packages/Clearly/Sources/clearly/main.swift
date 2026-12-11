import ClearlyCore
import Foundation

let usage = """
  usage: clearly scan [--json]
         clearly rules validate <file>...
  """

func size(_ bytes: Int64) -> String {
  "about " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func scan(json: Bool) async throws {
  let scanner = try ClearlyCore.Scanner.live(home: FileManager.default.homeDirectoryForCurrentUser)
  var findings: [Finding] = []
  for await event in scanner.scan() {
    if case .finding(let f) = event { findings.append(f) }
  }
  if json {
    let rows: [[String: Any]] = findings.map { f in
      [
        "id": f.id, "title": f.title, "category": f.category.rawValue,
        "safety": f.safety.rawValue, "regrowth": f.regrowth.rawValue,
        "action": f.action.rawValue, "bytes": f.bytes,
        "paths": f.paths.map(\.url.path), "keepReason": f.keepReason ?? NSNull(),
        "detail": f.detail ?? NSNull(),
      ]
    }
    let data = try JSONSerialization.data(
      withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    return
  }
  for category in Category.allCases {
    let group = findings.filter { $0.category == category }
    if group.isEmpty { continue }
    print("\n\(category.title)")
    for f in group {
      if f.isInfoOnly {
        print("  \(f.title) — \(f.explanation)")
      } else {
        print(
          "  \(f.safety.rawValue.uppercased()) \(size(f.bytes)) \(f.title)\(f.detail.map { " (\($0))" } ?? "") — \(f.regrowth.label)"
        )
      }
    }
  }
  let total = findings.filter { !$0.isInfoOnly }.reduce(Int64(0)) { $0 + $1.bytes }
  print("\nTotal: \(size(total))")
}

func validate(_ files: [String]) -> Int32 {
  var failed = false
  for file in files {
    guard let data = FileManager.default.contents(atPath: file) else {
      print("\(file): error: cannot read file")
      failed = true
      continue
    }
    for issue in RuleCatalog.issues(in: [(name: file, data: data)]) {
      let severity = issue.isWarning ? "warning" : "error"
      if !issue.isWarning { failed = true }
      print("\(file): \(issue.ruleID ?? "-"): \(severity): \(issue.problem)")
    }
  }
  return failed ? 1 : 0
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "scan" where args.dropFirst().allSatisfy { $0 == "--json" } && args.count <= 2:
  do {
    try await scan(json: args.count == 2)
  } catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
  }
case "rules" where args.count >= 3 && args[1] == "validate":
  exit(validate(Array(args.dropFirst(2))))
default:
  FileHandle.standardError.write(Data((usage + "\n").utf8))
  exit(2)
}
