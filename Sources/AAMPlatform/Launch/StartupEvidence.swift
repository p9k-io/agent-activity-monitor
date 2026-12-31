import AAMCore
import Foundation

extension Store {
  /// The app calls this beside the first look, never on the sampler's path.
  public func recordStartupItems(_ timeline: StartupTimeline, in look: Snapshot) throws {
    try captureStartup(timeline) {
      guard let boot = timeline.boot?.time, let login = timeline.consoleLogin?.time else {
        return nil
      }
      let inventory = LaunchdItems(tool: LaunchdItems.startupList).inventory(
        registrationsOnly: true)
      let bundles = StartupEvidence.bundles(in: look, for: inventory)
      let history = URL(fileURLWithPath: "/Library/Receipts/InstallHistory.plist")
      let receipts =
        bundles.isEmpty ? [:] : StartupEvidence.read(history).map(StartupEvidence.receipts) ?? [:]
      return StartupEvidence.snapshot(
        boot: boot, login: login, inventory: inventory, bundles: bundles, receipts: receipts)
    }
  }
}

enum StartupEvidence {
  struct BundleEvidence {
    let start: Date
    let identifier: String
    let version: String?
  }

  /// These files are optional data. Decode just the identifiers and dates, never display names,
  /// installer output, source URLs or arguments. Unknown formats provide no evidence.
  private struct Receipt: Decodable {
    let packageIdentifiers: [String]?
    let date: Date?
  }

  static func receipts(in data: Data) -> [String: Date] {
    guard let rows = try? PropertyListDecoder().decode([Receipt].self, from: data) else {
      return [:]
    }
    var result: [String: Date] = [:]
    for row in rows {
      guard let date = row.date else { continue }
      for id in row.packageIdentifiers ?? [] {
        result[id] = max(result[id] ?? date, date)
      }
    }
    return result
  }

  static func read(_ url: URL) -> Data? {
    let limit = 8 * 1024 * 1024
    guard let file = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      file.isRegularFile == true, let size = file.fileSize, size <= limit,
      let handle = try? FileHandle(forReadingFrom: url)
    else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: limit + 1), data.count == size else { return nil }
    return data
  }

  private struct Info: Decodable {
    let identifier: String
    let version: String?

    enum CodingKeys: String, CodingKey {
      case identifier = "CFBundleIdentifier"
      case version = "CFBundleShortVersionString"
    }
  }

  /// Only paths from already observed processes, never paths or commands from a launch item.
  /// Bound local reads and share the answer for helpers in one application.
  static func bundles(
    in look: Snapshot, for inventory: LaunchInventory, read: (URL) -> Data? = Self.read
  ) -> [Int32: BundleEvidence] {
    let pids = Set(
      inventory.rows.compactMap { row -> Int32? in
        if case .running(let pid) = row.state, row.startedAt != nil { return pid }
        return nil
      })
    var seen: Set<String> = []
    var known: [String: Info] = [:]
    var result: [Int32: BundleEvidence] = [:]
    for process in look.processes where pids.contains(process.pid) {
      let path = process.executablePath
      guard path.hasPrefix("/Applications/") || path.hasPrefix("/System/Applications/"),
        !path.contains("/../"), let end = path.range(of: ".app/Contents/")
      else { continue }
      let file = String(path[..<end.upperBound]) + "Info.plist"
      if seen.count < 128, seen.insert(file).inserted, let data = read(URL(fileURLWithPath: file)) {
        known[file] = try? PropertyListDecoder().decode(Info.self, from: data)
      }
      if let info = known[file] {
        result[process.pid] = BundleEvidence(
          start: process.startedAt, identifier: info.identifier, version: info.version)
      }
    }
    return result
  }

  static func snapshot(
    boot: Date, login: Date, inventory: LaunchInventory,
    bundles: [Int32: BundleEvidence], receipts: [String: Date]
  ) -> StartupSnapshot {
    func identifier(_ text: String) -> Bool {
      !text.isEmpty && text.utf8.count <= 180
        && text.utf8.allSatisfy {
          (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            || $0 == 45 || $0 == 46 || $0 == 95
        }
    }
    var missing = inventory.unavailableSources
    var items: [StartupSnapshot.Item] = []
    for row in inventory.rows {
      let source: LaunchInventory.Source = row.domain == .person ? .userJobList : .serviceManagement
      guard identifier(row.label), !row.label.hasPrefix("application."),
        !row.label.split(separator: ".").contains(where: {
          $0.allSatisfy(\.isNumber) || ($0.count == 36 && UUID(uuidString: String($0)) != nil)
        }),
        !row.label.hasPrefix("UIKitApplication."), !row.label.hasPrefix("com.apple.xpc.launchd.")
      else { continue }
      guard items.count < 4096 else {
        missing.insert(source)
        continue
      }
      var bundle: BundleEvidence?
      if case .running(let pid) = row.state, let evidence = bundles[pid],
        evidence.start == row.startedAt, identifier(evidence.identifier)
      {
        bundle = evidence
      }
      let version = bundle?.version.flatMap { value in
        value.utf8.count <= 32 && value.first?.isNumber == true && identifier(value) ? value : nil
      }
      items.append(
        .init(
          domain: row.domain, label: row.label, registered: row.sources.contains(source),
          bundleID: bundle?.identifier, version: version,
          receiptDate: bundle.flatMap { receipts[$0.identifier] }, startedAt: row.startedAt))
    }
    return StartupSnapshot(
      boot: boot, login: login, readAt: inventory.readAt, items: items, unavailableSources: missing)
  }
}
