#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation
  import Synchronization

  /// A made-up Mac that goes on like a real one, for looking at the app without showing or touching
  /// anything real: start a debug build with `-demo YES`.
  ///
  /// The Sampler looks at it as it looks at the Mac the app runs on, and whatever a person does in
  /// demo mode happens here and nowhere else. Its time is its own: it begins a few minutes before
  /// `DemoHistory.now` and goes on from there.
  nonisolated final class DemoMac: Sendable {
    /// How long the Sampler has looked at it when the demo begins, in seconds. It tells how the load
    /// went, and what lasts, only from what it has seen.
    static let leadIn = 600.0
    /// CPU use that no process accounts for, in percent of the whole Mac.
    private static let untraced = 4.0
    /// What the system itself holds.
    private static let heldBySystem = 4.5 * 1_073_741_824

    private enum Clock {
      /// So many seconds from the moment the demo is about.
      case stopped(at: Double)
      case running(since: SuspendingClock.Instant)
    }

    private struct State {
      var clock = Clock.stopped(at: -DemoMac.leadIn)
      var running: [Int32: RunningProcess]
      /// The CPU time of what has ended, in seconds, and what that had moved from and to the disk.
      var gone = (cpu: 0.0, read: 0.0, written: 0.0)

      /// Where its time stands, in seconds from the moment the demo is about.
      var seconds: Double {
        switch clock {
        case .stopped(let seconds): seconds
        case .running(let start): start.duration(to: .now) / .seconds(1)
        }
      }
    }

    let scene: DemoScene
    private let inside: Mutex<State>

    init(_ scene: DemoScene) {
      self.scene = scene
      inside = Mutex(
        State(
          running: Dictionary(
            uniqueKeysWithValues: scene.processes.map { ($0.pid, RunningProcess($0)) })))
    }

    // MARK: Its time

    private static func date(at seconds: Double) -> Date { DemoHistory.now + seconds }

    /// How long it had been awake. It has not slept since it was started.
    private static func awake(at seconds: Double) -> Duration {
      .seconds(DemoHistory.now.timeIntervalSince(DemoHistory.lastStart) + seconds)
    }

    var now: Date { Self.date(at: inside.withLock { $0.seconds }) }
    var awake: Duration { Self.awake(at: inside.withLock { $0.seconds }) }

    /// Has the Sampler look at the minutes before the moment the demo is about. Then the time goes
    /// on by itself.
    func begin(with sampler: Sampler) async {
      for seconds in stride(from: -Self.leadIn, to: 0, by: 10) {
        inside.withLock { $0.clock = .stopped(at: seconds) }
        _ = await sampler.tick([.launchItems, .signatures])
      }
      inside.withLock { $0.clock = .running(since: .now) }
    }

    // MARK: What happens to its processes

    /// - Returns: Those that were still there.
    func leave(_ processes: some Sequence<ProcessRecord.Key>) -> [ProcessRecord.Key] {
      inside.withLock { state in
        let seconds = state.seconds
        return processes.filter { key in
          guard let process = state.running[key.pid], process.key == key else { return false }
          let used = process.used(at: seconds)
          state.gone.cpu += used.cpu
          state.gone.read += used.read
          state.gone.written += used.written
          state.running[key.pid] = nil
          return true
        }
      }
    }

    /// - Parameter speed: 1 is full speed.
    func setSpeed(of processes: [ProcessRecord.Key], to speed: Double) {
      inside.withLock { state in
        let seconds = state.seconds
        for key in processes where state.running[key.pid]?.key == key {
          state.running[key.pid]?.setSpeed(speed, at: seconds)
        }
      }
    }
  }

  /// A process of the made-up Mac while it runs.
  private nonisolated struct RunningProcess {
    let process: DemoProcess
    /// How long it has worked at full speed, in seconds, up to `since`.
    private var worked: Double
    private var since = -DemoMac.leadIn
    private var speed = 1.0

    init(_ process: DemoProcess) {
      self.process = process
      worked = max(0, process.hours * 3600 - DemoMac.leadIn)
    }

    var key: ProcessRecord.Key { process.key }

    mutating func setSpeed(_ speed: Double, at seconds: Double) {
      worked = worked(at: seconds)
      since = seconds
      self.speed = speed
    }

    /// Nobody works the same all the time. At the moment the demo is about each does what its row
    /// says.
    private func worked(at seconds: Double) -> Double {
      let length = 40 + Double(process.pid % 7) * 23
      func course(_ seconds: Double) -> Double {
        seconds - 0.3 * length / (2 * .pi) * cos(2 * .pi * seconds / length)
      }
      return worked + speed * (course(seconds) - course(since))
    }

    /// The CPU time in seconds, and the bytes read and written.
    func used(at seconds: Double) -> (cpu: Double, read: Double, written: Double) {
      let worked = worked(at: seconds)
      // Whoever does nothing has done something once.
      let once = process.cpu == 0 ? process.megabytes / 15 : 0
      return (
        cpu: process.cpu / 100 * worked + once, read: process.reads * 1e6 * worked + once * 2e6,
        written: process.writes * 1e6 * worked + once * 1e6
      )
    }
  }

  // MARK: What the Sampler looks at

  nonisolated extension DemoMac: SamplingSource {
    func snapshot() -> Snapshot {
      inside.withLock { state in
        let seconds = state.seconds
        let processes = state.running.values.map { running in
          let process = running.process
          let used = running.used(at: seconds)
          let held = UInt64(process.megabytes * 1_048_576)
          // Of another user's process nothing else is known. What is resident is not what a process
          // holds: here it is twice as much, so that a view showing the wrong one stands out.
          let isOwn = process.user == getuid()
          return ProcessRecord(
            pid: process.pid,
            parentPID: state.running[process.parent] == nil
              ? min(process.parent, 1) : process.parent,
            groupID: process.pid, userID: process.user, startedAt: process.key.startedAt,
            executablePath: process.path, arguments: process.arguments,
            workingDirectory: isOwn ? process.folder : nil, cpuTime: .seconds(used.cpu),
            residentBytes: isOwn ? 2 * held : held, isZombie: false,
            hasTerminal: process.hasTerminal, markers: [:], footprintBytes: isOwn ? held : nil,
            disk: isOwn ? DiskBytes(read: UInt64(used.read), written: UInt64(used.written)) : nil,
            ignoresPoliteRequest: process.ignoresPoliteRequest, isInDock: process.isInDock,
            isListedAsApplication: process.isInDock)
        }
        return Snapshot(
          takenAt: Self.date(at: seconds),
          processes: processes.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) },
          awake: Self.awake(at: seconds))
      }
    }

    func snapshot(refreshingOtherUsers: Bool) -> Snapshot { snapshot() }
  }

  nonisolated extension DemoMac: MachineSource {
    func counters() -> MachineCounters? {
      inside.withLock { state in
        let seconds = state.seconds
        let awake = Self.awake(at: seconds)
        let cores = DemoHistory.mac.cores
        let all = Double(cores) * (awake / .seconds(1))
        let used = state.running.values.map { $0.used(at: seconds) }
        let held = state.running.values.reduce(Self.heldBySystem) {
          $0 + $1.process.megabytes * 1_048_576
        }
        // The kernel counts a hundred ticks a second for each core.
        return MachineCounters(
          takenAt: Self.date(at: seconds), startedAt: DemoHistory.lastStart, awake: awake,
          cores: cores,
          busyTicks: UInt64(
            100 * (used.reduce(state.gone.cpu) { $0 + $1.cpu } + Self.untraced / 100 * all)),
          totalTicks: UInt64(100 * all),
          disk: DiskBytes(
            read: UInt64(used.reduce(state.gone.read) { $0 + $1.read }),
            written: UInt64(used.reduce(state.gone.written) { $0 + $1.written })),
          memory: MachineMemory(
            physical: DemoHistory.mac.memory, used: UInt64(held), swapUsed: 1_288_490_189,
            freed: 2_469_606_195, pressure: .normal))
      }
    }
  }

  nonisolated extension DemoMac: SocketSource {
    func table(of pids: [Int32]) -> SocketTable {
      let running = Set(snapshot().processes.map(\.pid))
      return SocketTable(listeners: scene.listeners.filter { running.contains($0.pid) })
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? { scene.foreignListeners }
  }

  /// Nobody on it does anything too small to show in the Idle time.
  nonisolated extension DemoMac: StillnessSource {
    func signs(of pids: [Int32]) -> StillnessSigns? {
      StillnessSigns(calls: Dictionary(uniqueKeysWithValues: Set(pids).map { ($0, 1000) }))
    }
  }

  nonisolated extension DemoMac: MachineRightsSource {
    func holders(among processes: [ProcessRecord]) -> Set<Int32> { [] }
  }

  nonisolated extension DemoMac: LaunchItemSource {
    func state() -> LaunchState? { LaunchState(readAt: now) }
  }

  nonisolated extension DemoMac: SignatureSource {
    func known(_ path: String) -> CodeSignature? { read(path) }

    func read(_ path: String) -> CodeSignature {
      let isApple = ["/System/", "/usr/", "/bin/", "/sbin/"].contains { path.hasPrefix($0) }
      return CodeSignature(
        signer: isApple ? .apple : .developer(name: "Example Inc.", team: "EXAMPLE000"),
        identifier: nil)
    }
  }
#endif
