/// Parent and child links between the processes of one snapshot.
///
/// They are the links the system has, with two exceptions. An engine works for many Sessions,
/// although a window of one of them may have started it, so it hangs below nothing: whoever asks
/// what a window started never gets to the engine, and whoever asks about the engine gets
/// everything it runs. And what the system starts for a process can be given to that process.
public struct ProcessTree: Sendable, Equatable {
  /// Every process there is, in the order of the snapshot. Several trees are built at every look,
  /// so the links are positions in here and no copies.
  let processes: [ProcessRecord]
  private let positions: [Int32: Int]
  /// The first process below each one that has any, and for every process the next one below the
  /// same, or -1.
  private let firstBelow: [Int32: Int]
  private let nextBeside: [Int]
  private let engines: Set<Int32>
  private let parents: [Int32: Int32]

  /// - Parameters:
  ///   - engines: The root of each engine.
  ///   - parents: The process to hang another one below, instead of the one that started it. When
  ///     it is gone, the other one stays where it was.
  public init(
    _ processes: [ProcessRecord], engines: Set<Int32> = [], parents: [Int32: Int32] = [:]
  ) {
    var positions: [Int32: Int] = [:]
    positions.reserveCapacity(processes.count)
    for index in processes.indices.reversed() { positions[processes[index].pid] = index }
    let parents = parents.filter { positions[$0.value] != nil }
    var firstBelow: [Int32: Int] = [:]
    var nextBeside = [Int](repeating: -1, count: processes.count)
    // From the last to the first, so that each new one goes to the front.
    for index in processes.indices.reversed() {
      let pid = processes[index].pid
      let parent = parents[pid] ?? processes[index].parentPID
      // Nobody is below itself, and of two with one identifier the first counts.
      guard parent != pid, !engines.contains(pid), positions[pid] == index else { continue }
      nextBeside[index] = firstBelow.updateValue(index, forKey: parent) ?? -1
    }
    self.processes = processes
    self.positions = positions
    self.firstBelow = firstBelow
    self.nextBeside = nextBeside
    self.engines = engines
    self.parents = parents
  }

  /// Everything else follows from these.
  public static func == (left: Self, right: Self) -> Bool {
    left.processes == right.processes && left.engines == right.engines
      && left.parents == right.parents
  }

  public func process(_ pid: Int32) -> ProcessRecord? {
    positions[pid].map { processes[$0] }
  }

  /// The process this one hangs below. Nil for an engine, and where the snapshot ends.
  public func parent(of pid: Int32) -> ProcessRecord? {
    process(pid).flatMap(parent)
  }

  private func parent(of process: ProcessRecord) -> ProcessRecord? {
    engines.contains(process.pid) ? nil : starter(of: process)
  }

  /// The process that started this one, or that it was given to. An engine has one as well,
  /// although it does not hang below it.
  func starter(of process: ProcessRecord) -> ProcessRecord? {
    let parent = parents[process.pid] ?? process.parentPID
    return parent == process.pid ? nil : self.process(parent)
  }

  /// The process this one was given to. Nil for one that hangs below the one that started it.
  func holder(of process: ProcessRecord) -> ProcessRecord? {
    parents[process.pid].flatMap(self.process)
  }

  public func children(of pid: Int32) -> [ProcessRecord] {
    below(pid).map { processes[$0] }
  }

  /// Where those are that hang right below a process, in the order of the snapshot.
  private func below(_ pid: Int32) -> some Sequence<Int> {
    sequence(first: firstBelow[pid] ?? -1) { nextBeside[$0] }.prefix { $0 >= 0 }
  }

  /// Every process below `pid`, in no particular order. The root itself is not included.
  public func descendants(of pid: Int32) -> [ProcessRecord] {
    var result: [ProcessRecord] = []
    var visited: Set<Int32> = [pid]
    var pending = Array(below(pid))
    while let next = pending.popLast() {
      guard visited.insert(processes[next].pid).inserted else { continue }
      result.append(processes[next])
      pending.append(contentsOf: below(processes[next].pid))
    }
    return result
  }

  /// The chain of parents above `pid`, nearest first, as far as the snapshot reaches.
  public func ancestors(of pid: Int32) -> [ProcessRecord] { chain(above: pid, by: parent) }

  /// Who started `pid`, who started that one, and so on, nearest first. Unlike `ancestors` it goes
  /// on above an engine: a person wants to know where something came from, even if it no longer
  /// has anything to do with that.
  public func starters(of pid: Int32) -> [ProcessRecord] { chain(above: pid, by: starter) }

  /// Whether one of the `ancestors` matches. That is known sooner than there is a list of them.
  func hasAncestor(of pid: Int32, where matches: (ProcessRecord) -> Bool) -> Bool {
    var next = parent(of: pid)
    // In a snapshot of processes that hang below each other this would never end.
    for _ in processes.indices {
      guard let record = next, record.pid != pid else { return false }
      if matches(record) { return true }
      next = parent(of: record)
    }
    return false
  }

  private func chain(
    above pid: Int32, by step: (ProcessRecord) -> ProcessRecord?
  ) -> [ProcessRecord] {
    var result: [ProcessRecord] = []
    var next = process(pid).flatMap(step)
    // Two processes can be given to each other. Chains are short, so this is quicker than a set.
    while let record = next, record.pid != pid, !result.contains(where: { $0.pid == record.pid }) {
      result.append(record)
      next = step(record)
    }
    return result
  }
}
