import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What the section History shows while it is read again and again, and while a person goes on
/// choosing: always one time in all its parts, and never the answer to a question that is over.
struct HistoryStateTests {
  let scratch: TemporaryDirectory
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
  }

  static let mac = MachineSize(cores: 12, memory: 24 << 30)
  static let day = 1440.0

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// Records minutes in which one program used a tenth of the Mac, and a Session as much.
  func record(
    _ minutes: Range<Int>, _ program: String = "vite", overload: Set<Overload.Cause> = [],
    startedAt: Double = -100_000
  ) throws {
    for number in minutes {
      let start = at(Double(number))
      try store.record(
        [
          HistoryBucket(
            minute: start, project: Project(root: "/work/\(program)"), session: nil,
            kind: .devServer, cpuSeconds: 72, peakResidentBytes: 1, peakMemoryBytes: 1)
        ],
        load: [
          LoadMinute(
            machine: MachineMinute(
              start: start, cpuPercent: 10, peakCPUPercent: 10, memoryUsed: 1000, swapUsed: 0,
              pressure: .normal, bytesRead: 0, bytesWritten: 0, overload: overload),
            programs: [
              ProgramTotal(
                program: program, cpuSeconds: 72, peakMemoryBytes: 1000, bytesRead: 0,
                bytesWritten: 0)
            ], macStartedAt: at(startedAt))
        ])
    }
  }

  /// What the store answers about what is asked for now, or was a moment ago.
  func answer(_ state: HistoryState, at now: Double) throws -> HistoryReading {
    try HistoryReading(
      of: state.period, until: at(now), on: Self.mac, choice: state.choice, in: store)
  }

  // MARK: One reading

  @Test func `the chart and both tables are about the same time`() throws {
    try record(-3000 ..< -2998, "early")
    try record(0..<5, "late")

    for (period, programs) in [(HistoryPeriod.day, ["late"]), (.week, ["early", "late"])] {
      let reading = try HistoryReading(
        of: period, until: at(5), on: Self.mac, choice: nil, in: store)

      #expect(reading.interval == period.interval(until: at(5)))
      #expect(reading.load.course.count == programs.count)
      #expect(reading.programs.programs.map(\.program) == programs)
      #expect(Set(reading.projects.projects.map(\.project.name)) == Set(programs))
      #expect(reading.mac == Self.mac)
      #expect(reading.chosen == nil)
    }
  }

  @Test func `what one reading gives goes on show together`() throws {
    try record(0..<5)
    var state = HistoryState()
    #expect(state.reading == nil)

    let answer = try answer(state, at: 5)
    state.show(answer)

    #expect(state.reading == answer)
  }

  // MARK: Another period

  @Test func `while another period is read the old one stays on show`() throws {
    try record(0..<5)
    var state = HistoryState()
    let day = try answer(state, at: 5)
    state.show(day)

    state.period = .month

    #expect(state.reading == day)
    state.show(try answer(state, at: 6))
    #expect(state.reading?.period == .month)
  }

  @Test func `an answer about a period nobody looks at any more is thrown away`() throws {
    try record(0..<5)
    var state = HistoryState()
    state.show(try answer(state, at: 5))
    state.period = .month
    let late = try answer(state, at: 5)
    state.period = .week
    let week = try answer(state, at: 6)

    state.show(week)
    state.show(late)

    #expect(state.reading == week)
    // Nor does it matter any more that it failed.
    state.fail(for: .month)
    #expect(state.reading == week)
    #expect(!state.isUnavailable)
  }

  @Test func `a question that failed says so until the next one succeeds`() throws {
    try record(0..<5)
    var state = HistoryState()
    state.show(try answer(state, at: 5))

    state.fail(for: .day)
    #expect(state.isUnavailable)

    state.show(try answer(state, at: 6))
    #expect(!state.isUnavailable)
  }

  // MARK: What is chosen

  /// A state that shows a day up to a minute, with everything there is to know about it.
  func state(until now: Double, chosen moment: Double? = nil) throws -> HistoryState {
    var state = HistoryState()
    state.show(try answer(state, at: now))
    if let moment {
      state.choose(at: at(moment), within: 0)
      try answerChoice(of: &state)
    }
    return state
  }

  func answerChoice(of state: inout HistoryState) throws {
    if let choice = state.unanswered { state.show(try ChosenTime(choice, in: store)) }
  }

  @Test func `a click asks what went on then, and nothing else`() throws {
    try record(0..<10)
    var state = try state(until: 10)
    #expect(state.unanswered == nil)

    state.choose(at: at(7), within: 0)

    #expect(state.choice == .step(period(5, 10)))
    #expect(state.unanswered == .step(period(5, 10)))
    try answerChoice(of: &state)
    #expect(state.chosen?.programs.period == period(5, 10))
    #expect(state.unanswered == nil)
  }

  @Test func `the answer about a time that is not chosen any more is thrown away`() throws {
    try record(0..<10)
    var state = try state(until: 10, chosen: 7)
    let late = try ChosenTime(.step(period(5, 10)), in: store)

    state.choose(.previous)
    try answerChoice(of: &state)
    state.show(late)
    #expect(state.chosen?.choice == .step(period(0, 5)))

    state.chooseNothing()
    state.show(late)
    #expect(state.choice == nil)
    #expect(state.chosen == nil)
  }

  @Test func `a choice stays while new minutes come in, and more is known about it`() throws {
    try record(0..<7)
    var state = try state(until: 7, chosen: 6)
    #expect(state.chosen?.programs.period == period(5, 7))

    try record(7..<9)
    state.show(try answer(state, at: 9))

    #expect(state.choice == .step(period(5, 10)))
    #expect(state.chosen?.programs.period == period(5, 9))
    #expect(state.unanswered == nil)
  }

  @Test func `an overload that goes on stays chosen, with all of it`() throws {
    try record(0..<4, overload: [.cpu])
    var state = try state(until: 4, chosen: 1)
    #expect(state.choice == .overload(period(0, 4)))

    try record(4..<9, overload: [.cpu])
    state.show(try answer(state, at: 9))

    #expect(state.choice == .overload(period(0, 9)))
    #expect(state.chosen?.programs.period == period(0, 9))
  }

  @Test func `a choice goes with the period it lies in`() throws {
    try record(-3000 ..< -2995)
    try record(0..<5)
    var state = try state(until: 5, chosen: 2)

    state.period = .week
    state.show(try answer(state, at: 5))
    // A longer period has longer steps. What was chosen is still what it was.
    #expect(state.choice == .step(period(0, 5)))
    #expect(state.chosen?.choice == state.choice)

    state.choose(at: at(-2998), within: 0)
    try answerChoice(of: &state)
    #expect(state.chosen != nil)
    state.period = .day
    #expect(state.choice != nil)
    state.show(try answer(state, at: 5))
    #expect(state.choice == nil)
    #expect(state.chosen == nil)
  }

  @Test func `what is chosen while an answer is on its way is not lost`() throws {
    try record(-3000 ..< -2995)
    try record(0..<10)
    var state = try state(until: 10, chosen: 2)
    let onItsWay = try answer(state, at: 11)

    state.choose(at: at(7), within: 0)
    state.show(onItsWay)

    #expect(state.choice == .step(period(5, 10)))
    #expect(state.unanswered == .step(period(5, 10)))

    // It can also lie outside the period that was on its way.
    state.period = .week
    state.show(try answer(state, at: 11))
    state.period = .day
    let day = try answer(state, at: 12)
    state.choose(at: at(-2998), within: 0)
    state.show(day)
    #expect(state.choice == nil)
    #expect(state.chosen == nil)
    #expect(state.unanswered == nil)
  }

  @Test func `without anything on show there is nothing to choose`() {
    var state = HistoryState()

    state.choose(at: at(7), within: 600)
    state.choose(.next)

    #expect(state.choice == nil)
  }
}
