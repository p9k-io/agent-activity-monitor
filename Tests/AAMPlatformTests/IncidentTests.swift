import AAMCore
import AAMPlatform
import Foundation
import Testing

struct IncidentTests {
  @Test func exactOverloadsWinOverStoredMinutes() throws {
    let data = try StoreHistoryTests()
    let load = LoadHistory(
      of: data.period(0, 20),
      minutes: [
        data.minute(2, overload: [.cpu]).machine, data.minute(3, overload: [.cpu]).machine,
        data.minute(12, overload: [.memory]).machine,
      ], starts: [])
    let live = HistoryEvent.merged([
      .init(.overload, at: data.at(2) + 55),
      .init(.overload, at: data.at(3) + 29),
    ])
    let events = load.incidents(automatic: live, marks: [], since: data.at(0)).filter {
      $0.kind == .overload
    }
    #expect(events.count == 2)
    #expect(events.last == live.first)
    #expect(events.first?.isApproximate == true)
    #expect(events.first?.at == data.at(12))
  }

  @Test func gapsSurviveCoarseChartAndUnrelatedEvents() throws {
    let data = try StoreHistoryTests()
    let load = LoadHistory(
      of: data.period(0, 1440),
      minutes: [data.minute(1).machine, data.minute(3).machine], starts: [], mostSteps: 1)
    #expect(load.course.count == 1)
    let end = data.at(3)
    let events = load.incidents(
      automatic: [.init(.overload, at: end + 12)],
      marks: [.init(.stall, at: end)], since: data.at(0))
    #expect(events.filter { $0.kind == .gap }.map(\.at) == [end])
    for kind in [HistoryEvent.Kind.sleep, .gap, .launch, .restart] {
      let interrupted = load.incidents(
        automatic: [.init(kind, at: end + 15)], marks: [], since: data.at(0))
      #expect(interrupted == [HistoryEvent(kind, at: end + 15)])
    }
  }

  @Test func uncertainMemberInterruptsTheWholeRunBetweenMinuteReadings() {
    func member(_ pid: Int32, _ size: Int, user: UInt32 = 1, generation: Double = 0)
      -> ProcessRecord
    {
      ProcessRecord(
        pid: pid, parentPID: 0, groupID: pid, userID: user, startedAt: start + generation,
        executablePath: "/example/editor", arguments: [], workingDirectory: nil,
        cpuTime: .seconds(1),
        residentBytes: UInt64(size) << 20, isZombie: false, hasTerminal: false, markers: [:])
    }
    let helper = member(2, 100)
    for mode in 0...5 {
      var history = IncidentHistory()
      func look(_ t: Int, _ processes: [ProcessRecord], fresh: Bool = false) {
        history.observe(
          at: start + Double(t), awake: .seconds(t), boot: start, machine: nil,
          groups: [group(600 + t, members: [1, 2])], overloadBeganAt: nil,
          memory: GrowthMeasurements(
            tree: ProcessTree(processes), ownUser: 1, hasReadOtherUsers: fresh))
      }
      for i in 0...15 {
        let t = i * 60
        look(t, [member(1, 500 + t), helper])
        if i == 7 {
          let others = [
            [helper], [], [member(2, 0)], [member(2, 100, user: 2)],
            [member(2, 100, generation: 1)], [member(2, 100, user: 2)],
          ]
          look(t + 1, [member(1, 501 + t)] + others[mode], fresh: mode == 5)
        }
      }
      #expect(history.growing.isEmpty == (mode != 0 && mode != 5))
    }
  }
  @Test func recordedPrecisionAndGaps() throws {
    let example = try StoreHistoryTests()
    try example.record([example.minute(2), example.minute(3), example.minute(12)])
    let detail = try IncidentReading(before: example.at(3.5), in: example.store)
    #expect(detail.minutes.count == 2)
    #expect(detail.programs.period == example.period(2, 4))
    try example.store.joinMinutes(before: example.at(120))
    let coarse = try IncidentReading(before: example.at(3.5), in: example.store)
    #expect(coarse.minutes.count == 2)
    #expect(coarse.programs.period?.duration == 3600)
    let gap = try IncidentReading(before: example.at(10), in: example.store)
    #expect(gap.minutes.isEmpty)
    #expect(gap.previousEnd == example.at(4))
  }

  @Test func suppressionSurvivesRestart() throws {
    let example = try StoreHistoryTests()
    #expect(try example.store.reserveGrowthAlert(at: start))
    let next = try Store(url: example.url)
    #expect(try !next.reserveGrowthAlert(at: start + 3599))
    #expect(try next.reserveGrowthAlert(at: start + 3600))
  }

