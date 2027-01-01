import AAMCore
import Foundation
import Testing

/// What a person chooses in the chart of the history, with the pointer and with the keys, and what
/// becomes of it as time goes on.
struct HistoryChoiceTests {
  static func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  static func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// A history of a day, so in steps of five minutes, of the minutes in these ranges.
  static func history(
    _ known: [Range<Int>], overloaded: [Range<Int>] = [], starts: [Double] = []
  ) -> LoadHistory {
    LoadHistory(
      of: period(0, 1440),
      minutes: known.joined().map { number in
        MachineMinute(
          start: at(Double(number)), cpuPercent: 10, peakCPUPercent: 10, memoryUsed: 1000,
          swapUsed: 0, pressure: .normal, bytesRead: 0, bytesWritten: 0,
          overload: overloaded.contains { $0.contains(number) } ? [.cpu] : [])
      },
      starts: starts.map(at))
  }

  // MARK: The pointer

  /// The Mac was overloaded from minute 30 on, slept after an hour, and was started again a minute
  /// and a half before the second hour is over.
  static let morning = history([0..<60, 120..<180], overloaded: [30..<37], starts: [118.5])

  static let places: [(pointer: Double, choice: HistoryChoice?)] = [
    (10, .step(period(10, 15))), (14.9, .step(period(10, 15))), (15, .step(period(15, 20))),
    // The overload is a few points away, from its beginning and from its end.
    (25.9, .step(period(25, 30))), (26, .overload(period(30, 37))),
    (33, .overload(period(30, 37))), (41, .overload(period(30, 37))),
    (41.1, .step(period(40, 45))),
    // Nobody knows what went on then.
    (80, nil), (300, nil), (-10, nil),
    // The start can be chosen from the gap before it as well.
    (114.4, nil), (114.5, .start(at(118.5))), (118.5, .start(at(118.5))),
    (122.5, .start(at(118.5))), (122.6, .step(period(120, 125))),
  ]

  @Test(arguments: places)
  func `a click chooses what the pointer is at`(pointer: Double, choice: HistoryChoice?) {
    #expect(Self.morning.choice(at: Self.at(pointer), within: 4 * 60) == choice)
  }

  @Test func `of a start and an overload the nearer one is chosen, and the start when in doubt`() {
    let history = Self.history([0..<60], overloaded: [10..<20, 40..<50], starts: [23, 45])

    func choice(_ pointer: Double) -> HistoryChoice? {
      history.choice(at: Self.at(pointer), within: 10 * 60)
    }
    #expect(choice(21) == .overload(Self.period(10, 20)))
    #expect(choice(21.5) == .start(Self.at(23)))
    #expect(choice(22) == .start(Self.at(23)))
    // This one lies in the middle of an overload.
    #expect(choice(44) == .overload(Self.period(40, 50)))
    #expect(choice(45) == .start(Self.at(45)))
  }

  @Test func `of two overloads the nearer one is chosen`() {
    let history = Self.history([0..<60], overloaded: [10..<20, 24..<30])

    #expect(
      history.choice(at: Self.at(21), within: 600) == .overload(Self.period(10, 20)))
    #expect(
      history.choice(at: Self.at(23), within: 600) == .overload(Self.period(24, 30)))
  }

  // MARK: The keys

  @Test func `the keys go through everything that can be chosen, in the order of time`() {
    let history = Self.history([0..<10, 28..<35], overloaded: [5..<7], starts: [27])
    let expected: [HistoryChoice] = [
      .step(Self.period(0, 5)),
      // It begins together with a step, and goes before it.
      .overload(Self.period(5, 7)), .step(Self.period(5, 10)), .step(Self.period(25, 30)),
      .start(Self.at(27)), .step(Self.period(30, 35)),
    ]

    var forward: [HistoryChoice] = []
    while let next = history.choice(.next, from: forward.last), next != forward.last {
      forward.append(next)
    }
    #expect(forward == expected)

    var backward: [HistoryChoice] = []
    while let next = history.choice(.previous, from: backward.last), next != backward.last {
      backward.append(next)
    }
    #expect(backward == expected.reversed())
    // At either end it stays where it is.
    #expect(history.choice(.next, from: expected.last) == expected.last)
    #expect(history.choice(.previous, from: expected.first) == expected.first)
  }

  @Test func `the keys go on from a time that was chosen in another period`() {
    // It has shorter steps than this one.
    let chosen = HistoryChoice.step(Self.period(11, 12))
    let history = Self.history([0..<30])

    #expect(history.choice(.next, from: chosen) == .step(Self.period(15, 20)))
    #expect(history.choice(.previous, from: chosen) == .step(Self.period(10, 15)))
  }

  @Test func `without a history there is nothing to choose`() {
    let history = Self.history([])

    #expect(history.choice(.next, from: nil) == nil)
    #expect(history.choice(.previous, from: nil) == nil)
    #expect(history.choice(at: Self.at(3), within: 600) == nil)
  }

  // MARK: As time goes on

  @Test func `a step stays chosen until it is over the edge of the period`() {
    let step = HistoryChoice.step(Self.period(10, 15))

    #expect(Self.morning.choice(step, in: Self.period(0, 1440)) == step)
    #expect(Self.morning.choice(step, in: Self.period(14, 1454)) == step)
    #expect(Self.morning.choice(step, in: Self.period(15, 1455)) == nil)
    #expect(Self.morning.choice(step, in: Self.period(-1440, 10)) == nil)
  }

  @Test func `an overload that goes on stays chosen, with all of it`() {
    let chosen = HistoryChoice.overload(Self.period(30, 33))

    #expect(
      Self.morning.choice(chosen, in: Self.period(0, 1440)) == .overload(Self.period(30, 37)))
    // It is another one that begins when this one is over.
    #expect(
      Self.morning.choice(.overload(Self.period(28, 30)), in: Self.period(0, 1440)) == nil)
  }

  @Test func `a start stays chosen when the clock is set by a few seconds`() {
    func choice(_ seconds: Double) -> HistoryChoice? {
      Self.morning.choice(
        .start(Self.at(118.5).addingTimeInterval(seconds)), in: Self.period(0, 1440))
    }
    #expect(choice(0) == .start(Self.at(118.5)))
    #expect(choice(-5) == .start(Self.at(118.5)))
    #expect(choice(6) == nil)
  }
}
