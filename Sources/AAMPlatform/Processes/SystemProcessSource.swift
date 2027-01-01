import AAMCore
import Foundation
import Synchronization

/// Every process on the machine, oldest first.
///
/// Identity comes from the kernel's process table. For the current user's processes, CPU time,
/// memory and disk traffic come from libproc on every snapshot, while the path, the arguments,
/// the markers and the working directory are read once and kept until the process replaces its
/// program. For everyone else's processes CPU time and memory come from `ps`, which costs far
/// more, so a caller that samples often asks for them only now and then.
public final class SystemProcessSource: ProcessSource {
  /// What `ps` said about a process of another user, with the program that is.
  private typealias Other = (facts: PsFacts, origin: ProcessRecord.Origin?)

  private struct Remembered: Sendable {
    var origins: [ProcessRecord.Key: (shortName: String, origin: ProcessRecord.Origin)] = [:]
    var others: [ProcessRecord.Key: Other] = [:]
  }

  /// What was read about a process.
  private struct Read {
    let entry: KernelProcess
    /// What libproc says, for a process of the current user.
    var vitals: Libproc.Vitals?
    /// A zombie has none any more.
    var origin: ProcessRecord.Origin?
    /// What `ps` says, for a process of another user.
    var facts: PsFacts?

    /// Whether it counts when macOS lists the process among the running applications. It lists
    /// some of its own as well, which run as another user.
    var mayBeApplication: Bool { vitals != nil && !entry.isZombie }
  }

  private let libproc: Libproc
  private let isFollowingApplications: Bool
  private let ps: PsRunner
  private let remembered = Mutex(Remembered())

  /// - Parameter isFollowingApplications: Whether to hear from AppKit what changes about the running
  ///   applications, instead of asking about each of them every time. It is worth it for whoever
  ///   looks again and again.
  public convenience init(markerNames: Set<String>, isFollowingApplications: Bool = false) {
    self.init(
      markerNames: markerNames, isFollowingApplications: isFollowingApplications, ps: PsRunner())
  }

  /// - Parameter ps: Tells what the processes of other users use.
  init(markerNames: Set<String>, isFollowingApplications: Bool = false, ps: PsRunner) {
    libproc = Libproc(markerNames: markerNames)
    self.isFollowingApplications = isFollowingApplications
    self.ps = ps
  }

  public func listenerKeys(for pids: Set<Int32>, user: UInt32) -> Set<ProcessRecord.Key> {
    Set(
      pids.compactMap { pid in
        guard let entry = KernelProcessTable.process(pid), entry.userID == user else { return nil }
        return entry.key
      })
  }

  public func snapshot() -> Snapshot {
    snapshot(refreshingOtherUsers: true)
  }