  @Test func launchNeverAttributesTheBootMinuteToThePreviousRun() throws {
    let example = try StoreHistoryTests()
    try example.record([example.minute(2), example.minute(15, ["after": 100], startedAt: 15.5)])
    let reading = try IncidentReading(
      before: example.at(15.5), in: example.store, afterRestart: true)
    #expect(reading.minutes.isEmpty)
    #expect(reading.programs.programs.isEmpty)
    #expect(reading.previousEnd == example.at(3))
  }

  @Test func separateKindsAndBoundedAutomaticEvents() {
    let merged = HistoryEvent.merged([
      .init(.gap, at: start), .init(.gap, at: start + 59), .init(.stall, at: start + 59),
      .init(.overload, at: start + 42), .init(.gap, at: start + 120),
    ])
    #expect(merged.count == 4)
    #expect(merged.first(where: { $0.at == start })?.count == 2)
    var history = IncidentHistory()
    for i in 0...200 {
      history.observe(
        at: start + Double(i * 121), awake: .seconds(i * 121), boot: start, machine: nil,
        groups: [], overloadBeganAt: nil)
    }
    #expect(history.events.count == 128)
  }

  @Test func interruptedGrowth() {
    for mode in 0...2 {
      var history = IncidentHistory()
      for i in 0...15 {
        let t = i * 60 + (i == 15 && mode == 0 ? 61 : 0)
        history.observe(
          at: start + Double(t), awake: .seconds(t - (i == 15 && mode == 1 ? 10 : 0)),
          boot: start + (i == 15 && mode == 2 ? 600 : 0), machine: nil,
          groups: [group(500 + i * 40)], overloadBeganAt: nil)
      }
      #expect(history.growing.isEmpty)
    }
  }

  @Test func aPlateauEndsAnEpisodeWithoutRepeatingItOnASingleDip() throws {
    var tracker = GrowthTracker()
    for i in 0...15 {
      tracker.observe([group(500 + i * 35)], at: start + Double(i * 60))
    }
    let first = try #require(tracker.growing.first)
    tracker.observe([group(700)], at: start + 960)
    #expect(tracker.growing.first?.id == first.id)
    for i in 17...40 {
      tracker.observe([group(1000)], at: start + Double(i * 60))
    }
    #expect(tracker.growing.isEmpty)
    for i in 41...56 {
      tracker.observe([group(1000 + (i - 40) * 35)], at: start + Double(i * 60))
    }
    let next = try #require(tracker.growing.first)
    #expect(first.id != next.id)
  }

  @Test func syntheticCost() {
    let groups = (1...1020).map { group(100, members: [Int32($0)], id: String($0)) }
    let processes = (1...1020).map {
      ProcessRecord(
        pid: Int32($0), parentPID: 0, groupID: 1, userID: 1, startedAt: start,
        executablePath: "/example/editor", arguments: [], workingDirectory: nil,
        cpuTime: .seconds(1),
        residentBytes: 100 << 20, isZombie: false, hasTerminal: false, markers: [:])
    }
    let memory = GrowthMeasurements(
      tree: ProcessTree(processes), ownUser: 1, hasReadOtherUsers: false)
    var history = IncidentHistory()
    let elapsed = ContinuousClock().measure {
      for i in 0..<100 {
        history.observe(
          at: start + Double(i * 10), awake: .seconds(i * 10), boot: start, machine: nil,
          groups: groups, overloadBeganAt: nil, memory: memory)
      }
    }
    print("100 incident observations, 1020 synthetic groups: \(elapsed)")
    #expect(history.recent.count == 7)
    #expect(history.growing.isEmpty)
  }
  let start = Date(timeIntervalSinceReferenceDate: 600_000)

  func group(_ size: Int, members: [Int32] = [1], generation: Int = 0, id: String = "one")
    -> LoadGroup
  {
    LoadGroup(
      id: id, title: "Editor", kind: .application, project: nil, cpuPercent: 46,
      memoryBytes: UInt64(size) << 20,
      processes: members.map {
        .init(pid: $0, startedAt: start + Double(generation))
      })
  }

