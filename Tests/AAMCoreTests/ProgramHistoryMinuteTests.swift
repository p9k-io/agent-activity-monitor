import AAMCore
import Foundation
import Testing

/// Which minute a look belongs to, when a minute is over, and what is known about the whole Mac in
/// it.
struct ProgramHistoryMinuteTests {
  static let megabyte = LoadWatcher.megabyte

  func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

  func isClose(_ one: Double, _ other: Double) -> Bool { abs(one - other) < 0.000_001 }

  /// Everything known about each minute: where it starts, and the CPU time used in it.
  func known(in watcher: LoadWatcher) -> [Double: Double] {
    var watcher = watcher
    let minutes = watcher.history.drain(includingRunning: true)
    return Dictionary(
      uniqueKeysWithValues: minutes.map {
        ($0.start.timeIntervalSince(epoch), ($0.cpuSeconds * 1000).rounded() / 1000)
      })
  }

  // MARK: Which minute

  @Test func `a look that ends with the minute belongs to it`() {
    var watcher = LoadWatcher(after: 50)
    watcher.look(cpu: 100)

    #expect(known(in: watcher) == [0: 10])
  }

  @Test func `a look is divided where a minute ends`() {
    var watcher = LoadWatcher(after: 53)
    watcher.look(cpu: 100, .taking("vite", cpu: 50))

    let minutes = watcher.history.drain(includingRunning: true)

    #expect(minutes.map(\.start) == [at(0), at(60)])
    #expect(minutes.map { $0["vite"]?.cpuSeconds } == [3.5, 1.5])
    #expect(minutes.map(\.cpuSeconds) == [7, 3])
  }

  @Test func `a look after a long time counts for every minute it is about`() {
    // An overloaded Mac may not let anybody look for minutes.
    var watcher = LoadWatcher(after: 50)
    watcher.look(after: 130, cpu: 100)

    #expect(known(in: watcher) == [0: 10, 60: 60, 120: 60])
  }

  @Test func `a look that began with the minute leaves nothing in the one before`() {
    // As the clock tells it, 0.3 seconds before 60.3 is a little before 60.
    var watcher = LoadWatcher(after: 60)
    watcher.look(after: 0.3, cpu: 100)

    #expect(known(in: watcher) == [60: 0.3])
  }

  @Test func `a minute in which the app was started tells of the time since`() {
    var watcher = LoadWatcher(after: 42)
    for _ in 0..<26 { watcher.look(after: 3, cpu: 150, .taking("vite", cpu: 100)) }

    let minutes = watcher.history.drain()

    #expect(minutes.map(\.start) == [at(0), at(60)])
    #expect(minutes.map { $0["vite"]?.cpuSeconds } == [18, 60])
    #expect(minutes.map { $0["(not traced)"]?.cpuSeconds } == [9, 30])
    // On average it used as much as in the minute that is known as a whole.
    #expect(minutes.map(\.machine.cpuPercent) == [37.5, 37.5])
  }

  @Test func `a night of sleep leaves a gap, and no minutes in which nothing happened`() {
    let night: Double = 8 * 3600
    var watcher = LoadWatcher()
    for _ in 0..<7 { watcher.look(cpu: 100, .taking("vite", cpu: 60)) }
    watcher.look(asleep: night, cpu: 100, .taking("vite", cpu: 60))

    let minutes = watcher.history.drain(includingRunning: true)

    // The first look of the morning is about ten seconds, wherever the clock has got to.
    #expect(minutes.map(\.start) == [at(0), at(60), at(night + 60)])
    #expect(minutes.map(\.cpuSeconds) == [60, 10, 10])
    #expect(minutes.map { $0["vite"]?.cpuSeconds } == [36, 6, 6])
  }

  @Test func `a look at which the Mac does not tell its load leaves nothing`() {
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, .taking("vite", cpu: 100))
    watcher.lookInVain(.taking("vite", cpu: 100))
    watcher.look(cpu: 100, .taking("vite", cpu: 100))

