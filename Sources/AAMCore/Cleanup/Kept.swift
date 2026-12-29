import Foundation

/// A process a person has chosen to keep, although it may look like nobody needs it. The choice
/// holds for as long as the process runs.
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

  /// What to mark when a person keeps something: all of it, and everything that runs below it by now.
  /// One may not go on without the other, as npm exits when the server it has started does.
  ///
  /// All of it is kept since the same moment, which makes it one thing that is given back at once.
  ///
  /// - Parameters:
  ///   - processes: What the person has pointed at, as far as it still runs.
  ///   - tree: The one in which an engine hangs below nobody, because it works for others as well.
  public static func marks(
    on processes: [ProcessRecord], in tree: ProcessTree, since: Date
  ) -> [Kept] {
    var marked: Set<ProcessRecord.Key> = []
    return processes.flatMap { [$0] + tree.descendants(of: $0.pid) }
      .filter { !$0.isZombie && marked.insert($0.key).inserted }
      .map {
        Kept(key: $0.key, name: ProgramCatalog.standard.program(of: $0).recordedName, since: since)
      }
  }
}

/// Everything a person has chosen to keep, and what stays because of that.
struct KeptProcesses {
  private let marks: [ProcessRecord.Key: Kept]
  private let tree: ProcessTree

  init(_ kept: [Kept], in tree: ProcessTree) {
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