  @Test func mediansAndLimits() {
    func detected(_ values: [Int]) -> Bool {
      var tracker = GrowthTracker()
      for (i, value) in values.enumerated() {
        tracker.observe([group(value)], at: start + Double(i * 60))
      }
      return !tracker.growing.isEmpty
    }
    let line = (0...15).map { 1024 + $0 * 20 }
    #expect(detected(line))
    #expect(!detected(Array(line.dropLast())))
    #expect(!detected(line.map { $0 + 500 }))
    #expect(!detected(line.map { $0 / 2 }))
    #expect(!detected(Array(repeating: 500, count: 15) + [1800]))
    #expect(
      !detected([1024] + Array(repeating: 1110, count: 10) + Array(repeating: 1500, count: 5)))
    #expect(!detected(Array(line.prefix(13)) + [1279, 1279, 2000]))
    #expect(!detected(Array(line.dropLast()) + [1040]))
    #expect(detected(Array(line.prefix(13)) + [1280, 1280, 1280]))
  }

  @Test func membershipResetsEvenBetweenMinutes() {
    for mode in 0...3 {
      var tracker = GrowthTracker()
      for i in 0...15 {
        let at = start + Double(i * 60)
        tracker.observe([group(500 + i * 40, members: [1, 2])], at: at)
        if i == 7 {
          let others = [
            group(800, members: [2, 1]), group(800, members: [1]), group(800, members: [1, 3]),
            group(800, members: [1, 2], generation: 1),
          ]
          tracker.observe([others[mode]], at: at + 2)
        }
      }
      #expect(tracker.growing.count == (mode == 0 ? 1 : 0))
    }
  }

  @Test func overloadUsesTheOnsetEvenWhenItTakesAMinuteToDetect() {
    var history = IncidentHistory()
    let onset = start + 0.125
    for t in [61, 63] {
      history.observe(
        at: start + Double(t), awake: .seconds(t), boot: start, machine: nil,
        groups: [], overloadBeganAt: onset)
    }
    let events = history.events.filter { $0.kind == .overload }
    #expect(events.count == 1)
    #expect(events.first?.at == onset)
    #expect(events.first?.count == 1)
  }

  @Test func interruptionsAndBounds() {
    var history = IncidentHistory()
    func look(_ t: Int, _ awake: Int, boot: Int = 0) {
      history.observe(
        at: start + Double(t), awake: .seconds(awake), boot: start + Double(boot), machine: nil,
        groups: [group(500 + t)], overloadBeganAt: nil)
    }
    for i in 0...14 { look(i * 60, i * 60) }
    look(900, 845)
    #expect(history.events.contains { $0.kind == .sleep })
    #expect(history.growing.isEmpty)
    look(1021, 966)
    #expect(history.events.contains { $0.kind == .gap })
    look(1022, 1, boot: 1021)
    #expect(history.events.contains { $0.kind == .restart })
    #expect(!history.events.contains { $0.kind == .stall })
    for i in 1...400 {
      history.observe(
        at: start + 1022 + Double(i) / 10, awake: .seconds(1 + Double(i) / 10), boot: start + 1021,
        machine: nil, groups: [], overloadBeganAt: start + 1022)
    }
    #expect(history.recent.count <= 64)
    #expect(history.events.filter { $0.kind == .overload }.count == 1)
  }

  @Test func optInAndSuppression() throws {
    var settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    #expect(!settings.growthAlertEnabled)
    settings.growthAlertEnabled = true
    #expect(settings.needsPermission(since: AppSettings()))
    var alerts = GrowthAlerts()
    var tracker = GrowthTracker()
    for i in 0...15 {
      tracker.observe([group(500 + i * 40)], at: start + Double(i * 60))
    }
    let report = try #require(tracker.growing.first)
    #expect(alerts.due([report], at: start, enabled: false) == nil)
    #expect(alerts.due([report], at: start, enabled: true) == nil)
    alerts = GrowthAlerts()
    #expect(alerts.due([report], at: start, enabled: true) != nil)
    #expect(alerts.due([report], at: start + 3600, enabled: true) == nil)
    alerts = GrowthAlerts(last: start)
    #expect(alerts.due([report], at: start + 3599, enabled: true) == nil)
    alerts = GrowthAlerts(last: start)
    #expect(alerts.due([report], at: start + 3600, enabled: true) != nil)
  }

  @Test func markersSurviveAndExpire() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("test.sqlite")
    let store = try Store(url: url)
    for t in [60, 0, 180] {
      try store.markStall(at: start + Double(t), now: start + 180)
    }
    let reopened = try Store(url: url)
    let marks = try reopened.stalls(now: start + 180)
    #expect(marks.map(\.count).sorted() == [1, 2])
    #expect(marks.allSatisfy { $0.kind == .stall })
    try reopened.prune(before: start + 61)
    #expect(try reopened.stalls(now: start + 180).count == 1)
    #expect(try reopened.stalls(now: start + 31 * 86400).isEmpty)
  }
}
