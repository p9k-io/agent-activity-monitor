import AAMCore
import AAMPlatform
import Darwin
import Synchronization

/// Slows processes down, and gives them their full speed back.
///
/// `taskpolicy` of macOS does it, a documented tool that needs no rights. Whoever is slowed down
/// runs on the efficiency cores and gets to the disk and the network after the others. Nothing is
/// lost, and whatever such a process starts is slow as well.
///
/// macOS does not say who is slow, so nobody may be slowed down who is not written down. It must be
/// called only for what a person has asked for, and for what a look has named since.
public struct Throttle: Sendable {
  /// How the tool is told.
  enum Speed: String, Sendable {
    case slow = "-b"
    case full = "-B"
  }

  /// Gives a process another speed, and says whether it has it.
  typealias Tool = @Sendable (_ speed: Speed, _ pid: Int32) -> Bool

  /// How often to look for what was started meanwhile. Whatever a slow process starts is slow from
  /// the beginning, so the second time there is hardly anything left.
  private static let rounds = 4
  /// How long to wait before looking again for what was started at the last moment.
  private static let pause: Duration = .milliseconds(300)
  /// One thing at a time. Somebody who gets their full speed back could be slowed down right after
  /// that by whoever is about to do it, and nobody would know.
  private static let turn = Mutex(())

  private let source: SystemProcessSource
  private let protected: Set<Int32>
  private let onlyEnd: OnlyEnd
  private let tool: Tool

  /// - Parameter protected: Processes never to slow down, besides every copy of the app and what it
  ///   runs in. By default the current process and those above it.
  public init(source: SystemProcessSource, protected: Set<Int32>? = nil) {
    self.init(source: source, protected: protected, onlyEnd: OnlyEnd(), tool: Self.taskpolicy)
  }

  init(
    source: SystemProcessSource, protected: Set<Int32>? = nil, onlyEnd: OnlyEnd = OnlyEnd(),
    tool: @escaping Tool
  ) {
    self.source = source
    self.protected = protected ?? Terminator.selfAndAncestors()
    self.onlyEnd = onlyEnd
    self.tool = tool
  }

  // MARK: What a person asks for

  /// Slows down what a person has asked for, with whatever that starts meanwhile. It is written
  /// down first, so that it can be undone also when the app crashes a moment later.
  ///
  /// - Parameters:
  ///   - look: The look the slowdown was made from. Whoever ran then and is not in it is left alone.
  ///   - store: Nothing is slowed down without it.
  /// - Returns: Who is slow now. Nil when nobody could be slowed down.
  @concurrent
  public func start(
    _ slowdown: Slowdown, from look: Snapshot, store: Store?
  ) async -> Slowdown? {
    guard let store else { return nil }
    return Self.turn.withLock { _ in carryOut(slowdown, from: look, store: store) }
  }

  private func carryOut(
    _ slowdown: Slowdown, from look: Snapshot, store: Store
  ) -> Slowdown? {
    // These are slow already, and stay written down also when the tool fails now.
    guard let before = try? store.slowdowns().flatMap(\.members),
      var record = try? store.save(slowdown)
    else { return nil }
    var slowed: Set<ProcessRecord.Key> = []
    var tried: Set<ProcessRecord.Key> = []
    var next = record.members
    for _ in 0..<Self.rounds where !next.isEmpty {
      slowed.formUnion(slow(next, in: list()))
      tried.formUnion(next)
      next = started(since: look, by: record).filter { !tried.contains($0) }
      guard !next.isEmpty, let current = try? store.add(next, to: record) else { break }
      record = current
    }

    let failed = tried.subtracting(slowed).subtracting(before)
    if !failed.isEmpty { try? store.remove(Array(failed), from: record) }
    guard let records = try? store.slowdowns() else { return slowed.isEmpty ? nil : record }
    guard let written = records.first(where: record.isSame) else {
      // Somebody has ended it meanwhile, and nobody else would give these back.
      give(slowed.union(started(since: look, by: record)))
      return nil
    }
    return slowed.isEmpty ? nil : written
  }

  private func started(since look: Snapshot, by record: Slowdown) -> [ProcessRecord.Key] {
    let running = list()
    return record.startedSince(look, in: running, planner: planner(for: running))
  }

  // MARK: What the looks say

