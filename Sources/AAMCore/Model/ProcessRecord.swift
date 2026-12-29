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
  public struct Key: Hashable, Sendable {
    public let pid: Int32
    /// Seconds since the reference date, which is all a `Date` holds. How much room one takes is
    /// known only once the program runs. A look copies thousands of keys, and with one inside each
    /// copy would have to ask.
    package let start: TimeInterval

    public init(pid: Int32, startedAt: Date) {
      self.pid = pid
      start = startedAt.timeIntervalSinceReferenceDate
    }

    public var startedAt: Date { Date(timeIntervalSinceReferenceDate: start) }

    /// Hardly ever have two processes had the same identifier, and to go by it alone is quicker.
    public func hash(into hasher: inout Hasher) { hasher.combine(pid) }
  }

  /// What stays the same for as long as a process runs its program. Every look hands thousands of
  /// records around, so it is one thing to hold on to instead of four.
  package final class Origin: Sendable, Equatable {
    let executablePath: String
    let arguments: [String]
    let workingDirectory: String?
    let markers: [String: String]
    /// What it has to do with virtual machines, which every look asks about each process.
    let virtualMachines: VirtualMachineProgram?
    /// What the program is called. Every look compares it many times.
    let name: String
    /// The program in the first word it was started with, which every look compares as well. Nil
    /// when that is no program: npm writes what it was asked to run over its own command line, as
    /// in `npm exec @openai/codex`, and Bundler does it with `/opt/gems/bin/rspec spec/codex`.
    let startedAs: String?

    package init(
      executablePath: String, arguments: [String] = [], workingDirectory: String? = nil,
      markers: [String: String] = [:]
    ) {
      self.executablePath = executablePath
      self.arguments = arguments
      self.workingDirectory = workingDirectory
      virtualMachines = VirtualMachineProgram(path: executablePath, arguments: arguments)
      self.markers = markers
      name = executablePath.lastComponent.withoutPackaging
      startedAs = arguments.first.flatMap { [name] word in
        guard word.containsBytes(of: " ") else { return word.lastComponent.withoutPackaging }
        // Of what an interpreter runs, the whole command line may stand in this one word.
        let isTitle =
          !word.hasPrefix("/") || CommandGrammar.of(CommandGrammar.family(of: name)) != nil
        return isTitle ? nil : word.lastComponent.withoutPackaging
      }
    }

    package static func == (left: Origin, right: Origin) -> Bool {
      left === right
        || left.executablePath == right.executablePath && left.arguments == right.arguments
          && left.workingDirectory == right.workingDirectory && left.markers == right.markers
    }
  }

  public let key: Key
  public let parentPID: Int32
  public let groupID: Int32
  public let userID: UInt32
  let origin: Origin
  /// CPU time consumed since the process started.
  public let cpuTime: Duration
  public let residentBytes: UInt64
  public let isZombie: Bool
  public let hasTerminal: Bool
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
    self.init(
      key: Key(pid: pid, startedAt: startedAt), parentPID: parentPID, groupID: groupID,
      userID: userID,
      origin: Origin(
        executablePath: executablePath, arguments: arguments, workingDirectory: workingDirectory,
        markers: markers),
      cpuTime: cpuTime, residentBytes: residentBytes, isZombie: isZombie, hasTerminal: hasTerminal,
      collectedCPUTime: collectedCPUTime, footprintBytes: footprintBytes, disk: disk,
      ignoresPoliteRequest: ignoresPoliteRequest, countsChildrenTwice: countsChildrenTwice,
      isInDock: isInDock, isListedAsApplication: isListedAsApplication, isSuspended: isSuspended)
  }

  /// - Parameter origin: Whoever looks again and again hands over the same one for as long as the
  ///   process runs its program.
  package init(
    key: Key, parentPID: Int32, groupID: Int32, userID: UInt32, origin: Origin,
    cpuTime: Duration, residentBytes: UInt64, isZombie: Bool, hasTerminal: Bool,
    collectedCPUTime: Duration, footprintBytes: UInt64?, disk: DiskBytes?,
    ignoresPoliteRequest: Bool, countsChildrenTwice: Bool, isInDock: Bool,
    isListedAsApplication: Bool, isSuspended: Bool
  ) {
    self.key = key
    self.parentPID = parentPID
    self.groupID = groupID
    self.userID = userID
    self.origin = origin
    self.cpuTime = cpuTime
    self.residentBytes = residentBytes
    self.isZombie = isZombie
    self.hasTerminal = hasTerminal
    self.collectedCPUTime = collectedCPUTime
    self.footprintBytes = footprintBytes
    self.disk = disk
    self.ignoresPoliteRequest = ignoresPoliteRequest
    self.countsChildrenTwice = countsChildrenTwice
    self.isInDock = isInDock
    self.isListedAsApplication = isListedAsApplication
    self.isSuspended = isSuspended
  }

  public var id: Key { key }
  public var pid: Int32 { key.pid }
  public var startedAt: Date { key.startedAt }

  public var executablePath: String { origin.executablePath }
  public var arguments: [String] { origin.arguments }
  public var workingDirectory: String? { origin.workingDirectory }
  /// Values of the environment variables on the marker list, where the system exposes them.
  public var markers: [String: String] { origin.markers }

  /// The memory the process holds, as well as it is known.
  public var memoryBytes: UInt64 { footprintBytes ?? residentBytes }

  /// Whether anybody could tell what it uses. Whatever runs holds some memory and has used some CPU
  /// time, and a zombie is known to hold nothing.
  public var isMeasured: Bool { isZombie || memoryBytes > 0 || cpuTime > .zero }

  /// The last component of the executable path. Some packages of npm add `.exe` to it on every
  /// system, and that says nothing.
  public var name: String { origin.name }

  /// Whether it runs the program with this name, by its file or by the word it was started with.
  public func isProgram(named program: String) -> Bool {
    // Of somebody else's process macOS may tell nothing but a name, and that is not enough.
    name == program && executablePath.hasPrefix("/") || origin.startedAs == program
  }

  /// What the program of OpenCode is called. The desktop application starts the shared server from
  /// a copy that goes by another name, and by a third one in what developers build. The command was
  /// called `opencode2` before, and the build that runs on Node still has a name like that.
  package static let openCodeNames = [
    "opencode", "opencode-cli", "opencode-cli-dev", "opencode2", "opencode2-node",
  ]

  /// Whether it runs the program of OpenCode, by whichever of its names.
  package var isOpenCode: Bool { openCodeArguments != nil }

  /// The program and its arguments, without the interpreter that starts a development build.
  package var openCodeArguments: ArraySlice<String>? {
    if name == "bun", let source = openCodeSource { return source }
    // All of them begin alike. That tells nearly all processes apart, and this is asked about each
    // of them on every look.
    guard name.hasPrefix("opencode") || origin.startedAs?.hasPrefix("opencode") == true
    else { return nil }
    return Self.openCodeNames.contains { isProgram(named: $0) } ? arguments[...] : nil
  }

  /// A server starts with the absolute path. A window may start in the checkout, and Bun may
  /// already have changed folders. The same script name in another project says nothing.
  var openCodeSource: ArraySlice<String>? {
    guard name == "bun", origin.startedAs == "bun" else { return nil }
    var words = arguments.dropFirst()
    if words.first == "run" { words = words.dropFirst() }
    let changesFolder = words.starts(with: ["--cwd", "packages/cli"])
    if changesFolder { words = words.dropFirst(2) }
    guard let script = words.first else { return nil }
    let entry = "/opencode/packages/cli/src/index.ts"
    if script.hasPrefix("/") { return script.hasSuffix(entry) ? words : nil }
    guard let directory = workingDirectory, directory.hasPrefix("/") else { return nil }
    let file = script.hasPrefix("./") ? String(script.dropFirst(2)) : script
    if file == "src/index.ts" {
      return directory.hasSuffix("/opencode/packages/cli")
        || changesFolder && directory.hasSuffix("/opencode") ? words : nil
    }
    return !changesFolder && file == "packages/cli/src/index.ts" && directory.hasSuffix("/opencode")
      ? words : nil
  }

  /// The markers that say something about this process. What an engine was started with, everything
  /// it runs has as well, and that only says who started the engine.
  ///
  /// - Parameter engines: The root of each engine, and whatever else hands on what it has.
  public func ownMarkers(besides engines: [ProcessRecord]) -> [String: String] {
    markers.filter { name, value in !engines.contains { $0.markers[name] == value } }
  }
}