    #expect(known(in: watcher) == [0: 20])
  }

  // MARK: When it is over

  @Test func `a minute is taken out once, when it is over`() {
    var watcher = LoadWatcher()
    for _ in 0..<5 { watcher.look(cpu: 100) }
    #expect(watcher.history.drain().isEmpty)
    #expect(watcher.history.count == 1)

    watcher.look(cpu: 100)

    #expect(watcher.history.drain().map(\.cpuSeconds) == [60])
    #expect(watcher.history.drain().isEmpty)
    #expect(watcher.history.count == 0)
  }

  @Test func `a minute that is not over comes whole every time`() {
    var watcher = LoadWatcher()
    var seen: [[Double]] = []
    for _ in 0..<7 {
      watcher.look(cpu: 100, .taking("vite", cpu: 100))
      seen.append(watcher.history.drain(includingRunning: true).map(\.cpuSeconds))
    }

    #expect(seen == [[10], [20], [30], [40], [50], [60], [10]])
  }

  @Test func `minutes are over when nobody is told the load any more`() {
    var watcher = LoadWatcher()
    watcher.look(after: 55, cpu: 100)
    watcher.lookInVain()

    #expect(watcher.history.drain().map(\.cpuSeconds) == [55])
  }

  @Test func `a minute from before the clock was set back is over`() {
    // By an hour, from two minutes after the epoch to 58 minutes before it.
    var watcher = LoadWatcher(after: 120)
    watcher.look(cpu: 100)
    watcher.look(asleep: -3600, cpu: 200)

    #expect(watcher.history.drain().map(\.start) == [at(120)])
    #expect(known(in: watcher) == [-3480: 20])
  }

  /// As when it could not be written.
  @Test func `a minute that is put back comes out once more, before the ones after it`() {
    var watcher = LoadWatcher()
    for _ in 0..<6 { watcher.look(cpu: 100) }
    let taken = watcher.history.drain()
    for _ in 0..<8 { watcher.look(cpu: 200) }

    watcher.history.putBack(taken)

    #expect(watcher.history.count == 3)
    #expect(watcher.history.drain().map(\.cpuSeconds) == [60, 120])
    #expect(watcher.history.count == 1)
    watcher.history.putBack(taken)
    #expect(watcher.history.hasFinishedMinute)
    #expect(watcher.history.drain(includingRunning: true).map(\.cpuSeconds) == [60, 40])
    #expect(!watcher.history.hasFinishedMinute)
  }

  // MARK: The whole Mac

  @Test func `a minute knows the average and the peak of the CPU, and the memory at its end`() {
    var watcher = LoadWatcher()
    watcher.look(
      after: 10, cpu: 400, megabytes: 9000, read: 1, written: 3, swap: 700, pressure: .warning)
    watcher.look(after: 20, cpu: 160, megabytes: 8000, read: 2, swap: 500)

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(
      minute?.machine
        == MachineMinute(
          start: epoch, cpuPercent: 60, peakCPUPercent: 100, memoryUsed: 8000 * Self.megabyte,
          swapUsed: 500 * Self.megabyte, pressure: .normal, bytesRead: 50_000_000,
          bytesWritten: 30_000_000))
    #expect(minute?.overloadedSince == nil)
    #expect(minute?.macStartedAt == LoadWatcher.macStartedAt)
  }

  func overload(_ causes: Set<Overload.Cause>, since seconds: Double) -> Overload {
    Overload(firstCause: .cpu, causes: causes, beganAt: at(seconds), heaviest: [])
  }

  @Test func `a minute knows what overloaded the Mac in it, and since when`() {
    var watcher = LoadWatcher()
    watcher.look(cpu: 400)
    watcher.look(cpu: 400, overload: overload([.cpu], since: -40))
    watcher.look(cpu: 400, overload: overload([.cpu, .memory], since: -40))
    watcher.look(cpu: 0)
    watcher.look(cpu: 400, overload: overload([.cpu], since: 35))
    watcher.look(cpu: 0)
    for _ in 0..<6 { watcher.look(cpu: 0) }

    let minutes = watcher.history.drain()

    #expect(minutes.map(\.machine.overload) == [[.cpu, .memory], []])
    #expect(minutes.map(\.overloadedSince) == [at(-40), nil])
  }

  @Test func `only the minute in which an overload was found says when it began`() {
    // It takes a minute to find one, so the minutes since it began did not know of it.
    var watcher = LoadWatcher()
    for _ in 0..<6 { watcher.look(cpu: 400) }
    for _ in 0..<12 { watcher.look(cpu: 400, overload: overload([.cpu], since: 10)) }

    let minutes = watcher.history.drain()

    #expect(minutes.map(\.machine.overload) == [[], [.cpu], [.cpu]])
    #expect(minutes.map(\.overloadedSince) == [nil, at(10), nil])
  }

  @Test func `the start of the Mac is what its clock said last`() {
    var watcher = LoadWatcher()
    watcher.look(cpu: 1, startedAt: at(-100))
    watcher.look(cpu: 1, startedAt: at(-98))

    #expect(watcher.history.drain(includingRunning: true).map(\.macStartedAt) == [at(-98)])
  }
}
