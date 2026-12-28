import Foundation

/// How long some processes have been seen doing nothing, all of them together.
///
/// The Idle time knows real work. A single small request, or a script that looks for something once
/// a minute, needs less than that, and shows in what is counted here.
struct QuietTime: Sendable {
  /// What a process has counted since it started.
  struct Totals: Sendable {
    let cpu: Duration
    /// That of the children it has seen end.
    let collected: Duration
    /// How often it has called the system. Nil when nobody can tell.
    let calls: Int?
  }

  /// What one look has found out about the processes.
  struct Signs {
    let totals: [Int32: Totals]
    /// How long ago the last of them worked by its Idle time. Nil when one works right now, and
    /// when nobody can tell.
    let rest: Duration?
    /// What tells small work from noise. Nil when macOS did not say who is connected with whom, or
    /// who keeps the Mac awake.
    let details: Details?
    /// Whether the time since the look before counts. It does not while nobody can tell whose the
    /// processes are.
    let counts: Bool
  }

  struct Details {
    /// The first process of the test browser each one is a part of, for those that are.
    let browsers: [Int32: Int32]
    /// Those that wait for others to connect to them.
    let listening: Set<Int32>
    /// How often each process calls the system in half a minute without doing anything, for those
    /// that do.
    let callsAtRest: [Int32: Int]
  }

  /// What they have been quiet in.
  ///
  /// That they did nothing says how long nobody has needed them, and only for as long as all of
  /// this stays as it is: whoever has just closed a connection, a window or a script may be the one
  /// who needs them next, and what they did together may come out only afterwards.
  struct Circumstances: Sendable {
    /// Whose a process is, or was.
    struct Owner: Sendable, Equatable {
      /// The Session it belongs to, or the one it has outlived.
      let session: SessionID?
      let hasOutlivedIt: Bool
      let engine: ProcessRecord.Key?
      /// Whether it may be of a Session that is open or of an engine, and nobody can tell.
      let isUnknown: Bool
    }

    /// All of them.
    var members: Set<ProcessRecord.Key>
    /// Whoever has started them, or was given them, and still runs.
    var starters: Set<ProcessRecord.Key>
    /// Whose they are. Nil when this look cannot tell that of all of them.
    var owners: [ProcessRecord.Key: Owner]?
    /// Everybody else each of them is connected with, for those that are. Nil when nobody has read
    /// that.
    var connected: [ProcessRecord.Key: Set<ProcessRecord.Key>]?

    /// Takes over what a later look has found out. What that could not tell stays as it was, so the
    /// next one that can is compared with this.
    ///
    /// - Returns: Whether anything is different.
    fileprivate mutating func become(_ now: Circumstances) -> Bool {
      let before = self
      members = now.members
      starters = now.starters
      owners = now.owners ?? owners
      connected = now.connected ?? connected
      return members != before.members || starters != before.starters
        || before.owners.map { $0 != owners } ?? false
        || before.connected.map { $0 != connected } ?? false
    }
  }

  /// How long all of them have done nothing.
  private(set) var length = Duration.zero
  /// All the time that was ever added to that. It never begins anew.
  private var total = Duration.zero
  /// Whether nothing was going on at the look before, as far as somebody could tell.
  private var wasAtRest: Bool
  private var latest: [Int32: Totals]
  /// The totals when the window began that goes on now, and when that was, by the time somebody has
  /// looked.
  private var start: (totals: [Int32: Totals], at: Duration)
  /// How often in a second each of those that listen has called the system in its quietest window.
  private var quietest: [Int32: Double] = [:]
  /// The windows since `length` began that would be work beside a quieter one, by process. Only
  /// those with more calls than all after them, because nobody will ever ask about the others.
  private var loudest: [Int32: [(rate: Double, end: Duration)]] = [:]
  /// When small work has begun the time anew, the last few times since the last real work.
  private var stirred: [Duration] = []
  private var circumstances: Circumstances

  /// - Parameter isInUse: Whether something goes on with them right now, whatever they do
  ///   themselves.
  init(_ signs: Signs, in circumstances: Circumstances, isInUse: Bool, at clock: LookClock) {
    latest = signs.totals
    start = (signs.totals, clock.watched)
    self.circumstances = circumstances
    wasAtRest = Self.isAtRest(signs, isInUse: isInUse)
  }

  /// Whom this is about.
  var pids: Dictionary<Int32, Totals>.Keys { latest.keys }

  // MARK: What a look adds

  mutating func follow(
    _ signs: Signs, in circumstances: Circumstances, isInUse: Bool, at clock: LookClock
  ) {
    let before = latest
    latest = signs.totals
    guard !self.circumstances.become(circumstances) else {
      begin()
      stirred = []
      start = (latest, clock.watched)
      wasAtRest = Self.isAtRest(signs, isInUse: isInUse)
      return
    }

    // What went on at the look before may have gone on until right before this one, and nobody has
    // seen that end. So the time in between counts when nothing went on at either of them.
    let isAtRest = Self.isAtRest(signs, isInUse: isInUse)
    let time = wasAtRest && isAtRest ? clock.step : .zero
    wasAtRest = isAtRest
    total += time
    if let rest = signs.rest, !isInUse {
      length = min(length + time, rest)
      stirred.removeAll { clock.watched - $0 >= rest }
    } else {
      begin()
      stirred = []
    }

    let hasFinishedChild = latest.contains { pid, now in
      before[pid]?.collected != now.collected
    }
    let window = signs.details.map { self.window(with: $0, until: clock.watched) }
    if hasFinishedChild || window?.isWork == true {
      begin()
      if signs.rest != nil, !isInUse { stir(at: clock.watched) }
    }
    if let window {
      if window.isOver { close(window, at: clock.watched) }
    } else {
      // The window goes on, so what is done meanwhile is found out later. Nobody knows how much of
      // that is noise, so nothing is allowed for this time.
      start.at += clock.step
    }
  }