extension ProcessRecord.Origin: CustomStringConvertible {
  /// Nothing of what the process was started with, which can be private.
  package var description: String { executablePath }
}

extension ProcessRecord.Key: Codable {
  private enum CodingKeys: CodingKey { case pid, startedAt }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      pid: try values.decode(Int32.self, forKey: .pid),
      startedAt: try values.decode(Date.self, forKey: .startedAt))
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(pid, forKey: .pid)
    try values.encode(startedAt, forKey: .startedAt)
  }
}

/// Every process visible at one moment.
public struct Snapshot: Sendable, Equatable {
  public let takenAt: Date
  /// How long the Mac had been awake by then. It stands still while the Mac sleeps, so the time
  /// between two snapshots is measured by it and not by the clock.
  public let awake: Duration
  public let processes: [ProcessRecord]
  /// Whether what the processes of other users use was read for this snapshot. Otherwise it is what
  /// was known before, and nothing when that was never read.
  public let hasReadOtherUsers: Bool

  /// - Parameter awake: When left out, snapshots are as far apart as their `takenAt`.
  public init(
    takenAt: Date, processes: [ProcessRecord], awake: Duration? = nil,
    hasReadOtherUsers: Bool = true
  ) {
    self.takenAt = takenAt
    self.processes = processes
    self.awake = awake ?? .seconds(takenAt.timeIntervalSinceReferenceDate)
    self.hasReadOtherUsers = hasReadOtherUsers
  }
}
