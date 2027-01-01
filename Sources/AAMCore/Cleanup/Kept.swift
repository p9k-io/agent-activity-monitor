import Foundation

/// A process a person has chosen to keep, although it may look like nobody needs it, or one that
/// such a process has started since. The choice holds for as long as the process runs.
public struct Kept: Sendable, Hashable, Codable {
  public let key: ProcessRecord.Key
  /// What the process was called then. The name may be stored.
  public let name: String
  public let since: Date

  public init(key: ProcessRecord.Key, name: String, since: Date) {
    self.key = key
    self.name = name
    self.since = since
  }

  /// Whether nobody has pointed at it: something that was kept already has started it.
  package var hasJoined: Bool { key.startedAt > since }

  /// What to mark when a person keeps something: all of it, and everything that runs below it by now.
  /// One may not go on without the other, as npm exits when the server it has started does.
  ///
  /// All of it is kept since the same moment, which makes it one thing that is given back at once.
  ///
  /// - Parameters:
  ///   - processes: What the person has pointed at, as far as it still runs.
  ///   - tree: The one in which an engine hangs below nobody, because it works for others as well.
  ///   - catalog: The one that has learned about them, so that they are called what the person sees.
  public static func marks(
    on processes: [ProcessRecord], in tree: ProcessTree, since: Date,
    catalog: ProgramCatalog = .standard
  ) -> [Kept] {
    var marked: Set<ProcessRecord.Key> = []
    return processes.flatMap { [$0] + tree.descendants(of: $0.pid) }
      .filter { !$0.isZombie && marked.insert($0.key).inserted }
      .map { Kept($0, since: since, catalog: catalog) }
  }

  fileprivate init(_ process: ProcessRecord, since: Date, catalog: ProgramCatalog) {
    self.init(
      key: process.key, name: catalog.program(of: process).recordedName, since: since)
  }
}

/// Lets what something kept has started join it, so that it stays when whoever started it has ended.
/// A watcher starts its server anew after every change, and one that crashes leaves it behind.
///
/// Ask it at every look. It remembers from one to the next who hangs below what, because that is
/// gone together with the one above.
public struct KeptFollowers: Sendable {
  /// What has run for that long is written down, so that it is known after the app was started again
  /// as well. Most commands are over before that.
  private static let settled: TimeInterval = 60

  /// What nobody has written down yet, with whoever above it is kept.
  private var young: [ProcessRecord.Key: Kept] = [:]

  public init() {}

  /// What has joined by now, to be kept since the same moment as whatever has started it.
  ///
  /// - Parameters:
  ///   - marks: What is kept already and still runs.
  ///   - tree: The one in which an engine hangs below nobody, because it works for others as well.
  ///   - catalog: The one that has learned about them, as for `Kept.marks`.
  public mutating func join(
    _ marks: [Kept], in tree: ProcessTree, now: Date, catalog: ProgramCatalog = .standard
  ) -> [Kept] {
    guard !marks.isEmpty || !young.isEmpty else { return [] }
    let known = KeptProcesses(all: marks, in: tree)
    func isRunning(_ key: ProcessRecord.Key) -> Bool {
      tree.process(key.pid).map { $0.key == key && !$0.isZombie } == true
    }

    // Nobody above these is kept any more. When that is because a person has given it back, and it
    // still runs, they are given back with it.
    var joined = young.compactMap { key, above -> Kept? in
      guard isRunning(key), !known.contains(key), known.marks(above: key.pid).isEmpty,
        known.contains(above.key) || !isRunning(above.key)
      else { return nil }
      return tree.process(key.pid).map { Kept($0, since: above.since, catalog: catalog) }
    }

    young = [:]
    var seen = Set(joined.map(\.key))
    for mark in marks {
      for process in tree.descendants(of: mark.key.pid)
      where !process.isZombie && !known.contains(process.key) && seen.insert(process.key).inserted {
        guard let above = known.marks(above: process.pid).first else { continue }
        if now.timeIntervalSince(process.startedAt) >= Self.settled {
          joined.append(Kept(process, since: above.since, catalog: catalog))
        } else {
          young[process.key] = above
        }
      }
    }
    return joined
  }
}

/// Everything a person has chosen to keep, and what stays because of that.
struct KeptProcesses {
  private let marks: [ProcessRecord.Key: Kept]
  private let tree: ProcessTree

  /// What has joined counts by itself only when nobody above it is kept any more. Until then it
  /// stays because of that one, and that is what a person hears about it.
  init(_ kept: [Kept], in tree: ProcessTree) {
    let all = KeptProcesses(all: kept, in: tree)
    self.init(
      all: kept.filter { !$0.hasJoined || all.marks(above: $0.key.pid).isEmpty }, in: tree)
  }

  fileprivate init(all kept: [Kept], in tree: ProcessTree) {
    marks = Dictionary(kept.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    self.tree = tree
  }

  /// Whether a process was marked itself.
  func contains(_ key: ProcessRecord.Key) -> Bool { marks[key] != nil }

  /// What was marked in a finding.
  func marks(in finding: StaleFinding) -> [Kept] { finding.processes.compactMap { marks[$0] } }

  /// What was marked above a process, the nearest first.
  func marks(above pid: Int32) -> [Kept] {
    marks.isEmpty ? [] : tree.ancestors(of: pid).compactMap { marks[$0.key] }
  }

  /// The nearest one above a finding that was marked. It holds the finding as well: a watcher starts
  /// its server anew after every change, and nobody has marked that one.
  func starter(of finding: StaleFinding) -> Kept? {
    finding.processes.lazy.compactMap { marks(above: $0.pid).first }.first
  }

  /// Why a finding stays: what was marked in it, or else whoever has started it. Empty when a person
  /// keeps neither.
  func reasons(for finding: StaleFinding) -> [Kept] {
    let own = marks(in: finding)
    return own.isEmpty ? [starter(of: finding)].compactMap(\.self) : own
  }
}
