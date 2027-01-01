import AAMCore
import Foundation
import Testing

/// One run of the app about a made-up Mac: it looks again and again, finds overloads and tells about
/// them. All times are seconds after the epoch.
private struct Run {
  private(set) var alerts = LoadAlerts(after: .seconds(600))
  private var detector = OverloadDetector()
  private var now: Double
  /// When a person was told about an overload.
  private(set) var told: [Double] = []
  /// The overload that was there at the last look that found one.
  private(set) var lastSeen: SeenOverload?
  /// How often there was something else to keep for the next run.
  private(set) var changes = 0

  /// Takes the first look, which has nothing to compare with.
  init(from start: Double, after before: Run? = nil) {
    now = start
    if let before {
      alerts.goOn(with: before.alerts.overloads, lastSeen: before.lastSeen)
      lastSeen = before.lastSeen
    }
    tell(isOn: true)
  }

  /// When the overload began, as this run has found it.
  var beganAt: Double? { detector.current?.beganAt.timeIntervalSince(epoch) }

  /// Looks until a moment has come.
  mutating func look(
    until end: Double, every pause: Double = 10, cpu: Double = 100,
    pressure: MemoryPressure = .normal, asleep: Double = 0, isOn: Bool? = true
  ) {
    while now + pause <= end {
      now += pause
      let reading = MachineLoad(
        takenAt: epoch.addingTimeInterval(now), startedAt: epoch, awake: .seconds(pause - asleep),
        cores: 4, cpuPercent: cpu,
        memory: MachineMemory(physical: 16, used: 8, swapUsed: 0, freed: nil, pressure: pressure),
        readPerSecond: 0, writtenPerSecond: 0)
      detector.update(reading, programs: [])
      tell(isOn: isOn, reading: reading)
    }
  }

  private mutating func tell(isOn: Bool?, reading: MachineLoad? = nil) {
    let kept = alerts.overloads
    let date = epoch.addingTimeInterval(now)
    if alerts.due(detector.current, now: date, reading: reading, isOn: isOn) != nil {
      told.append(now)
    }
    if alerts.overloads != kept { changes += 1 }
    if let overload = detector.current {
      lastSeen = SeenOverload(beganAt: overload.beganAt, seenAt: date)
    }
  }
}

/// What a person hears of an overload when the app is started again, by an update or with the Mac.
extension LoadAlertsTests {
  /// A run on a Mac that is overloaded all the while. A person is told at second 70, and when it is
  /// over at second 2000, the half hour has passed as well: from then on only knowing the overload
  /// again keeps the next run from telling about it.
  private func overloadedRun(until end: Double = 2000, isOn: Bool = true) -> Run {
    var run = Run(from: 0)
    run.look(until: end, isOn: isOn)
    return run
  }

  // MARK: The half hour

  @Test(arguments: [(200.0, 1870.0), (1799, 1879), (1800, 1870), (1900, 1970)])
  func `a restart does not shorten the half hour`(start: Double, told: Double) {
    let first = overloadedRun(until: 70)
    #expect(first.told == [70])

    // More than two minutes later, so it is another overload as far as anybody knows.
    var second = Run(from: start, after: first)
    second.look(until: 6000)

    #expect(second.told == [told])
  }

  @Test func `one that waits for the half hour to be over is told about then`() {
    var first = overloadedRun(until: 200)
    first.look(until: 400, cpu: 20)
    first.look(until: 600)
    #expect(first.told == [70])

    var second = Run(from: 605, after: first)
    second.look(until: 6000, every: 5)

    #expect(second.told == [1870])
  }

  @Test func `a clock that was set back between two runs silences nothing`() {
    var second = Run(from: -3600, after: overloadedRun())
    second.look(until: -3000)

    #expect(second.told == [-3530])
  }

  // MARK: The same overload