  /// Gives their full speed back to everybody a look has named, and says who has it. Whoever does
  /// not is named again.
  @concurrent
  public func followUp(on sample: Sample, of sampler: Sampler) async {
    guard !sample.fullSpeed.isEmpty else { return }
    await sampler.didGiveFullSpeed(to: fullSpeed(sample.fullSpeed))
  }

  /// Ends everything that is slowed down, before the app quits.
  ///
  /// - Parameter patience: How long to go on looking for somebody who may be slow.
  /// - Returns: Whether nobody is slow any more. Whoever is left is written down, and the next run
  ///   of the app gives them back.
  @concurrent
  public func endAll(
    with sampler: Sampler, patience: Duration = .seconds(3)
  ) async -> Bool {
    let end = ContinuousClock.now + patience
    await sampler.endAllSlowdowns()
    while true {
      await followUp(on: sampler.tick(), of: sampler)
      guard await sampler.isEndingSlowdown else { return true }
      guard ContinuousClock.now < end else { return false }
      try? await Task.sleep(for: Self.pause)
    }
  }

  // MARK: One by one

  /// Slows down exactly the processes given, those above the others first. What has gone, changed
  /// hands or may not be ended either is left out. Whoever calls this has to write them down
  /// first, as `start` does.
  ///
  /// - Returns: Those that are slow now.
  public func slowDown(_ keys: [ProcessRecord.Key]) -> [ProcessRecord.Key] {
    Self.turn.withLock { _ in slow(keys, in: list()) }
  }

  /// Gives processes their full speed back. Nothing happens to whoever has it. The app itself is
  /// not left out: it may have inherited it.
  ///
  /// - Returns: Those that have it now or have ended. Somebody has to try again for the others.
  @discardableResult
  public func fullSpeed(_ keys: [ProcessRecord.Key]) -> [ProcessRecord.Key] {
    Self.turn.withLock { _ in give(keys) }
  }

  private func slow(
    _ keys: some Sequence<ProcessRecord.Key>, in running: Snapshot
  ) -> [ProcessRecord.Key] {
    let plan = planner(for: running).plan(
      for: Array(keys), in: ProcessTree(running.processes), includingDescendants: false)
    // A plan has all that an application takes along. Of that, too, only what was given counts.
    let given = Set(keys).subtracting(plan.refused.map(\.process))
    return plan.ending.filter { given.contains($0.key) && onlyEnd.allows($0) }.map(\.key).filter {
      Signals.isRunning($0) && tool(.slow, $0.pid)
    }
  }

  @discardableResult
  private func give(_ keys: some Sequence<ProcessRecord.Key>) -> [ProcessRecord.Key] {
    keys.filter { key in
      guard Signals.isRunning(key) else { return true }
      guard let process = source.record(for: key.pid), onlyEnd.allows(process) else { return false }
      return tool(.full, key.pid)
    }
  }

  private func list() -> Snapshot { source.snapshot(refreshingOtherUsers: false) }

  private func planner(for running: Snapshot) -> CleanupPlanner {
    CleanupPlanner(
      ownUser: getuid(), protectingAppIn: ProcessTree(running.processes), and: protected)
  }

  // MARK: The tool

  static let taskpolicy: Tool = { speed, pid in
    let path = "/usr/sbin/taskpolicy"
    let arguments: [UnsafeMutablePointer<CChar>?] = [
      strdup(path), strdup(speed.rawValue), strdup("-p"), strdup("\(pid)"), nil,
    ]
    defer { for argument in arguments { free(argument) } }
    var files: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&files)
    defer { posix_spawn_file_actions_destroy(&files) }
    // What it has to say is in its exit code.
    for file in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
      posix_spawn_file_actions_addopen(&files, file, "/dev/null", O_RDWR, 0)
    }
    var child: pid_t = 0
    guard posix_spawn(&child, path, &files, nil, arguments, nil) == 0 else { return false }
    var status: Int32 = 0
    while waitpid(child, &status, 0) != child {
      guard errno == EINTR else { return false }
    }
    return status == 0
  }
}

extension Slowdown {
  /// Whether this is about the same thing, and not about a later slowdown of the same process.
  fileprivate func isSame(_ other: Slowdown) -> Bool { id == other.id && since == other.since }
}
