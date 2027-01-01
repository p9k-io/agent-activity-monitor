import AAMCore
import Foundation
import Testing

/// The time in which nobody watched: the app did not run, or only the command line tool looks.
/// The app saved what it knew at the epoch, when the Mac had been awake for 5,000 seconds.
struct MemoryCatchUpTests {
  /// When the server had last worked before the app stopped.
  let before = epoch.addingTimeInterval(-7200)

  /// The server with what it used since the app saved. It had used 100 seconds of CPU time and
  /// moved 1,000,000 bytes by then.
  func server(
    cpu used: Double = 0, collected: Double = 0, bytes: UInt64 = 0, countsTwice: Bool = false
  ) -> ProcessRecord {
    .make(
      10, cpu: .seconds(90 + used), collected: .seconds((countsTwice ? 20 : 10) + collected),
      disk: DiskBytes(read: 400_000, written: 600_000 + bytes), startedAfter: -36_000,
      countsChildrenTwice: countsTwice)
  }

  /// What the app saved about the server, whose usual load is `quiet`.
  func saved(quiet: Double? = 0) -> Memory {
    var memory = Memory.empty
    memory.activity[server().key] = Memory.Activity(
      lastBusyAt: before, isExact: true, quiet: quiet, cpu: .seconds(100), disk: 1_000_000)
    memory.activityAsOf = epoch
    memory.activityAwake = .seconds(5000)
    return memory
  }

  /// A look after so many seconds, in which the Mac was awake unless said otherwise.
  func look(
    after seconds: TimeInterval, awake: TimeInterval? = nil, _ processes: ProcessRecord...
  ) -> Snapshot {
    Snapshot(
      takenAt: epoch.addingTimeInterval(seconds), processes: processes,
      awake: .seconds(5000 + (awake ?? seconds)))
  }

  /// The Idle time of the server at the first look after the pause.
  func idleTime(after snapshot: Snapshot, _ memory: Memory) -> IdleTime {
    var memory = memory
    memory.catchUp(with: snapshot)
    return memory.idleTime(of: server().key, now: snapshot.takenAt)
  }

  let unchanged = IdleTime.idle(since: epoch.addingTimeInterval(-7200), exactly: true)
  /// It worked at some moment nobody can name.
  func worked(by seconds: TimeInterval) -> IdleTime {
    .idle(since: epoch.addingTimeInterval(seconds), exactly: false)
  }

  // MARK: Compared with what it is used to

  @Test func `a server with its usual noise is still idle after four hours without the app`() {
    // 0.3 % of a core for 14,400 seconds. That is a load of 0.15, as always, and the limit is
    // 60 / 14,400 + 1.5 x 0.15 = 0.229.
    let snapshot = look(after: 14_400, server(cpu: 43.2))

    #expect(idleTime(after: snapshot, saved(quiet: 0.15)) == unchanged)
  }

  @Test func `two minutes of work in those four hours show`() {
    // 163.2 of the 288 seconds that would be two percent: a load of 0.57.
    let snapshot = look(after: 14_400, server(cpu: 43.2 + 120))

    #expect(idleTime(after: snapshot, saved(quiet: 0.15)) == worked(by: 14_400))
  }

  @Test func `a window that draws while it waits is not working three minutes after the save`() {
    // 1.5 % of a core for 180 seconds, a load of 0.75. The limit is never above 1.
    let snapshot = look(after: 180, server(cpu: 2.7))

    #expect(idleTime(after: snapshot, saved(quiet: 0.75)) == unchanged)
  }

  @Test(arguments: [0, nil])
  func `three seconds of work in three minutes show at a process that is used to none`(
    quiet: Double?
  ) {
    // A load of 0.83, and without any usual load the limit is 60 / 180.
    let snapshot = look(after: 180, server(cpu: 3))

    #expect(idleTime(after: snapshot, saved(quiet: quiet)) == worked(by: 180))
  }

