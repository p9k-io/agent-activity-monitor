/// Parent and child links between the processes of one snapshot.
///
/// They are the links the system has, with two exceptions. An engine works for many Sessions,
/// although a window of one of them may have started it, so it hangs below nothing: whoever asks
/// what a window started never gets to the engine, and whoever asks about the engine gets
/// everything it runs. And what the system starts for a process can be given to that process.
public struct ProcessTree: Sendable, Equatable {
  private let byPID: [Int32: ProcessRecord]
  private let childrenByParent: [Int32: [Int32]]
  private let engines: Set<Int32>
  private let parents: [Int32: Int32]

  /// - Parameters:
  ///   - engines: The root of each engine.
  ///   - parents: The process to hang another one below, instead of the one that started it. When
  ///     it is gone, the other one stays where it was.
  public init(
    _ processes: [ProcessRecord], engines: Set<Int32> = [], parents: [Int32: Int32] = [:]
  ) {
    let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
    let parents = parents.filter { byPID[$0.value] != nil }
    var children: [Int32: [Int32]] = [:]
    for process in processes where !engines.contains(process.pid) {
      let parent = parents[process.pid] ?? process.parentPID
      if parent != process.pid { children[parent, default: []].append(process.pid) }
    }
    self.byPID = byPID
    childrenByParent = children
    self.engines = engines
    self.parents = parents
  }

  /// Every process there is, in no particular order.
  var processes: some Collection<ProcessRecord> { byPID.values }

  public func process(_ pid: Int32) -> ProcessRecord? {
    byPID[pid]
  }

  /// The process this one hangs below. Nil for an engine, and where the snapshot ends.
  public func parent(of pid: Int32) -> ProcessRecord? {
    byPID[pid].flatMap(parent)
  }

  private func parent(of process: ProcessRecord) -> ProcessRecord? {
    engines.contains(process.pid) ? nil : starter(of: process)
  }

  /// The process that started this one, or that it was given to. An engine has one as well,
  /// although it does not hang below it.
  func starter(of process: ProcessRecord) -> ProcessRecord? {
    let parent = parents[process.pid] ?? process.parentPID
    return parent == process.pid ? nil : byPID[parent]
  }

  /// The process this one was given to. Nil for one that hangs below the one that started it.
  func holder(of process: ProcessRecord) -> ProcessRecord? {
    parents[process.pid].flatMap { byPID[$0] }
  }

  public func children(of pid: Int32) -> [ProcessRecord] {
    (childrenByParent[pid] ?? []).compactMap { byPID[$0] }
  }

  /// Every process below `pid`, in no particular order. The root itself is not included.
  public func descendants(of pid: Int32) -> [ProcessRecord] {
    var result: [ProcessRecord] = []
    var visited: Set<Int32> = [pid]
    var pending = childrenByParent[pid] ?? []
    while let next = pending.popLast() {
      guard visited.insert(next).inserted, let record = byPID[next] else { continue }
      result.append(record)
      pending.append(contentsOf: childrenByParent[next] ?? [])
    }
    return result
  }

  /// The chain of parents above `pid`, nearest first, as far as the snapshot reaches.
  public func ancestors(of pid: Int32) -> [ProcessRecord] { chain(above: pid, by: parent) }

  /// Who started `pid`, who started that one, and so on, nearest first. Unlike `ancestors` it goes
  /// on above an engine: a person wants to know where something came from, even if it no longer
  /// has anything to do with that.
  public func starters(of pid: Int32) -> [ProcessRecord] { chain(above: pid, by: starter) }

  private func chain(
    above pid: Int32, by step: (ProcessRecord) -> ProcessRecord?
  ) -> [ProcessRecord] {
    var result: [ProcessRecord] = []
    var next = byPID[pid].flatMap(step)
    // Two processes can be given to each other. Chains are short, so this is quicker than a set.
    while let record = next, record.pid != pid, !result.contains(where: { $0.pid == record.pid }) {
      result.append(record)
      next = step(record)
    }
    return result
  }
}
