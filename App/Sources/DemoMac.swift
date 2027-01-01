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
    /// CPU use that no process accounts for, in percent of the whole Mac.
    static let untraced = 4.0
    /// How fast somebody is who was slowed down.
    static let slowSpeed = 0.3
    /// When a person slows something down, so that it has been slow for a while.
    private static let slowsDownAt = -300.0

    let scene: DemoScene
    private let shared: Mutex<State>

    init(_ scene: DemoScene) {
      self.scene = scene
      shared = Mutex(State(scene))
    }

    /// Whatever somebody wants to know or change, the time has gone on since the last time.
    func inside<Answer: Sendable>(_ work: (inout State) -> Answer) -> Answer {
      shared.withLock { state in
        state.catchUp()
        return work(&state)
      }
    }

    // MARK: Its time

    var now: Date { inside { $0.date } }
    var awake: Duration { inside { $0.awake } }

    /// Has the Sampler look at the time before the moment the demo is about. Then that goes on by
    /// itself.
    func begin(with sampler: Sampler, store: Store?) async {
      let looks = looksBefore
      // The Sampler asks launchd beside its looks, at most every 30 s. The two answers that tell
      // what is new and what goes on failing have to be there before the next look.
      let second = looks.first { $0 >= looks[0] + 30 }
      for seconds in looks {
        inside { $0.clock = .stopped(at: seconds) }
        let sample = await sampler.tick([.launchItems, .signatures])
        if seconds == looks[0] { await waitForLaunchd(answers: 1) }
        if seconds == second { await waitForLaunchd(answers: 2) }
        if seconds == Self.slowsDownAt { await slowDown(from: sample, store: store) }
      }
      inside { $0.clock = .running(since: .now) }
    }

    /// When the Sampler looks before the demo begins. In the last ten minutes it does so often
    /// enough to tell how the load went. Before them once in 50 s is enough: a look stands for the
    /// time since the one before, up to a minute.
    private var looksBefore: [Double] {
      let first = -scene.leadIn
      return Array(stride(from: first, to: -600, by: 50))
        + Array(stride(from: max(first, -600), to: 0, by: 10))
    }

    private func waitForLaunchd(answers: Int) async {
      for _ in 0..<400 where inside({ $0.answers < answers }) {
        try? await Task.sleep(for: .milliseconds(5))
      }
      // The Sampler has to take it in as well.
      try? await Task.sleep(for: .milliseconds(5))
    }

    /// Slows down what a person has slowed down, as they do it in the app.
    private func slowDown(from sample: Sample, store: Store?) async {
      let reading = sample.observation
      let proposer = CleanupProposer(
        reading: reading,
        planner: CleanupPlanner(ownUser: getuid(), protectingAppIn: reading.tree),
        memory: sample.memory, findings: sample.findings, groups: sample.groups, requests: [],
        facts: sample.facts)
      for process in scene.slowed.compactMap(reading.tree.process) {
        let subject = CleanupSubject.process(process.key, withWhatItStarted: true)
        guard let slowdown = proposer.slowdown(of: subject) else { continue }
        _ = await slowDown(slowdown, from: reading.snapshot, store: store)
      }
    }

    // MARK: What happens there

    /// Takes the next step of the scene.
    ///
    /// - Returns: What has happened, as it is told in the terminal.
    func takeStep() -> String {
      let steps = scene.steps
      return inside { state in
        guard state.stepsTaken < steps.count else { return "No step is left." }
        let step = steps[state.stepsTaken]
        state.stepsTaken += 1
        for event in step.events { state.happen(event) }
        return "Step \(state.stepsTaken) of \(steps.count): \(step.text)"
      }
    }

    /// - Parameter speed: 1 is full speed.
    func setSpeed(of processes: [ProcessRecord.Key], to speed: Double) {
      inside { state in
        for key in processes { state.setSpeed(speed, of: key) }
      }
    }
  }

  // MARK: How it is

  nonisolated extension DemoMac {
    enum Clock {
      /// So many seconds from the moment the demo is about.
      case stopped(at: Double)
      case running(since: SuspendingClock.Instant)
    }

    struct State: Sendable {
      /// What happens at some moment by itself.
      private enum Change {
        case end([ProcessRecord.Key])
        case work(Int32, DemoProcess.Work)
      }

      var clock: Clock
      private(set) var running: [Int32: RunningProcess] = [:]
      private(set) var network: DemoNetwork
      private(set) var sessions: [SessionID: SessionState] = [:]
      private(set) var tellsWhoKeepsAwake = true
      var stepsTaken = 0
      /// How often launchd was asked.
      var answers = 0

      /// Who is not in any look yet, the next one last.
      private var upcoming: [DemoProcess]
      private var changes: [(at: Double, change: Change)] = []
      private let begin: Double
      /// How long the Mac has slept since the demo began.
      private var slept = 0.0
      /// What everybody had used who is not there any more.
      private(set) var gone = DemoUse()

      init(_ scene: DemoScene) {
        begin = -scene.leadIn
        clock = .stopped(at: begin)
        network = scene.network
        upcoming = scene.processes.sorted {
          ($0.firstSeen ?? $0.start) > ($1.firstSeen ?? $1.start)
        }
        catchUp()
      }

      /// Where its time stands, in seconds from the moment the demo is about. It stands still while
      /// the Mac sleeps.
      var seconds: Double {
        switch clock {
        case .stopped(let seconds): seconds
        case .running(let start): start.duration(to: .now) / .seconds(1)
        }
      }

      var date: Date { date(at: seconds) }
      var awake: Duration {
        .seconds(DemoHistory.now.timeIntervalSince(DemoHistory.lastStart) + seconds)
      }

      private func date(at seconds: Double) -> Date { DemoHistory.now + seconds + slept }

      // MARK: Who comes and goes

      /// Lets happen what has become due.
      mutating func catchUp() {
        let seconds = seconds
        while let next = upcoming.last, next.firstSeen ?? next.start <= seconds {
          upcoming.removeLast()
          start(next, at: date(at: next.start))
        }
        let due = running.values.filter { $0.process.end.map { $0 <= seconds } == true }
        if !due.isEmpty { end(due.map(\.key)) }
        for (at, change) in changes where at <= seconds {
          switch change {
          case .end(let keys): end(keys)
          case .work(let pid, let work): running[pid]?.setWork(work, at: seconds)
          }
        }
        changes.removeAll { $0.at <= seconds }
      }

      private mutating func start(_ process: DemoProcess, at date: Date) {
        running[process.pid] = RunningProcess(process, startedAt: date, from: begin)
      }

      /// - Returns: Those that were still there.
      @discardableResult
      mutating func end(_ keys: [ProcessRecord.Key]) -> [ProcessRecord.Key] {
        let seconds = seconds
        return keys.filter { key in
          guard let ending = running[key.pid], ending.key == key else { return false }
          gone = gone + ending.used(at: seconds)
          running[key.pid] = nil
          for left in ending.process.leaves {
            start(
              left.with {
                $0.start = seconds
                $0.parent = 1
                $0.group = ending.process.group ?? key.pid
              }, at: date(at: seconds))
          }
          return true
        }
      }

      /// Applications may quit later than the app has waited for them.
      mutating func quitLater(_ keys: [ProcessRecord.Key], after wait: Double) {
        changes.append((at: seconds + wait, change: .end(keys)))
      }

      mutating func setSpeed(_ speed: Double, of key: ProcessRecord.Key) {
        let seconds = seconds
        guard running[key.pid]?.key == key else { return }
        running[key.pid]?.setSpeed(speed, at: seconds)
      }

      mutating func happen(_ event: DemoStep.Event) {
        let seconds = seconds
        switch event {
        case .start(let process):
          start(process.with { $0.start = seconds }, at: date(at: seconds))
        case .end(let pid): end([running[pid]?.key].compactMap(\.self))
        case .connect(let client): network.clients.append(client)
        case .session(let id, let state): sessions[id] = state
        case .work(let pid, let work): running[pid]?.setWork(work, at: seconds)
        case .workFor(let duration, let pid, let work):
          running[pid]?.setWork(work, at: seconds)
          changes.append((at: seconds + duration, change: .work(pid, .none)))
        case .sleep(let duration): slept += duration
        case .hideWhoKeepsAwake: tellsWhoKeepsAwake = false
        }
      }

      // MARK: What a look finds

      /// Whoever has started a process and is gone has handed it to launchd.
      func records() -> [ProcessRecord] {
        let seconds = seconds
        return running.values.map { running in
          let parent = running.process.parent
          return running.record(
            at: seconds, below: self.running[parent] == nil ? min(parent, 1) : parent)
        }.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
      }
    }
  }
#endif
