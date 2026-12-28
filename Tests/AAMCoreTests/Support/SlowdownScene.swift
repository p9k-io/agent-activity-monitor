import AAMCore
import Foundation

/// A Mac that is looked at again and again while something on it is slowed down.
struct SlowdownScene {
  var watch = SlowdownWatch()
  /// What is written down.
  var records: [Slowdown] = []
  var processes: [ProcessRecord]
  var engines: [ProcessRecord] = []
  /// Of these processes the app is one, or runs in it.
  var protected: Set<Int32> = []
  /// Nil when launchd has said nothing yet.
  var launch: LaunchState? = LaunchState(readAt: epoch.addingTimeInterval(1_000_000))
  /// Seconds on the clock of this Mac.
  private(set) var now: TimeInterval = 0
  /// How long it has been awake.
  private(set) var awake: TimeInterval = 0

  /// The app looks for the first time. Nothing is slowed down, and all of these have run for a
  /// minute.
  init(_ processes: ProcessRecord...) {
    self.processes = processes
    look(after: 60)
  }

  /// A build with a worker, slowed down, below a shell that is not.
  static func building() -> SlowdownScene {
    var scene = SlowdownScene(
      .make(90, path: "/bin/zsh"), .make(100, parent: 90, path: "/opt/bin/gradle"),
      .make(101, parent: 100, group: 100))
    scene.slowDown(100, 101)
    scene.look()
    return scene
  }

  /// The app has crashed. Whoever starts it next knows nothing but the records.
  func restarted() -> SlowdownScene {
    var scene = self
    scene.watch = SlowdownWatch()
    return scene
  }

  // MARK: What happens on it

  /// Starts something a second after the last look.
  ///
  /// - Parameter group: Who leads its process group. Without it, it is in that of its parent.
  @discardableResult
  mutating func start(
    _ pid: Int32, below parent: Int32 = 1, group: Int32? = nil, path: String = "/opt/bin/worker",
    arguments: [String] = [], user: UInt32 = 501, after seconds: TimeInterval = 1
  ) -> ProcessRecord {
    let inherited = processes.first { $0.pid == parent }?.groupID
    let process = ProcessRecord.make(
      pid, parent: parent, group: group ?? inherited, path: path, arguments: arguments, user: user,
      startedAfter: now + seconds)
    processes.append(process)
    return process
  }

  /// What a process has started goes on, and launchd is its parent then.
  mutating func end(_ pids: Int32...) {
    for pid in pids {
      processes.removeAll { $0.pid == pid }
      for child in processes where child.parentPID == pid {
        change(child.pid) { $0.with(parent: 1) }
      }
    }
  }

  mutating func change(_ pid: Int32, _ change: (ProcessRecord) -> ProcessRecord) {
    processes = processes.map { $0.pid == pid ? change($0) : $0 }
  }

  /// A person slows some processes down, and the app writes that down.
  mutating func slowDown(_ pids: Int32...) {
    let keys = pids.compactMap { pid in processes.first { $0.pid == pid }?.key }
    let slowdown = Slowdown(
      root: keys[0], name: "worker", members: keys, since: epoch.addingTimeInterval(now))
    let earlier = records.firstIndex { $0.id == slowdown.id }.map { records.remove(at: $0) }
    records.append(slowdown.after(earlier))
  }

  // MARK: Looking at it

  /// - Parameters:
  ///   - seconds: How much the clock goes on. Below zero it was set back.
  ///   - confirming: Whether the app gives full speed to whoever the look names, and says so.
  ///   - writing: Whether what has changed can be written down.
  @discardableResult
  mutating func look(
    after seconds: TimeInterval = 10, confirming: Bool = true, writing: Bool = true,
    reading isReadable: Bool = true
  ) -> SlowdownWatch.Judgement {
    now += seconds
    awake += seconds < 0 ? 10 : seconds
    let judgement = watch.judge(
      isReadable ? records : nil,
      at: .of(
        processes, at: epoch.addingTimeInterval(now), awake: .seconds(awake),
        engines: engines.map { Engine(root: $0.key, harness: .openCode, comesBack: true) }),
      launch: launch, planner: CleanupPlanner(ownUser: 501, protected: protected))
    if writing { write(judgement.changes) }
    if confirming { watch.didGiveFullSpeed(to: judgement.fullSpeed, at: .seconds(awake)) }
    return judgement
  }

  /// A person asks for full speed, and the app looks at once.
  mutating func fullSpeed() -> SlowdownWatch.Judgement {
    watch.end([records[0].root])
    return look(after: 0.1)
  }

  /// How many more looks it takes until nothing is written down any more. Nil when one of them finds
  /// somebody who is slow or has to get their full speed back.
  mutating func looksUntilOver() -> Int? {
    for number in 1...5 {
      let judgement = look()
      guard judgement.slowed.isEmpty, judgement.fullSpeed.isEmpty else { return nil }
      if records.isEmpty { return number }
    }
    return nil
  }

  private mutating func write(_ changes: [SlowdownWatch.Change]) {
    for change in changes {
      guard let place = records.firstIndex(where: { $0.id == change.id }) else { continue }
      if change.isOver {
        records.remove(at: place)
      } else {
        records[place].members.removeAll(where: change.left.contains)
        records[place].members += change.joined
      }
    }
  }
}

extension SlowdownWatch.Judgement {
  var slowedPIDs: [Int32] { slowed.map(\.pid).sorted() }
  var fullSpeedPIDs: [Int32] { fullSpeed.map(\.pid) }
}

extension ProcessRecord {
  /// The same process with something changed about it.
  func with(
    parent: Int32? = nil, path: String? = nil, arguments: [String]? = nil, user: UInt32? = nil,
    zombie: Bool? = nil
  ) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parent ?? parentPID, groupID: groupID, userID: user ?? userID,
      startedAt: startedAt, executablePath: path ?? executablePath,
      arguments: arguments ?? self.arguments, workingDirectory: workingDirectory, cpuTime: cpuTime,
      residentBytes: residentBytes, isZombie: zombie ?? isZombie, hasTerminal: hasTerminal,
      markers: markers)
  }
}
