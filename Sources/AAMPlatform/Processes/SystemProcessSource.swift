import AAMCore
import AppKit
import Foundation
import Synchronization

/// Every process on the machine, oldest first.
///
/// Identity comes from the kernel's process table. For the current user's processes, CPU time,
/// memory and disk traffic come from libproc on every snapshot, while the path, the arguments,
/// the markers and the working directory are read once and kept until the process replaces its
/// program. For everyone else's processes the path, CPU time and memory come from `ps`, which
/// costs far more, so a caller that samples often asks for them only now and then.
public final class SystemProcessSource: ProcessSource {
  private struct Remembered: Sendable {
    var origins: [ProcessRecord.Key: (shortName: String, origin: Libproc.Origin)] = [:]
    var others: [Int32: PsFacts] = [:]
  }

  private let libproc: Libproc
  private let remembered = Mutex(Remembered())

  public init(markerNames: Set<String>) {
    libproc = Libproc(markerNames: markerNames)
  }

  public func snapshot() -> Snapshot {
    snapshot(refreshingOtherUsers: true)
  }

  /// - Parameter refreshingOtherUsers: Whether to ask `ps` again. When false, what was learned
  ///   about other users' processes the last time is carried over unchanged.
  public func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let me = getuid()
    // `ps` takes longer than everything else together. It goes first, so that the figures below
    // are read right at the time they will be measured by.
    let fresh =
      refreshingOtherUsers
      ? PsRunner.facts(
        ofUsers: Set(KernelProcessTable.read().lazy.map(\.userID).filter { $0 != me })) : nil
    let applications = Self.applications()
    let takenAt = Date()
    let awake = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
    // When a child ends, its parent is handed all the CPU time it ever used. A child read before
    // its parent could end in between, and would then be counted at both. The kernel lists the
    // newest first, so turning the list around leaves little to sort.
    let table = KernelProcessTable.read().reversed().sorted { $0.startedAt < $1.startedAt }
    var buffer = [UInt8](repeating: 0, count: libproc.argumentBufferSize)

    let processes = remembered.withLock { remembered -> [ProcessRecord] in
      if let fresh {
        remembered.others = fresh
      }
      var alive: Set<ProcessRecord.Key> = []
      let records = table.compactMap { entry -> ProcessRecord? in
        guard entry.userID == me else {
          return Self.record(entry, facts: entry.isZombie ? nil : remembered.others[entry.pid])
        }
        // Without vitals it ended since the table was read, and is left out: what it used is
        // with its parent by now, or will be in a moment.
        guard let vitals = libproc.vitals(of: entry.pid) else { return nil }
        if entry.isZombie {
          return Self.record(entry, vitals: vitals)
        }
        let key = ProcessRecord.Key(pid: entry.pid, startedAt: entry.startedAt)
        alive.insert(key)
        let origin: Libproc.Origin
        if let known = remembered.origins[key], known.shortName == entry.shortName {
          origin = known.origin
        } else {
          origin = libproc.origin(of: entry.pid, buffer: &buffer)
          remembered.origins[key] = (entry.shortName, origin)
        }
        return Self.record(
          entry, vitals: vitals, origin: origin, application: applications[entry.pid])
      }
      remembered.origins = remembered.origins.filter { alive.contains($0.key) }
      return records
    }
    return Snapshot(takenAt: takenAt, processes: processes, awake: awake)
  }

  /// The current user's process with this identifier right now, read afresh. Nil when it is
  /// gone or belongs to someone else.
  public func record(for pid: Int32) -> ProcessRecord? {
    guard let entry = KernelProcessTable.process(pid), entry.userID == getuid(),
      let vitals = libproc.vitals(of: pid)
    else { return nil }
    if entry.isZombie {
      return Self.record(entry, vitals: vitals)
    }
    var buffer = [UInt8](repeating: 0, count: libproc.argumentBufferSize)
    return Self.record(
      entry, vitals: vitals, origin: libproc.origin(of: pid, buffer: &buffer),
      application: NSRunningApplication(processIdentifier: pid).map(Application.init))
  }

  // MARK: Applications

  /// What macOS says about a process it lists among the running applications.
  private struct Application {
    let isInDock: Bool

    init(_ application: NSRunningApplication) {
      isInDock = application.activationPolicy == .regular
    }
  }

  /// AppKit keeps this up to date through the run loop of the main thread. The app has one. A
  /// command that stays open without one goes on seeing the applications it saw first.
  private static func applications() -> [Int32: Application] {
    Dictionary(
      NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, Application($0)) },
      uniquingKeysWith: { first, _ in first })
  }

  // MARK: Records

  /// - Parameters:
  ///   - vitals: What libproc says, for a process of the current user.
  ///   - origin: The same. A zombie has none any more.
  ///   - facts: What `ps` says, for a process of another user.
  ///   - application: What macOS says when it lists the process among the running applications.
  private static func record(
    _ entry: KernelProcess, vitals: Libproc.Vitals? = nil, origin: Libproc.Origin? = nil,
    facts: PsFacts? = nil, application: Application? = nil
  ) -> ProcessRecord {
    ProcessRecord(
      pid: entry.pid,
      parentPID: entry.parentPID,
      groupID: entry.groupID,
      userID: entry.userID,
      startedAt: entry.startedAt,
      executablePath: origin?.executablePath ?? facts?.executablePath ?? entry.shortName,
      arguments: origin?.arguments ?? [],
      workingDirectory: origin?.workingDirectory,
      cpuTime: vitals?.cpuTime ?? facts?.cpuTime ?? .zero,
      // A zombie has given its memory back, but the system still tells how much it was.
      residentBytes: entry.isZombie ? 0 : vitals?.residentBytes ?? facts?.residentBytes ?? 0,
      isZombie: entry.isZombie,
      hasTerminal: entry.hasTerminal,
      markers: origin?.markers ?? [:],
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
