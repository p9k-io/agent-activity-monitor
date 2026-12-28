import Foundation

/// Bytes moved from and to the disk since a process, or the whole Mac, started.
public struct DiskBytes: Sendable, Equatable {
  public static let zero = DiskBytes(read: 0, written: 0)

  public var read: UInt64
  public var written: UInt64

  public init(read: UInt64, written: UInt64) {
    self.read = read
    self.written = written
  }

  /// What came on top of an earlier count. A count that is lower than before added nothing.
  func added(since earlier: DiskBytes) -> DiskBytes {
    DiskBytes(
      read: read - min(read, earlier.read), written: written - min(written, earlier.written))
  }
}

/// A process as it was seen at one moment.
public struct ProcessRecord: Sendable, Equatable, Identifiable {
  /// Identifies one process for its whole life. The system reuses process identifiers, so the
  /// identifier alone is not enough.
  public struct Key: Hashable, Sendable, Codable {
    public let pid: Int32
    public let startedAt: Date

    public init(pid: Int32, startedAt: Date) {
      self.pid = pid
      self.startedAt = startedAt
    }
  }

  public let pid: Int32
  public let parentPID: Int32
  public let groupID: Int32
  public let userID: UInt32
  public let startedAt: Date
  public let executablePath: String
  public let arguments: [String]
  public let workingDirectory: String?
  /// CPU time consumed since the process started.
  public let cpuTime: Duration
  public let residentBytes: UInt64
  public let isZombie: Bool
  public let hasTerminal: Bool
  /// Values of the environment variables on the marker list, where the system exposes them.
  public let markers: [String: String]
  /// CPU time of the children that finished and were collected by this process, with what those
  /// children had collected themselves. The system adds it all at once, when it hands a
  /// finished child over.
  public let collectedCPUTime: Duration
  /// The memory the system holds the process accountable for, without pages it shares or could
  /// give back at once. Nil for processes of other users.
  public let footprintBytes: UInt64?
  /// Nil for processes of other users.
  public let disk: DiskBytes?
  /// Whether the process has asked the system to throw away a polite request to end. One that
  /// listens for it through Dispatch has done so too, and still ends when asked.
  public let ignoresPoliteRequest: Bool
  /// Whether the system credits this process with the CPU time of each finished child twice. It
  /// does so when a process does not want to hear about its children ending.
  public let countsChildrenTwice: Bool
  /// Whether it is an application with an icon in the Dock.
  public let isInDock: Bool
  /// Whether macOS lists it among the running applications. Besides those in the Dock it lists what
  /// has only a menu, or waits for a key to be pressed anywhere.
  public let isListedAsApplication: Bool
  /// Whether somebody has stopped it for the time being, as Ctrl-Z does in a terminal. It does
  /// nothing then, and hears of nothing it is told before it goes on.
  public let isSuspended: Bool

  public init(
    pid: Int32,
    parentPID: Int32,
    groupID: Int32,
    userID: UInt32,
    startedAt: Date,
    executablePath: String,
    arguments: [String],
    workingDirectory: String?,
    cpuTime: Duration,
    residentBytes: UInt64,
    isZombie: Bool,
    hasTerminal: Bool,
    markers: [String: String],
    collectedCPUTime: Duration = .zero,
    footprintBytes: UInt64? = nil,
    disk: DiskBytes? = nil,
    ignoresPoliteRequest: Bool = false,
    countsChildrenTwice: Bool = false,
    isInDock: Bool = false,
    isListedAsApplication: Bool = false,
    isSuspended: Bool = false
  ) {
    self.pid = pid
    self.parentPID = parentPID
    self.groupID = groupID
    self.userID = userID
    self.startedAt = startedAt
    self.executablePath = executablePath
    self.arguments = arguments
    self.workingDirectory = workingDirectory
    self.cpuTime = cpuTime
    self.residentBytes = residentBytes
    self.isZombie = isZombie
    self.hasTerminal = hasTerminal
    self.markers = markers
    self.collectedCPUTime = collectedCPUTime
    self.footprintBytes = footprintBytes
    self.disk = disk
    self.ignoresPoliteRequest = ignoresPoliteRequest
    self.countsChildrenTwice = countsChildrenTwice
    self.isInDock = isInDock
    self.isListedAsApplication = isListedAsApplication
    self.isSuspended = isSuspended
  }

  public var key: Key { Key(pid: pid, startedAt: startedAt) }
  public var id: Key { key }

  /// The memory the process holds, as well as it is known.
  public var memoryBytes: UInt64 { footprintBytes ?? residentBytes }

  /// The last component of the executable path. Some packages of npm add `.exe` to it on every
  /// system, and that says nothing.
  public var name: String { executablePath.lastComponent.withoutExe }

  /// Whether it runs the program with this name, by its file or by the word it was started with.
  public func isProgram(named program: String) -> Bool {
    func isIts(_ path: String) -> Bool {
      // Their last letters tell nearly all processes apart, and this is asked on every look.
      (path.hasSuffix(program) || path.hasSuffix(".exe"))
        && path.lastComponent.withoutExe == program
    }
    // Of somebody else's process macOS may tell nothing but a name, and that is not enough.
    if executablePath.hasPrefix("/"), isIts(executablePath) { return true }
    // npm writes what it was asked to run over its own command line: `npm exec @openai/codex`.
    return arguments.first.map { isIts($0) && ($0.hasPrefix("/") || !$0.contains(" ")) } == true
  }

  /// The markers that say something about this process. What an engine was started with, everything
  /// it runs has as well, and that only says who started the engine.
  ///
  /// - Parameter engines: The root of each engine, and whatever else hands on what it has.
  public func ownMarkers(besides engines: [ProcessRecord]) -> [String: String] {
    markers.filter { name, value in !engines.contains { $0.markers[name] == value } }
  }
}

/// Every process visible at one moment.
public struct Snapshot: Sendable, Equatable {
  public let takenAt: Date
  /// How long the Mac had been awake by then. It stands still while the Mac sleeps, so the time
  /// between two snapshots is measured by it and not by the clock.
  public let awake: Duration
  public let processes: [ProcessRecord]

  /// - Parameter awake: When left out, snapshots are as far apart as their `takenAt`.
  public init(takenAt: Date, processes: [ProcessRecord], awake: Duration? = nil) {
    self.takenAt = takenAt
    self.processes = processes
    self.awake = awake ?? .seconds(takenAt.timeIntervalSinceReferenceDate)
  }
}