  @Test(arguments: [1.0, 4.0])
  func `memory pressure after a normal reading is new even when the next look takes longer`(
    delay: Double
  ) {
    var alerts = LoadAlerts(after: .seconds(900))
    alerts.goOn(
      with: OverloadMemory(toldAt: epoch + 70, known: epoch + 10),
      lastSeen: SeenOverload(beganAt: epoch + 10, seenAt: epoch + 2000))
    let start = epoch + 2005
    _ = alerts.due(nil, now: start)
    let normal = MachineLoad(
      takenAt: start + delay, startedAt: epoch, awake: .seconds(delay), cores: 4, cpuPercent: 10,
      memory: MachineMemory(physical: 16, used: 8, swapUsed: 0, freed: nil, pressure: .normal),
      readPerSecond: 0, writtenPerSecond: 0)
    _ = alerts.due(nil, now: start + delay, reading: normal)
    let began = start + delay + 10
    for seconds in stride(from: 0, to: 60, by: 10) {
      _ = alerts.due(nil, now: began + Double(seconds))
    }
    let overload = Overload(firstCause: .memory, beganAt: began, heaviest: [])
    #expect(alerts.due(overload, now: began + 60) == overload)
  }

  @Test func `only the first look after a known overload ends changes what has to be saved`() {
    var run = overloadedRun()
    run.look(until: 2600, cpu: 10)
    #expect(run.changes == 2)
    #expect(run.alerts.overloads == OverloadMemory(toldAt: epoch + 70))
  }

  @Test(arguments: [(0.0, true), (119, true), (120, true), (121, false), (3600, false)])
  func `an overload that goes on is told about once when at most two minutes were missed`(
    gap: Double, isSame: Bool
  ) {
    var second = Run(from: 2000 + gap, after: overloadedRun())
    second.look(until: 8000)

    #expect(second.told == (isSame ? [] : [2070 + gap]))
  }

  /// The second look follows the first one after a second, and the others as often as somebody
  /// watches. As a minute rarely begins with a look, the overload is found to have begun later than
  /// at the first one.
  @Test(arguments: [
    [1.0, 10, 10], [1, 9.9, 9.9], [1, 3, 10], [5, 3, 3], [1, 59, 59], [100, 100, 100],
    [120, 120, 120],
  ])
  func `it is known again, however far the looks are apart`(pauses: [Double]) throws {
    var second = Run(from: 2015, after: overloadedRun())
    second.look(until: 2015 + pauses[0], every: pauses[0])
    second.look(until: 2060, every: pauses[1])
    second.look(until: 8000, every: pauses[2])

    #expect(try #require(second.beganAt) > 2015)
    #expect(second.told.isEmpty)
  }

  @Test(arguments: [20.0, 60, 1000])
  func `one that began after the restart is another one`(calm: Double) {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2005 + calm, cpu: 20)
    second.look(until: 8000)

