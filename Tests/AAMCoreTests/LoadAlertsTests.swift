import AAMCore
import Foundation
import Testing

struct LoadAlertsTests {
  func culprit(_ id: String, hotFor seconds: TimeInterval, cpu: Double = 150) -> TrackedCulprit {
    TrackedCulprit(
      culprit: LoadGroup(
        id: id, title: id, kind: .program, project: nil, cpuPercent: cpu, memoryBytes: 0,
        processes: []),
      hotSince: epoch.addingTimeInterval(-seconds))
  }

  @Test func `a Culprit is told about once it has been one for long enough`() {
    var alerts = LoadAlerts(after: .seconds(600))

    #expect(alerts.due([culprit("sim", hotFor: 599)], now: epoch).isEmpty)
    #expect(alerts.due([culprit("sim", hotFor: 600)], now: epoch).map(\.id) == ["sim"])
  }

  @Test func `the same stretch of load is told about once`() {
    var alerts = LoadAlerts(after: .seconds(600))

    _ = alerts.due([culprit("sim", hotFor: 700)], now: epoch)

    #expect(alerts.due([culprit("sim", hotFor: 900)], now: epoch).isEmpty)
  }

  @Test func `a Culprit that cooled down and heated up again is told about again`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due([culprit("sim", hotFor: 700)], now: epoch)
    _ = alerts.due([], now: epoch)

    #expect(alerts.due([culprit("sim", hotFor: 650)], now: epoch).map(\.id) == ["sim"])
  }

  @Test func `only load above the given CPU use counts`() {
    var alerts = LoadAlerts(after: .seconds(600), above: 100)

    let due = alerts.due(
      [culprit("light", hotFor: 900, cpu: 60), culprit("heavy", hotFor: 900, cpu: 240)],
      now: epoch)

    #expect(due.map(\.id) == ["heavy"])
  }

  @Test func `an alert says what it is about, how much and for how long`() {
    let alert = culprit("iOS Simulator", hotFor: 5400, cpu: 310.5)

    #expect(
      LoadAlerts.text(for: alert, now: epoch, locale: Locale(identifier: "en_US"))
        == "iOS Simulator has been using 310.5 % CPU for 1h 30m.")
  }

  // MARK: Overload

  private func at(_ minute: Int) -> Date { epoch.addingTimeInterval(Double(minute) * 60) }

  private func overload(since minute: Int) -> Overload {
    Overload(firstCause: .cpu, beganAt: at(minute), heaviest: [])
  }

  @Test func `an overload is told about once, however long it lasts`() {
    var alerts = LoadAlerts(after: .seconds(600))
    let overload = overload(since: 0)

    #expect(alerts.due(overload, now: at(1)) == overload)
    #expect((2...600).allSatisfy { alerts.due(overload, now: at($0)) == nil })
  }

  @Test func `a second overload within half an hour is not told about`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due(overload(since: 0), now: at(1))
    _ = alerts.due(nil, now: at(5))

    #expect((11...30).allSatisfy { alerts.due(overload(since: 10), now: at($0)) == nil })

    #expect(alerts.due(nil, now: at(31)) == nil)
    #expect(alerts.due(overload(since: 31), now: at(32)) == overload(since: 31))
  }

  @Test func `a second overload that outlasts the half hour is told about then`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due(overload(since: 0), now: at(1))
    let second = overload(since: 10)

    let told = (11...90).filter { alerts.due(second, now: at($0)) != nil }

    #expect(told == [31])
  }

  @Test func `a clock that was set back silences nothing`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due(overload(since: 200), now: at(201))

    #expect(alerts.due(overload(since: 20), now: at(21)) != nil)
  }

  @Test func `an overload nobody was told about keeps no other one quiet`() {
    var alerts = LoadAlerts(after: .seconds(600))
    #expect(alerts.due(overload(since: 0), now: at(1), isOn: false) == nil)
    #expect(alerts.due(nil, now: at(5)) == nil)

    #expect(alerts.due(overload(since: 10), now: at(11)) == overload(since: 10))
  }

  @Test func `one that began while the alert was off is not told about when it is switched on`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due(overload(since: 0), now: at(1), isOn: false)

    #expect((2...90).allSatisfy { alerts.due(overload(since: 0), now: at($0)) == nil })
  }

  @Test func `switching the alert off and on again does not shorten the half hour`() {
    var alerts = LoadAlerts(after: .seconds(600))
    _ = alerts.due(overload(since: 0), now: at(1))
    _ = alerts.due(overload(since: 5), now: at(6), isOn: false)
    let third = overload(since: 10)

    #expect((11...90).filter { alerts.due(third, now: at($0)) != nil } == [31])
  }

  /// What is said about a Mac on which everything goes on the way it does in the scene.
  private func alert(_ scene: LoadScene, _ pressure: MemoryPressure = .normal) throws -> Overload {
    var detector = OverloadDetector()
    for look in 0...6 {
      detector.update(
        MachineLoad(
          takenAt: epoch.addingTimeInterval(Double(look) * 10), startedAt: epoch,
          awake: .seconds(10), cores: 4, cpuPercent: pressure == .normal ? 95 : 5,
          memory: MachineMemory(
            physical: 16, used: 8, swapUsed: 0, freed: nil, pressure: pressure),
          readPerSecond: 0, writtenPerSecond: 0),
        programs: scene.programs)
    }
    return try #require(detector.current)
  }

  @Test func `an overload names three programs, each once and as a person knows it`() throws {
    // It runs in two Projects and in a Session.
    var scene = LoadScene()
    scene.others = [LoadScene.vite(102, parent: 100, in: LoadScene.alpha, cpu: 4, megabytes: 100)]

    let cpu = try alert(scene)
    let memory = try alert(scene, .critical)

    #expect(LoadAlerts.title(for: cpu) == "This Mac is overloaded")
    // Docker Desktop with its virtual machine.
    #expect(LoadAlerts.text(for: cpu) == "vitest uses 80 % CPU, vite 70 %, Docker Desktop 45 %.")
    #expect(LoadAlerts.title(for: memory) == "Memory is running out")
    // Example Browser with a page that WebKit shows for it. What OpenCode runs has names of its own.
    let held = [5_150, 1_550, 900].map { Format.memory($0 * LoadScene.megabyte) }
    #expect(
      LoadAlerts.text(for: memory)
        == "Docker Desktop holds \(held[0]), Example Browser \(held[1]), OpenCode \(held[2]).")
  }

  @Test func `CPU use is told in whole percent, written the way the person's region does it`() {
    let program = ProgramShare(
      program: Program(name: "vitest", recordedName: "vitest"),
      usage: ProcessUsage(ownPercent: 1_012.4))
    let overload = Overload(firstCause: .cpu, beganAt: epoch, heaviest: [program])

    #expect(
      LoadAlerts.text(for: overload, locale: Locale(identifier: "en_US"))
        == "vitest uses 1,012 % CPU.")
    #expect(
      LoadAlerts.text(for: overload, locale: Locale(identifier: "de_DE"))
        == "vitest uses 1.012 % CPU.")
  }

  @Test func `an overload nobody can be blamed for still has something to say`() {
    #expect(LoadAlerts.text(for: overload(since: 0)) == "No program stands out.")
  }
}
