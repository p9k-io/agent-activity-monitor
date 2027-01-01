import AAMCore
import Foundation
import Testing

/// How looks are joined into windows, and what a window tells about each process. The worker is
/// an hour old at the first look.
struct ActivityWatchTests {
  func worker(
    cpu seconds: Double = 0, collected: Double = 0, disk: DiskBytes? = nil
  ) -> ProcessRecord {
    .make(
      10, cpu: .seconds(seconds), collected: .seconds(collected), disk: disk, startedAfter: -3600)
  }

  func look(
    _ seconds: TimeInterval, awake: TimeInterval? = nil, _ processes: ProcessRecord...
  ) -> Snapshot {
    Snapshot(
      takenAt: epoch.addingTimeInterval(seconds), processes: processes,
      awake: awake.map { .seconds($0) })
  }

  /// What each look after the first one gave: a finished window or nothing.
  func windows(_ looks: Snapshot...) -> [ActivityWatch.Window?] {
    var meter = UsageMeter(cores: 4)
    var watch = ActivityWatch()
    _ = meter.measure(looks[0])
    return zip(looks, looks.dropFirst()).map { previous, current in
      watch.add(meter.measure(current) ?? Usage([:]), from: previous, to: current)
    }
  }

  /// The load of a process in a window, to nine decimals: what is added up is not exact.
  func load(of process: ProcessRecord, in window: ActivityWatch.Window?) throws -> Double {
    let load = try #require(window).load[process.key] ?? 0
    return (load * 1e9).rounded() / 1e9
  }

  // MARK: Windows

  @Test func `looks are joined until a window is at least ten seconds long`() {
    let windows = windows(
      look(0, worker()), look(3, worker()), look(6, worker()), look(9, worker()),
      look(12, worker()), look(15, worker()), look(25, worker()))

    #expect(windows.map { $0?.awake } == [nil, nil, nil, 12, nil, 13])
    #expect(windows.map { $0?.start.timeIntervalSince(epoch) } == [nil, nil, nil, 0, nil, 12])
    #expect(windows.map { $0?.end.timeIntervalSince(epoch) } == [nil, nil, nil, 12, nil, 25])
  }

  @Test func `what was used in one window does not count in the next`() throws {
    let windows = windows(
      look(0, worker()), look(10, worker(cpu: 1)), look(20, worker(cpu: 1)))

    // One second is five times the two percent of ten seconds.
    #expect(try load(of: worker(), in: windows[0]) == 5)
    #expect(try load(of: worker(), in: windows[1]) == 0)
  }

  @Test func `a night asleep makes no window longer, and its dates are the clock's`() throws {
    let night: TimeInterval = 8 * 3600

    let windows = windows(
      look(0, awake: 500, worker()), look(night, awake: 503, worker(cpu: 0.1)),
      look(night + 7, awake: 510, worker(cpu: 0.3)))

    #expect(windows[0] == nil)
    let window = try #require(windows[1])
    #expect(window.awake == 10)
    #expect(window.start == epoch)
    #expect(window.end == epoch.addingTimeInterval(night + 7))
    #expect(try load(of: worker(), in: window) == 1.5)
  }

  // MARK: Load

  /// CPU seconds, bytes read and bytes written in ten seconds, and the load they make.
  static let loads: [(cpu: Double, read: UInt64, written: UInt64, load: Double)] = [
    (0.2, 0, 0, 1), (0.18, 0, 0, 0.9), (0, 600_000, 900_000, 1.5), (0.05, 0, 3_000_000, 3),
    (0.5, 1_000_000, 0, 2.5),
  ]

  @Test(arguments: loads)
  func `two percent of a core is a load of one, and so are 100 kB a second, whichever is more`(
    cpu: Double, read: UInt64, written: UInt64, load expected: Double
  ) throws {
    let used = worker(cpu: cpu, disk: DiskBytes(read: read, written: written))

    let window = windows(look(0, worker(disk: .zero)), look(10, used))[0]

    #expect(try load(of: used, in: window) == expected)
  }

  @Test func `CPU and disk are added up apart, so it does not matter which look saw which`() throws
  {
    let computed = worker(cpu: 0.15, disk: .zero)
    let wrote = worker(cpu: 0.15, disk: DiskBytes(read: 0, written: 750_000))

    let window = windows(look(0, worker(disk: .zero)), look(5, computed), look(10, wrote))[1]

    // Each is three quarters of what makes a process busy in ten seconds.
    #expect(try load(of: worker(), in: window) == 0.75)
  }

  @Test func `what finished children used is work of the process that collected them`() throws {
    let window = windows(look(0, worker()), look(10, worker(cpu: 0.1, collected: 0.3)))[0]

    #expect(try load(of: worker(), in: window) == 2)
  }

  @Test func `a child that ran for an hour is no work of its parent when it ends`() throws {
    let child = ProcessRecord.make(
      20, parent: 10, cpu: .seconds(3600), startedAfter: -3600)

    let window = windows(look(0, worker(), child), look(10, worker(collected: 3600.1)))[0]

    #expect(try load(of: worker(), in: window) == 0.5)
  }

  // MARK: Processes that come and go

  @Test func `a process that started within a window counts with all it used`() throws {
    let started = ProcessRecord.make(20, cpu: .seconds(0.3), startedAfter: 4)

    let window = windows(look(0, worker()), look(10, worker(), started))[0]

    #expect(try load(of: started, in: window) == 1.5)
  }

  @Test func `a process that ended within a window is not in it`() throws {
    let window = windows(
      look(0, worker()), look(5, worker(cpu: 4)), look(10))[1]

    #expect(try #require(window).load.isEmpty)
  }

  @Test func `a process that took over an identifier answers only for itself`() throws {
    let successor = ProcessRecord.make(10, cpu: .seconds(0.1), startedAfter: 6)

    let window = windows(
      look(0, worker()), look(5, worker(cpu: 4)), look(10, successor))[1]

    #expect(try load(of: successor, in: window) == 0.5)
    #expect(try #require(window).load.count == 1)
  }

  // MARK: The limit

  /// Seconds awake, the usual load of the process, and the load that makes it busy.
  static let limits: [(awake: TimeInterval, quiet: Double, limit: Double)] = [
    // Up to a minute it is one, whatever the process is used to.
    (10, 0, 1), (10, 0.9, 1), (60, 0, 1),
    // Over ten minutes it may use the 1.2 seconds of CPU that would make it busy in one, and
    // half as much again as it is used to.
    (600, 0, 0.1), (600, 0.2, 0.4), (14_400, 0.15, 60.0 / 14_400 + 0.225),
    // And never more than in a short window.
    (180, 0.75, 1),
  ]

  @Test(arguments: limits)
  func `in a long window a process is measured by what it is used to`(
    awake: TimeInterval, quiet: Double, limit: Double
  ) {
    #expect(abs(ActivityWatch.limit(awake: awake, quiet: quiet) - limit) < 1e-9)
  }
}