    #expect(second.told == [2065 + calm])
  }

  @Test(arguments: [1.0, 4, 10])
  func `a calm first measurement separates two CPU overloads even after a short look`(
    calm: Double
  ) {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2005 + calm, every: calm, cpu: 10)
    second.look(until: 2120)
    #expect(second.told == [2065 + calm])
  }

  @Test func `so is one that was found after nobody had looked for more than two minutes`() {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2126, every: 121)
    second.look(until: 8000)

    #expect(second.told == [2186])
  }

  @Test(arguments: [(120.0, true), (121, false)])
  func `sleep counts towards the gap but not the measured minute`(pause: Double, same: Bool) {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2006, every: 1)
    second.look(until: 2006 + pause, every: pause, asleep: pause - 10)
    second.look(until: 2106 + pause)
    #expect(second.beganAt != nil)
    #expect(second.told == (same ? [] : [2066 + pause]))
  }

  @Test func `looks without measurements cannot bridge a gap of more than two minutes`() {
    var alerts = LoadAlerts(after: .seconds(900))
    alerts.goOn(
      with: OverloadMemory(toldAt: epoch + 70, known: epoch + 10),
      lastSeen: SeenOverload(beganAt: epoch + 10, seenAt: epoch + 2000))
    for time in [2005.0, 2045, 2085, 2125] {
      _ = alerts.due(nil, now: epoch + time, reading: nil)
      #expect(alerts.overloads.known == epoch + 10)
    }
    _ = alerts.due(nil, now: epoch + 2126, reading: nil)
    #expect(alerts.overloads == OverloadMemory(toldAt: epoch + 70))
  }

  @Test func `a brief drop after a busy start does not split a CPU overload`() {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2065)
    second.look(until: 2075, cpu: 0)
    second.look(until: 2165)
    #expect(second.beganAt != nil)
    #expect(second.told.isEmpty)
  }

  @Test(arguments: [true, false])
  func `the same overload can change cause while the detector is starting`(cpuFirst: Bool) {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2025, cpu: cpuFirst ? 95 : 10, pressure: cpuFirst ? .normal : .warning)
    second.look(until: 2145, cpu: cpuFirst ? 10 : 95, pressure: cpuFirst ? .warning : .normal)
    #expect(second.beganAt != nil)
    #expect(second.told.isEmpty)
  }

  @Test(arguments: [(75.0, true), (74, false)])
  func `the measured minute decides whether a drop in CPU ended the overload`(
    average: Double, same: Bool
  ) {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2015)
    second.look(until: 2045, cpu: 100)
    second.look(until: 2075, cpu: 2 * average - 100)
    second.look(until: 2175)
    #expect(second.beganAt != nil)
    #expect(second.told == (same ? [] : [2125]))
  }

  @Test func `it stays known, however often the app is started again`() throws {
    var run = overloadedRun()
    for start in [2005.0, 4005, 6005, 8005] {
      run = Run(from: start, after: run)
      run.look(until: start + 1990)

      #expect(try #require(run.beganAt) > start)
      #expect(run.told.isEmpty)
    }
  }

  @Test func `it stays known when a run was over before it could find it`() {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2045)
    var third = Run(from: 2050, after: second)
    third.look(until: 8000)

    #expect(second.beganAt == nil)
    #expect(third.beganAt != nil)
    #expect(third.told.isEmpty)
  }

  // MARK: Nobody was told

  @Test func `one nobody was told about is not told about after a restart either`() {
    let first = overloadedRun(isOn: false)
    #expect(first.told.isEmpty)

    // The alert is switched on by then.
    var second = Run(from: 2010, after: first)
    second.look(until: 8000)
    #expect(second.told.isEmpty)

    // And it keeps no other one quiet.
    var another = Run(from: 2200, after: first)
    another.look(until: 8000)
    #expect(another.told == [2270])
  }

  @Test func `as long as macOS has not answered, nothing is decided`() {
    var run = Run(from: 0)
    run.look(until: 200, isOn: nil)
    #expect(run.told.isEmpty)
    #expect(run.changes == 0)

    run.look(until: 400)

    #expect(run.told == [210])
  }

  @Test func `one that began before macOS has answered is told about by the next run`() {
    var first = Run(from: 0)
    first.look(until: 200, isOn: nil)

    var second = Run(from: 205, after: first)
    second.look(until: 2000)

    #expect(second.told == [275])
  }

  /// To tell about something that is over helps nobody.
  @Test func `one that was over before macOS has answered keeps no other one quiet`() {
    var run = Run(from: 0)
    run.look(until: 200, isOn: nil)
    run.look(until: 400, cpu: 20, isOn: nil)
    run.look(until: 600, cpu: 20)
    #expect(run.told.isEmpty)

    run.look(until: 2000)

    #expect(run.told == [660])
  }

  @Test func `that macOS has not answered yet does not make it another one`() {
    var second = Run(from: 2005, after: overloadedRun())
    second.look(until: 2200, isOn: nil)
    second.look(until: 8000)

    #expect(second.told.isEmpty)
  }

  // MARK: What is kept

  @Test func `there is something new to keep only when something was decided`() {
    let first = overloadedRun()
    #expect(first.changes == 1)
    #expect(
      first.alerts.overloads == OverloadMemory(toldAt: epoch + 70, known: epoch + 10))

    // The next run gives it another beginning.
    var second = Run(from: 2010, after: first)
    second.look(until: 8000)
    #expect(second.changes == 1)
    #expect(
      second.alerts.overloads == OverloadMemory(toldAt: epoch + 70, known: epoch + 2020))
  }
}