  /// - Parameter refreshingOtherUsers: Whether to ask `ps` again. When false, and when it gives no
  ///   answer, what was learned about other users' processes the last time is carried over
  ///   unchanged.
  public func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let me = getuid()
    // `ps` takes longer than everything else together. It goes first, so that the figures below
    // are read right at the time they will be measured by.
    let fresh = refreshingOtherUsers ? readOthers(than: me) : nil
    let takenAt = Date()
    let awake = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
    // When a child ends, its parent is handed all the CPU time it ever used. A child read before
    // its parent could end in between, and would then be counted at both. The kernel lists the
    // newest first, so turning the list around leaves little to sort.
    let table = KernelProcessTable.read().reversed().sorted { $0.key.start < $1.key.start }
    let read = remembered.withLock { remembered -> [Read] in
      var buffer: [UInt8] = []
      if let fresh { remembered.others = fresh }
      let known = remembered.origins
      remembered.origins = [:]
      remembered.origins.reserveCapacity(known.count)
      var result: [Read] = []
      result.reserveCapacity(table.count)
      for entry in table {
        guard entry.userID == me else {
          let other = entry.isZombie ? nil : remembered.others[entry.key]
          result.append(Read(entry: entry, origin: other?.origin, facts: other?.facts))
          continue
        }
        // Without vitals it ended since the table was read, and is left out: what it used is
        // with its parent by now, or will be in a moment.
        guard let vitals = libproc.vitals(of: entry.pid) else { continue }
        if entry.isZombie {
          result.append(Read(entry: entry, vitals: vitals))
          continue
        }
        let before = known[entry.key].flatMap { $0.shortName == entry.shortName ? $0.origin : nil }
        if before == nil && buffer.isEmpty {
          buffer = [UInt8](repeating: 0, count: libproc.argumentBufferSize)
        }
        let origin = before ?? libproc.origin(of: entry, buffer: &buffer)
        remembered.origins[entry.key] = (entry.shortName, origin)
        result.append(Read(entry: entry, vitals: vitals, origin: origin))
      }
      return result
    }
    // Whoever wanted this look did so on the main thread, and that is done with it by now.
    let applications = RunningApplications.list(following: isFollowingApplications)
    return Snapshot(
      takenAt: takenAt,
      processes: read.map {
        Self.record($0, application: $0.mayBeApplication ? applications[$0.entry.pid] : nil)
      },
      awake: awake, hasReadOtherUsers: fresh != nil)
  }

  /// Asks `ps` about the processes of everybody but this user. Nil when it gives no answer.
  private func readOthers(than me: UInt32) -> [ProcessRecord.Key: Other]? {
    let entries = KernelProcessTable.read().filter { $0.userID != me }
    guard let facts = ps.facts(of: entries.map(\.pid)) else { return nil }
    return entries.reduce(into: [:]) { others, entry in
      guard let facts = facts[entry.pid] else { return }
      others[entry.key] = (
        facts, facts.executablePath.map { ProcessRecord.Origin(executablePath: $0) }
      )
    }
  }

  /// The current user's process with this identifier right now, read afresh. Nil when it is
  /// gone or belongs to someone else.
  public func record(for pid: Int32) -> ProcessRecord? {
    guard let entry = KernelProcessTable.process(pid), entry.userID == getuid(),
      let vitals = libproc.vitals(of: pid)
    else { return nil }
    if entry.isZombie {
      return Self.record(Read(entry: entry, vitals: vitals))
    }
    var buffer = [UInt8](repeating: 0, count: libproc.argumentBufferSize)
    return Self.record(
      Read(entry: entry, vitals: vitals, origin: libproc.origin(of: entry, buffer: &buffer)),
      application: RunningApplications.application(of: pid))
  }

  // MARK: Records

  /// - Parameter application: What macOS says when it lists the process among the running
  ///   applications.
  private static func record(
    _ read: Read, application: RunningApplications.Application? = nil
  ) -> ProcessRecord {
    let (entry, vitals, origin, facts) = (read.entry, read.vitals, read.origin, read.facts)
    return ProcessRecord(
      key: entry.key,
      parentPID: entry.parentPID,
      groupID: entry.groupID,
      userID: entry.userID,
      origin: origin ?? .init(executablePath: entry.shortName),
      cpuTime: vitals?.cpuTime ?? facts?.cpuTime ?? .zero,
      // A zombie has given its memory back, but the system still tells how much it was.
      residentBytes: entry.isZombie ? 0 : vitals?.residentBytes ?? facts?.residentBytes ?? 0,
      isZombie: entry.isZombie,
      hasTerminal: entry.hasTerminal,
      collectedCPUTime: vitals?.collectedCPUTime ?? .zero,
      footprintBytes: vitals?.footprintBytes,
      disk: vitals?.disk,
      ignoresPoliteRequest: entry.ignoresPoliteRequest,
      countsChildrenTwice: entry.countsChildrenTwice,
      isInDock: application?.isInDock == true,
      isListedAsApplication: application != nil,
      isSuspended: entry.isSuspended
    )
  }
}
