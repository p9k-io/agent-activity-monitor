import AAMCore
import Foundation

/// A fixed instant all synthetic fixtures are measured from.
let epoch = Date(timeIntervalSince1970: 1_800_000_000)

extension ProcessRecord {
  /// A synthetic process. Nothing here comes from a real machine.
  ///
  /// - Parameter group: Who leads its process group. Without it, that is the process itself.
  static func make(
    _ pid: Int32,
    parent: Int32 = 1,
    group: Int32? = nil,
    path: String = "/usr/local/bin/tool",
    arguments: [String] = [],
    cwd: String? = nil,
    cpu: Duration = .zero,
    collected: Duration = .zero,
    rss: UInt64 = 0,
    footprint: UInt64? = nil,
    disk: DiskBytes? = nil,
    user: UInt32 = 501,
    startedAfter seconds: TimeInterval = 0,
    zombie: Bool = false,
    terminal: Bool = false,
    markers: [String: String] = [:],
    ignoresPoliteRequest: Bool = false,
    countsChildrenTwice: Bool = false,
    inDock: Bool = false,
    listed: Bool = false,
    suspended: Bool = false
  ) -> ProcessRecord {
    ProcessRecord(
      pid: pid,
      parentPID: parent,
      groupID: group ?? pid,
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
      collectedCPUTime: collected,
      footprintBytes: footprint,
      disk: disk,
      ignoresPoliteRequest: ignoresPoliteRequest,
      countsChildrenTwice: countsChildrenTwice,
      isInDock: inDock,
      isListedAsApplication: inDock || listed,
      isSuspended: suspended
    )
  }
}

extension Reading {
  /// What a look at these processes finds when an adapter found these Sessions and engines.
  ///
  /// - Parameters:
  ///   - awake: How long the Mac had been awake by then, where it has slept in between.
  ///   - parents: What works for another process than the one that started it.
  static func of(
    _ processes: [ProcessRecord], at now: Date = epoch, awake: Duration? = nil,
    sessions: [Session] = [], engines: [Engine] = [], memory: Memory = .empty,
    parents: [Int32: Int32] = [:], unknownMarkers: [String: Set<String>] = [:],
    catalog: ProgramCatalog = .standard
  ) -> Reading {
    let snapshot = Snapshot(takenAt: now, processes: processes, awake: awake)
    let tree = ProcessTree(
      processes, engines: Set(engines.map(\.root.pid)), parents: parents)
    return Reading(
      snapshot: snapshot, tree: tree, sessions: sessions,
      inventory: Attributor().inventory(
        of: snapshot, in: tree, sessions: sessions, engines: engines, memory: memory,
        unknownMarkers: unknownMarkers, catalog: catalog),
      unknownMarkers: unknownMarkers)
  }
}

extension Session {
  /// A synthetic Session rooted at `root`.
  static func make(
    _ value: String,
    root: ProcessRecord,
    harness: HarnessID = .claudeCode,
    project: String = "/work/alpha",
    title: String? = nil,
    state: SessionState = .idle,
    lastActivity: Date? = nil,
    resume: String? = nil,
    markers: [String: Set<String>] = [:],
    ownsRoot: Bool = true,
    otherWindows: [ProcessRecord] = [],
    branches: [ProcessRecord] = [],
    engines: [ProcessRecord] = [],
    mayShow: OtherConversation? = nil
  ) -> Session {
    Session(
      id: SessionID(harness: harness, value: value),
      root: root.key,
      project: Project(root: project),
      workingDirectory: project,
      title: title,
      state: state,
      lastActivityAt: lastActivity,
      resumeCommand: resume,
      markers: markers,
      ownsRoot: ownsRoot,
      otherWindows: otherWindows.map(\.key),
      branches: branches.map(\.key),
      engines: engines.map(\.key),
      mayShow: mayShow
    )
  }
}