  /// Begins anew, because something was done.
  private mutating func begin() {
    length = .zero
    loudest = [:]
  }

  /// Notes that small work has begun the time anew. That counts once in every window.
  private mutating func stir(at time: Duration) {
    guard stirred.last.map({ $0 <= start.at }) ?? true else { return }
    stirred = stirred.suffix(Limit.again - 1) + [time]
  }

  /// Whoever is connected with something has kept it in use until that long ago.
  mutating func shorten(to other: Duration) { length = min(length, other) }

  private static func isAtRest(_ signs: Signs, isInUse: Bool) -> Bool {
    signs.counts && signs.details != nil && !isInUse
  }

  // MARK: What it tells

  /// Whether they do a little again and again, so that nobody can promise when they will have been
  /// quiet for long enough. That is over once they are quiet for clearly longer than between those
  /// times.
  func isNeverStill(at clock: LookClock) -> Bool {
    guard stirred.count == Limit.again, let last = stirred.last else { return false }
    let longest = zip(stirred.dropFirst(), stirred).map { $0 - $1 }.max() ?? .zero
    return clock.watched - last <= max(longest * 2, Limit.pause)
  }
}

// MARK: Small work

extension QuietTime {
  /// What is no work yet. Nobody can tell from outside what a program does when it calls the system,
  /// only how much of that it does while it has nothing to do.
  private enum Limit {
    /// The least length of a window. In a shorter one the noise of a program shows as work.
    static let window = Duration.seconds(10)
    /// The CPU time of all of them together, and of each test browser, that is work.
    static let cpu = Duration.milliseconds(5)
    /// Runtimes that wake up by themselves do so this often, so a window of this length may hold it
    /// twice.
    static let housekeeping = Duration.seconds(30)
    /// How many more calls than in its quietest window a server may make in that time. A small
    /// request takes most of them at least a dozen, and a thrifty one a little more than this.
    static let callsOnTop = 5
    /// How often a server may call the system in a second, however little it did before. Python does
    /// so twice a second while it waits, and tools that watch files do it far more often than this.
    static let callsPerSecond = 3.0
    /// How often small work has to come before nobody can promise when it will be over.
    static let again = 3
    /// They have not stopped before this time is over, however fast it came.
    static let pause = Duration.seconds(60)
  }

  /// What they have done since a moment.
  private struct Window {
    /// How often each of those that listen has called the system.
    var calls: [Int32: Int] = [:]
    /// Whether any of them has done more than nothing.
    var isWork = false
    let isOver: Bool
    /// In seconds, and never less than those of a whole window.
    private let time: Double
    private let halfMinutesBegun: Int

    init(_ time: Duration) {
      isOver = time >= Limit.window
      self.time = max(time, Limit.window).seconds
      halfMinutesBegun = Int(self.time / Limit.housekeeping.seconds) + 1
    }

    /// How often a process has called the system in a second.
    func rate(of calls: Int) -> Double { Double(calls) / time }

    /// The same without those nobody has to answer for. It is work when its quietest window has
    /// less than that.
    func rateOnTop(of calls: Int) -> Double {
      Double(calls - Limit.callsOnTop * halfMinutesBegun) / time
    }

    /// - Parameter allowed: How many calls of every half a minute are none.
    func isWork(_ calls: Int, allowing allowed: Int) -> Bool { calls > allowed * halfMinutesBegun }
  }

  /// The window that goes on now. Each process is judged by itself: a request shows in the one that
  /// takes it, and the noise of several is no work.
  private func window(with details: Details, until now: Duration) -> Window {
    var window = Window(now - start.at)
    /// That of each test browser by its first process, and that of everybody else together.
    var cpu: [Int32?: Duration] = [:]
    for (pid, now) in latest {
      guard let before = start.totals[pid], now.cpu >= before.cpu else {
        window.isWork = true
        continue
      }
      let browser = details.browsers[pid]
      cpu[browser, default: .zero] += now.cpu - before.cpu
      // A browser is noisy even with a page on which nothing moves. Whoever uses it is connected
      // to it, or is among them.
      guard browser == nil else { continue }
      guard let known = now.calls, let earlier = before.calls, known >= earlier else {
        window.isWork = true
        continue
      }
      let calls = known - earlier
      guard details.listening.contains(pid) else {
        if window.isWork(calls, allowing: details.callsAtRest[pid] ?? 0) { window.isWork = true }
        continue
      }
      window.calls[pid] = calls
      if window.rate(of: calls) > Limit.callsPerSecond
        || quietest[pid].map({ window.rateOnTop(of: calls) > $0 }) == true
      {
        window.isWork = true
      }
    }
    if cpu.values.contains(where: { $0 >= Limit.cpu }) { window.isWork = true }
    return window
  }

  /// Ends the window that goes on now, and begins the next one.
  private mutating func close(_ window: Window, at now: Duration) {
    start = (latest, now)
    for (pid, calls) in window.calls {
      if !window.isWork {
        let rate = window.rateOnTop(of: calls)
        let louder = loudest[pid, default: []].filter { $0.rate > rate }
        loudest[pid] = louder + [(rate, total)]
      }
      let rate = window.rate(of: calls)
      guard quietest[pid].map({ rate < $0 }) ?? true else { continue }
      quietest[pid] = rate
      // Now that it is known how quiet it can be, some of the time before was not quiet at all.
      if let last = loudest[pid]?.last(where: { $0.rate > rate }) {
        length = min(length, total - last.end)
      }
    }
  }
}