  @Test(arguments: [(5_900_000, false), (6_100_000, true)])
  func `reading and writing count as much as computing does`(bytes: UInt64, works: Bool) {
    // What makes a process busy for one minute, whatever the length of the pause.
    let snapshot = look(after: 14_400, server(bytes: bytes))

    #expect(idleTime(after: snapshot, saved()) == (works ? worked(by: 14_400) : unchanged))
  }

  @Test func `what children used that finished meanwhile is work of their parent`() {
    #expect(
      idleTime(after: look(after: 180, server(collected: 3)), saved()) == worked(by: 180))
  }

  @Test(arguments: [(2.3, false), (2.5, true)])
  func `children the system counts twice count once`(collected: Double, works: Bool) {
    // The limit is 1.2 seconds.
    let snapshot = look(after: 180, server(collected: collected, countsTwice: true))

    #expect(idleTime(after: snapshot, saved()) == (works ? worked(by: 180) : unchanged))
  }

  // MARK: How long it was

  @Test func `eight hours asleep make the pause no longer`() {
    // Awake for three minutes, in which ten seconds of work are far more than usual. Spread
    // over the whole night they would look like less than the usual noise.
    let snapshot = look(after: 8 * 3600, awake: 180, server(cpu: 10))

    #expect(idleTime(after: snapshot, saved(quiet: 0.15)) == worked(by: 8 * 3600))
  }

  @Test func `a Mac that only slept changes nothing`() {
    #expect(idleTime(after: look(after: 8 * 3600, awake: 3, server()), saved()) == unchanged)
    #expect(idleTime(after: look(after: 8 * 3600, awake: 20, server()), saved()) == unchanged)
  }

  @Test func `a pause too short for a window tells nothing`() {
    // Three percent of a core, but only for five seconds.
    #expect(idleTime(after: look(after: 5, server(cpu: 0.15)), saved()) == unchanged)
  }

  // MARK: After the pause

  @Test func `the pause is judged once`() {
    var memory = saved()
    let morning = look(after: 14_400, server(cpu: 5))
    memory.catchUp(with: morning)

    memory.catchUp(with: look(after: 14_520, server(cpu: 5.1)))

    #expect(memory.activityAsOf == epoch.addingTimeInterval(14_520))
    #expect(
      memory.idleTime(of: server().key, now: epoch.addingTimeInterval(14_520))
        == worked(by: 14_400))
  }

  /// The app has watched it for three days. That it worked at some moment since the last save is no
  /// reason to say anything else.
  @Test func `nobody says of what worked in the pause that it was hardly watched`() {
    func leftover(cpu: Double) -> ProcessRecord {
      .make(
        200, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"],
        cwd: VerdictScene.storefront, cpu: .seconds(cpu), markers: VerdictScene.markerOfGone)
    }
    var memory = Memory.empty
    memory.activity[leftover(cpu: 0).key] = Memory.Activity(
      lastBusyAt: VerdictScene.ago(hours: 72), isExact: true, quiet: 0)
    memory.activityAsOf = VerdictScene.ago(minutes: 3)
    memory.activityAwake = .seconds(5000)
    memory.catchUp(
      with: Snapshot(
        takenAt: VerdictScene.now, processes: [leftover(cpu: 10)], awake: .seconds(5180)))

    // For a process it calls unwatched the scene leaves the memory as it is.
    let scene = VerdictScene.leftBehind(leftover(cpu: 10)).with {
      $0.memory.activity = memory.activity
      $0.idle[200] = .notWatched
    }

    #expect(
      scene.verdict(of: 200)?.reason
        == "Its Session ended 5h 2m ago, but the app has seen it idle for less than a minute.")
  }

  /// The Idle time of a server that works when somebody looks, and worked without a break until
  /// the app saved. The command line tool looks for a second.
  func working(after pause: TimeInterval, cpu used: Double) -> IdleTime {
    var memory = saved()
    memory.activity[server().key]?.busySince = before
    memory.activity[server().key]?.lastBusyAt = epoch
    let first = look(after: pause, server(cpu: used))
    let second = look(after: pause + 1, server(cpu: used + 1))

    memory.catchUp(with: second)
    memory.absorb(Usage(previous: first, current: second, cores: 4), in: second, ownUser: 501)
    return memory.idleTime(of: server().key, now: second.takenAt)
  }

  @Test func `work goes on without a break through the minutes between two saves`() {
    #expect(working(after: 180, cpu: 90) == .busy(since: before))
  }

  @Test func `a pause with less work than makes a process busy was a break`() {
    // With the second in which somebody looks it used three seconds in three minutes. That is
    // more than while doing nothing, but less than two percent.
    #expect(working(after: 180, cpu: 2) == .busy(since: nil))
  }

  @Test func `whether there was a break in hours without the app, nobody can tell`() {
    #expect(working(after: 14_400, cpu: 14_000) == .busy(since: nil))
  }

  @Test func `who was not known before the pause stays unknown, and who is gone is forgotten`() {
    let stranger = ProcessRecord.make(20, startedAfter: 60)
    var memory = saved()

    memory.catchUp(with: look(after: 600, stranger))

    #expect(memory.activity.isEmpty)
    #expect(memory.idleTime(of: stranger.key, now: epoch) == .notWatched)
  }

  // MARK: What cannot be compared

  @Test func `without the time awake at the save nothing can be compared, and all start anew`() {
    var memory = saved()
    memory.activityAwake = nil

    memory.catchUp(with: look(after: 600, server()))
    #expect(memory.activity.isEmpty)

    memory.watch(look(after: 600, server()), after: nil, ownUser: 501)
    #expect(
      memory.idleTime(of: server().key, now: epoch.addingTimeInterval(600)) == worked(by: 600))
    #expect(memory.activityAsOf == epoch.addingTimeInterval(600))
  }

  @Test func `a Mac that was awake for less than at the save has been started again`() {
    #expect(idleTime(after: look(after: 600, awake: -4000, server()), saved()) == .notWatched)
  }

  @Test func `a process with lower totals than at the save starts anew`() {
    // It replaced its program, and the time of its finished children began again with it.
    let replaced = ProcessRecord.make(
      10, cpu: .seconds(95), disk: DiskBytes(read: 400_000, written: 600_000),
      startedAfter: -36_000)

    #expect(idleTime(after: look(after: 600, replaced), saved()) == .notWatched)
    #expect(replaced.key == server().key)
  }

  // MARK: The second the command line measures

  @Test func `who uses two percent of a core or 100 kB a second right now is working`() {
    let (computing, writing) = (ProcessRecord.make(20), ProcessRecord.make(30))
    let (waiting, daemon) = (ProcessRecord.make(40), ProcessRecord.make(50, user: 0))
    func used(cpu: Double = 0, bytes: UInt64 = 0, _ process: ProcessRecord) -> ProcessRecord {
      .make(
        process.pid, cpu: .seconds(cpu), disk: DiskBytes(read: 0, written: bytes),
        user: process.userID)
    }
    let start = look(after: 0, server(), used(computing), used(writing), used(waiting), daemon)
    let end = look(
      after: 1, server(cpu: 0.03), used(cpu: 0.02, computing), used(bytes: 100_000, writing),
      used(cpu: 0.019, bytes: 99_000, waiting), used(cpu: 1, daemon))
    var memory = saved()

    memory.absorb(Usage(previous: start, current: end, cores: 4), in: end, ownUser: 501)

    func idleTime(_ process: ProcessRecord) -> IdleTime {
      memory.idleTime(of: process.key, now: end.takenAt)
    }
    #expect(idleTime(server()) == .busy(since: nil))
    #expect(idleTime(computing) == .busy(since: nil))
    #expect(idleTime(writing) == .busy(since: nil))
    #expect(idleTime(waiting) == .notWatched)
    #expect(idleTime(daemon) == .notWatched)
  }

  @Test func `who does nothing in that second keeps the Idle time it had`() {
    let end = look(after: 1, server())
    var memory = saved()

    memory.absorb(
      Usage(previous: look(after: 0, server()), current: end, cores: 4), in: end, ownUser: 501)

    #expect(memory.idleTime(of: server().key, now: end.takenAt) == unchanged)
  }
}
