import Foundation

/// Measures what each process used from one look to the next.
///
/// It remembers every process, because the system hands a parent the CPU time of a child only
/// when the child has finished, all of it at once and with everything that was counted at the
/// child while it ran.
public struct UsageMeter: Sendable {
  /// The system lists a process only a moment after it started, so a new one can seem a little
  /// older than the last look. On a busy Mac that moment took up to 31 ms.
  static let listingDelay: TimeInterval = 0.5
  /// How long what was measured last stands for what a process does now, when nobody can read it.
  fileprivate static let carriesOver = Duration.seconds(300)

  private let cores: Int
  private var last: Snapshot?
  /// The processes of the last look.
  private var known: [ProcessRecord.Key: Known] = [:]

  public init(cores: Int) {
    self.cores = cores
  }

  /// Measures a look of the user who has this identifier. What the processes of others use is not
  /// read every time.
  public mutating func measure(_ snapshot: Snapshot, ownUser: UInt32) -> Usage? {
    measure(snapshot) { snapshot.hasReadOtherUsers || $0.userID == ownUser }
  }

  /// - Parameter isFresh: Whether the figures of a process were read for this look. A process
  ///   whose figures were carried over keeps the use measured last, but not for ever.
  /// - Returns: Nil on the first look, which has nothing to compare with. Nothing for any
  ///   process when the Mac has not been awake since the last one.
  public mutating func measure(
    _ snapshot: Snapshot, isFresh: (ProcessRecord) -> Bool = { _ in true }
  ) -> Usage? {
    if let last {
      guard snapshot.awake > last.awake else { return Usage([:]) }
      settleGone(since: last, in: snapshot)
    }
    var present: [ProcessRecord.Key: Known] = [:]
    present.reserveCapacity(snapshot.processes.count)
    for process in snapshot.processes {
      var state = known[process.key] ?? arrival(of: process)
      if isFresh(process) {
        state.read(process, at: snapshot.awake, cores: cores)
      } else if let last {
        state.carryOver(for: snapshot.awake - last.awake, until: snapshot.awake)
      }
      present[process.key] = state
    }
    known = present
    defer { last = snapshot }
    return last == nil ? nil : Usage(byProcess: present.mapValues(\.usage))
  }

  /// A process nobody has seen before. One that started since the last look had used nothing by
  /// then. How much of an older one's totals is new, nobody can tell.
  private func arrival(of process: ProcessRecord) -> Known {
    guard let last, process.startedAt >= last.takenAt.addingTimeInterval(-Self.listingDelay) else {
      return Known()
    }
    return Known(readAt: last.awake)
  }

  /// Notes what was settled at processes that are gone with their nearest ancestor that is left.
  /// The way up leads through parents that are gone as well.
  private mutating func settleGone(since last: Snapshot, in snapshot: Snapshot) {
    let present = Set(snapshot.processes.lazy.map(\.key))
    let gone = last.processes.filter { !present.contains($0.key) }
    // On a Mac where little goes on that is so at most looks.
    guard !gone.isEmpty else { return }
    let tree = ProcessTree(last.processes)
    for process in gone {
      guard let settled = known[process.key]?.settled,
        let heir = tree.ancestors(of: process.pid).first(where: { present.contains($0.key) })
      else { continue }
      known[heir.key]?.expect(settled, isObscured: process.userID != heir.userID)
    }
  }
}

/// A process as the last look left it.
private struct Known: Sendable {
  var own = Duration.zero
  var collected = Duration.zero
  var disk = DiskBytes.zero
  /// The time awake when the totals above were read. Nil when they never were.
  var readAt: Duration?
  /// How much of what somebody will collect from this process is dealt with, whether it was
  /// counted or is too old to be. Nobody must be charged with it again.
  var settled = Duration.zero
  /// What was settled at descendants that are gone since the totals were read. The system adds
  /// it to what this process collected.
  var gone = Duration.zero
  /// How much of it had not arrived at the last reading.
  var awaited = Duration.zero
  /// Whether one of those descendants belonged to another user. Nobody can tell what finished
  /// under it before, so nobody can tell how much of what this process collected is new.
  var isObscured = false
  var usage = ProcessUsage()

  mutating func expect(_ settled: Duration, isObscured: Bool) {
    gone += settled
    self.settled += settled
    self.isObscured = self.isObscured || isObscured
  }

  /// Takes what is new in the totals for used since they were read the last time.
  mutating func read(_ process: ProcessRecord, at now: Duration, cores: Int) {
    // Its own CPU time only grows. A process that reports less could not be read, such as a
    // zombie of another user, and what was known about it still holds.
    guard process.cpuTime >= own else {
      usage = ProcessUsage()
      return
    }
    let disk = process.disk ?? .zero
    let finished = finished(in: process)
    if let readAt {
      let span = now - readAt
      let moved = disk.added(since: self.disk)
      usage = ProcessUsage(
        ownPercent: (process.cpuTime - own) / span * 100,
        collectedPercent: min(finished, span * cores) / span * 100,
        readPerSecond: Double(moved.read) / span.seconds,
        writtenPerSecond: Double(moved.written) / span.seconds)
    }
    own = process.cpuTime
    collected = process.collectedCPUTime
    self.disk = disk
    readAt = now
    settled = own + collected + awaited
    gone = .zero
    isObscured = false
  }

  /// The CPU time this process collected since the last reading, without what was settled
  /// while the children were running.
  private mutating func finished(in process: ProcessRecord) -> Duration {
    // This total starts over when a process replaces its program.
    var arrived = max(.zero, process.collectedCPUTime - collected)
    if process.countsChildrenTwice {
      arrived /= 2
    }
    // A child leaves the list a moment before its parent has collected it. What is missing is
    // waited for until the next reading and no longer, because somebody else may have it.
    arrived = max(.zero, arrived - awaited)
    awaited = max(.zero, gone - arrived)
    return isObscured ? .zero : max(.zero, arrived - gone)
  }

  /// Counts the process as going on the way it did, because nothing new is known about it.
  mutating func carryOver(for elapsed: Duration, until now: Duration) {
    if let readAt, now - readAt > UsageMeter.carriesOver { usage = ProcessUsage() }
    settled += elapsed * (usage.cpuPercent / 100)
  }
}
