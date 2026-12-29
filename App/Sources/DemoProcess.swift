#if DEBUG
  import AAMCore
  import Foundation

  /// One made-up process.
  ///
  /// Apart from launchd each has an identifier above the highest one macOS gives out, so that none
  /// of them can name a real process. Times are in seconds from the moment the demo is about, and
  /// most of them are below zero.
  nonisolated struct DemoProcess: Sendable {
    /// What it uses at every moment while it works at full speed.
    struct Work: Sendable, Equatable {
      static let none = Work()

      /// CPU use, in percent of one core.
      var cpu = 0.0
      /// What it reads from the disk and writes to it, in megabytes a second.
      var reads = 0.0
      var writes = 0.0

      /// Whether the app takes it for work.
      var counts: Bool { cpu >= 2 || reads + writes >= 0.1 }
    }

    let pid: Int32
    var parent: Int32
    let path: String
    var arguments: [String]
    var folder: String?
    /// The memory it holds, in megabytes.
    var megabytes: Double
    var start: Double
    /// When it ends by itself.
    var end: Double?
    /// When a look finds it for the first time, when that is later than its start.
    var firstSeen: Double?

    var work = Work.none
    /// When it worked for the last time, when it works no more.
    var lastWork: Double?
    /// Whether somebody has watched that. Otherwise it had been idle already.
    var isWatched = true
    /// Whether it has worked since its start without a break.
    var hasNoBreak = false
    /// What small calls it makes in a second, too few to show as CPU use.
    var calls = 0.0
    /// The CPU time of the children that have finished, in seconds.
    var childrenSeconds = 0.0

    /// The memory it shares with others or could give back at once, in megabytes.
    var shared: Double
    /// What it held when it had settled, for one that has grown since.
    var settledMegabytes: Double?

    var user = getuid()
    /// The process group. Nil for the one it leads.
    var group: Int32?
    var markers: [String: String] = [:]
    var hasTerminal = false
    var isInDock = false
    var isListed = false
    var ignoresPoliteRequest = false
    var isSuspended = false
    var isZombie = false
    var keepsAwake = false
    /// Whether macOS lets it run a virtual machine.
    var mayRunMachines = false

    /// For how many seconds an application stays when it is asked to quit. Nil for one that quits
    /// at once.
    var staysFor: Double?
    /// What it starts while it ends, and what goes on without it.
    var leaves: [DemoProcess] = []

    /// - Parameters:
    ///   - parent: What has started it.
    ///   - folder: The folder it works in.
    ///   - megabytes: The memory it holds.
    ///   - hours: How long it has run. The Mac was started less than eleven hours ago.
    init(
      _ pid: Int32, _ path: String, _ arguments: [String] = [], below parent: Int32 = 1,
      in folder: String? = nil, holds megabytes: Double, for hours: Double
    ) {
      self.pid = pid
      self.path = path
      self.arguments = arguments.isEmpty ? [path] : arguments
      self.parent = parent
      self.folder = folder
      self.megabytes = megabytes
      start = -(hours * 3600).rounded()
      shared = 12 + megabytes / 10
    }

    // MARK: What is special about it

    func with(_ change: (inout Self) -> Void) -> Self {
      var changed = self
      change(&changed)
      return changed
    }

    func working(_ cpu: Double, reads: Double = 0, writes: Double = 0) -> Self {
      with { $0.work = Work(cpu: cpu, reads: reads, writes: writes) }
    }

    /// - Parameter hours: How long ago it worked for the last time.
    func idle(for hours: Double) -> Self { with { $0.lastWork = -(hours * 3600).rounded() } }

    /// In the window of a terminal.
    var inTerminal: Self { with { $0.hasTerminal = true } }

    /// With an icon in the Dock.
    var inDock: Self {
      with {
        $0.isInDock = true
        $0.isListed = true
      }
    }

    /// Of another user. macOS tells little about such a process.
    func of(user: UInt32) -> Self { with { $0.user = user } }
  }

  /// CPU time in seconds, and bytes.
  nonisolated struct DemoUse: Sendable {
    var cpu = 0.0
    var read = 0.0
    var written = 0.0

    static func + (left: Self, right: Self) -> Self {
      Self(
        cpu: left.cpu + right.cpu, read: left.read + right.read,
        written: left.written + right.written)
    }
  }

  /// A process of the made-up Mac while it runs.
  nonisolated struct RunningProcess {
    private(set) var process: DemoProcess
    let key: ProcessRecord.Key
    /// What it had used by `since`.
    private var past: DemoUse
    private var pastCalls = 0.0
    private var since: Double
    /// 1 is full speed.
    private var speed = 1.0

    /// - Parameter seconds: When the demo begins to follow it.
    init(_ process: DemoProcess, startedAt: Date, from seconds: Double) {
      self.process = process
      key = ProcessRecord.Key(pid: process.pid, startedAt: startedAt)
      since = max(seconds, process.start)
      // Whoever does nothing has done something once.
      let before = max(0, since - process.start)
      let once = process.megabytes / 15
      past = DemoUse(
        cpu: process.work.cpu / 100 * before + (before > 0 ? once : 0),
        read: process.work.reads * 1e6 * before + (before > 0 ? once * 2e6 : 0),
        written: process.work.writes * 1e6 * before + (before > 0 ? once * 1e6 : 0))
    }

    mutating func setSpeed(_ speed: Double, at seconds: Double) {
      stop(at: seconds)
      self.speed = speed
    }

    mutating func setWork(_ work: DemoProcess.Work, at seconds: Double) {
      stop(at: seconds)
      process.work = work
    }

    private mutating func stop(at seconds: Double) {
      past = used(at: seconds)
      pastCalls = callCount(at: seconds)
      since = max(since, seconds)
    }

    /// Nobody works the same all the time. At the moment the demo is about each does what its row
    /// says, and afterwards some do more and others less.
    private func course(_ seconds: Double) -> Double {
      let length = 40 + Double(process.pid % 7) * 23
      let swing = min(0.3, 10 / max(1, process.work.cpu)) * (process.pid % 2 == 0 ? 1 : -1)
      return seconds - swing * length / (2 * .pi) * cos(2 * .pi * seconds / length)
    }

    func used(at seconds: Double) -> DemoUse {
      let worked = speed * max(0, course(max(since, seconds)) - course(since))
      return past
        + DemoUse(
          cpu: process.work.cpu / 100 * worked + 0.05 * untilLastWork(from: since, to: seconds),
          read: process.work.reads * 1e6 * worked, written: process.work.writes * 1e6 * worked)
    }

    /// The small calls it has made, or those its work takes.
    func calls(at seconds: Double) -> Int {
      1000 + Int(callCount(at: seconds))
    }

    private func callCount(at seconds: Double) -> Double {
      let rate = process.calls + (process.work.counts ? 40 : 0)
      return pastCalls + rate * max(0, seconds - since) + 40
        * untilLastWork(from: since, to: seconds)
    }

    /// For how long it has worked in a time, when it has stopped somewhere in there.
    private func untilLastWork(from start: Double, to end: Double) -> Double {
      process.lastWork.map { max(0, min(end, $0) - start) } ?? 0
    }

    // MARK: What a look finds

    /// - Parameter parent: What it hangs below by now.
    func record(at seconds: Double, below parent: Int32) -> ProcessRecord {
      let used = used(at: seconds)
      let held = UInt64(process.megabytes * 1_048_576)
      // Of another user's process nothing else is known.
      let isOwn = process.user == getuid()
      return ProcessRecord(
        pid: process.pid, parentPID: parent, groupID: process.group ?? process.pid,
        userID: process.user, startedAt: key.startedAt, executablePath: process.path,
        arguments: process.arguments, workingDirectory: isOwn ? process.folder : nil,
        cpuTime: .seconds(used.cpu),
        residentBytes: isOwn ? held + UInt64(process.shared * 1_048_576) : held,
        isZombie: process.isZombie, hasTerminal: process.hasTerminal, markers: process.markers,
        collectedCPUTime: .seconds(process.childrenSeconds), footprintBytes: isOwn ? held : nil,
        disk: isOwn ? DiskBytes(read: UInt64(used.read), written: UInt64(used.written)) : nil,
        ignoresPoliteRequest: process.ignoresPoliteRequest, isInDock: process.isInDock,
        isListedAsApplication: process.isListed, isSuspended: process.isSuspended)
    }
  }
#endif
