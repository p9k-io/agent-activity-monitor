import AAMCore
import AAMPlatform
import Foundation

/// A fixed instant all synthetic fixtures are measured from.
let epoch = Date(timeIntervalSince1970: 1_800_000_000)

/// Treats every directory as its own Project, so adapter tests do not depend on git.
struct DirectoryIsProject: ProjectResolver {
  func project(for directory: String) -> Project {
    Project(root: directory)
  }
}

/// Open and mapped files as a test declares them, instead of asking the system.
struct DeclaredOpenFiles: OpenFileListing {
  var byPID: [Int32: [String]] = [:]
  var mapped: [Int32: [String]] = [:]

  func openFiles(of pid: Int32) -> [String] {
    byPID[pid] ?? []
  }

  func firstMappedFile(of pid: Int32, where matches: (String) -> Bool) -> String? {
    (mapped[pid] ?? []).first(where: matches)
  }
}

/// Counts how often a process is asked about, to show what a cache spares.
final class CountingFiles: OpenFileListing, @unchecked Sendable {
  private let lock = NSLock()
  private var asked = 0
  let open: [Int32: [String]]
  let mapped: [Int32: [String]]

  init(open: [Int32: [String]] = [:], mapped: [Int32: [String]] = [:]) {
    self.open = open
    self.mapped = mapped
  }

  /// How many times any process was asked about its open or mapped files.
  var timesAsked: Int {
    lock.withLock { asked }
  }

  func openFiles(of pid: Int32) -> [String] {
    lock.withLock { asked += 1 }
    return open[pid] ?? []
  }

  func firstMappedFile(of pid: Int32, where matches: (String) -> Bool) -> String? {
    lock.withLock { asked += 1 }
    return (mapped[pid] ?? []).first(where: matches)
  }
}

extension ProcessRecord {
  /// A synthetic process. Nothing here comes from a real machine.
  static func make(
    _ pid: Int32,
    parent: Int32 = 1,
    path: String,
    arguments: [String] = [],
    cwd: String? = "/work/alpha",
    cpu: Duration = .zero,
    rss: UInt64 = 0,
    footprint: UInt64? = nil,
    disk: DiskBytes? = nil,
    user: UInt32 = 501,
    startedAfter seconds: TimeInterval = 0,
    zombie: Bool = false,
    terminal: Bool = true,
    markers: [String: String] = [:]
  ) -> ProcessRecord {
    ProcessRecord(
      pid: pid,
      parentPID: parent,
      groupID: pid,
      userID: user,
      startedAt: epoch.addingTimeInterval(seconds),
      executablePath: path,
      arguments: arguments,
      workingDirectory: cwd,
      cpuTime: cpu,
      residentBytes: rss,
      isZombie: zombie,
      hasTerminal: terminal,
      markers: markers,
      footprintBytes: footprint,
      disk: disk
    )
  }
}

extension Snapshot {
  static func of(_ processes: ProcessRecord...) -> Snapshot {
    Snapshot(takenAt: epoch, processes: processes)
  }
}

/// Treats every process named `claude` as the root of a Session in its working directory.
struct ClaudeLike: HarnessAdapter {
  let harness = HarnessID.claudeCode
  let markerNames: Set<String> = []
  var state = SessionState.idle
  var lastActivityAt: Date?
  var title: String?

  func sessions(in snapshot: Snapshot) -> [Session] {
    snapshot.processes.filter { $0.name == "claude" }.map { root in
      Session(
        id: SessionID(harness: harness, value: "s-\(root.pid)"), root: root.key,
        project: Project(root: root.workingDirectory ?? "/"),
        workingDirectory: root.workingDirectory ?? "/", title: title, state: state,
        lastActivityAt: lastActivityAt, resumeCommand: nil, markers: [:])
    }
  }
}

/// Hands out prepared snapshots one after another and notes how each was asked for.
final class ScriptedSource: SamplingSource, @unchecked Sendable {
  private let lock = NSLock()
  private var remaining: [Snapshot]
  private var current: Snapshot?
  private var asked: [Bool] = []

  init(_ snapshots: [Snapshot]) {
    remaining = snapshots
  }

  /// Whether each snapshot so far was asked to refresh other users' processes.
  var refreshes: [Bool] {
    lock.withLock { asked }
  }

  func snapshot() -> Snapshot {
    snapshot(refreshingOtherUsers: true)
  }

  /// Without a refresh the figures of other users' processes are carried over, as by the real one.
  func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let next = lock.withLock {
      asked.append(refreshingOtherUsers)
      let next = remaining.count > 1 ? remaining.removeFirst() : remaining[0]
      current = next
      return next
    }
    return Snapshot(
      takenAt: next.takenAt, processes: next.processes, awake: next.awake,
      hasReadOtherUsers: refreshingOtherUsers && next.hasReadOtherUsers)
  }

  /// Only a new look advances the script.
  func listenerKeys(for pids: Set<Int32>, user: UInt32) -> Set<ProcessRecord.Key> {
    let processes = lock.withLock { current?.processes ?? [] }
    return Set(processes.compactMap { $0.userID == user && pids.contains($0.pid) ? $0.key : nil })
  }
}

/// Hands out prepared readings of the whole Mac one after another. Nil stands for a reading the
/// system did not give.
final class ScriptedMachine: MachineSource, @unchecked Sendable {
  private let lock = NSLock()
  private var remaining: [MachineCounters?]
  private var asked = 0

  init(_ readings: [MachineCounters?]) {
    remaining = readings
  }

  var timesAsked: Int {
    lock.withLock { asked }
  }

  func counters() -> MachineCounters? {
    lock.withLock {
      asked += 1
      return remaining.isEmpty ? nil : remaining.removeFirst()
    }
  }
}

/// Hands out prepared answers of launchd one after another. Nil stands for one it did not give.
final class ScriptedLaunchItems: LaunchItemSource, @unchecked Sendable {
  private let lock = NSLock()
  private var remaining: [LaunchState?]
  private var asked = 0

  init(_ answers: [LaunchState?]) {
    remaining = answers
  }

  var timesAsked: Int {
    lock.withLock { asked }
  }

  func state() -> LaunchState? {
    lock.withLock {
      asked += 1
      return remaining.isEmpty ? nil : remaining.removeFirst()
    }
  }
}
