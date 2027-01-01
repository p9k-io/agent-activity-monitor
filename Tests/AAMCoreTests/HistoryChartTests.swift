import AAMCore
import Foundation
import Testing

/// What the chart of the history draws, and where.
struct HistoryChartTests {
  static let gigabyte: UInt64 = 1 << 30
  static let mac = MachineSize(cores: 12, memory: 24 * gigabyte)
  static let british = Locale(identifier: "en_GB")

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// A minute so many minutes after the epoch.
  func minute(
    _ number: Double, cpu: Double = 10, memory: UInt64 = 1000, read: UInt64 = 0,
    written: UInt64 = 0, overload: Set<Overload.Cause> = []
  ) -> MachineMinute {
    MachineMinute(
      start: at(number), cpuPercent: cpu, peakCPUPercent: cpu, memoryUsed: memory, swapUsed: 0,
      pressure: .normal, bytesRead: read, bytesWritten: written, overload: overload)
  }

  func points(_ values: [(Double, Double)]) -> [LoadHistory.Point] {
    values.map { LoadHistory.Point(moment: at($0.0), amount: $0.1) }
  }

  // MARK: The curve

  @Test func `a curve goes through the middle of its steps, from the first to the last`() {
    let history = LoadHistory(
      of: period(0, 60), minutes: [minute(3, cpu: 20), minute(4, cpu: 60), minute(5, cpu: 40)],
      starts: [])

    #expect(
      history.curves(of: .cpu, in: period(0, 60))
        == [points([(3, 20), (3.5, 20), (4.5, 60), (5.5, 40), (6, 40)])])
  }

  @Test func `a run of a single step has a width, and nothing is drawn between two runs`() {
    // The Mac woke up for a minute in the night.
    let history = LoadHistory(
      of: period(0, 60), minutes: [minute(0, cpu: 20), minute(30, cpu: 5), minute(50, cpu: 70)],
      starts: [])

    #expect(
      history.curves(of: .cpu, in: period(0, 60)) == [
        points([(0, 20), (0.5, 20), (1, 20)]), points([(30, 5), (30.5, 5), (31, 5)]),
        points([(50, 70), (50.5, 70), (51, 70)]),
      ])
  }

  @Test func `a step that reaches over the edge of the period is drawn up to the edge`() {
    // Steps go by the clock, in a day every five minutes. This one is asked for at 8:03.
    let day = period(-1437, 3)
    let history = LoadHistory(
      of: day, minutes: [minute(-1437, cpu: 30), minute(0, cpu: 50), minute(1, cpu: 50)],
      starts: [])

    #expect(
      history.curves(of: .cpu, in: day) == [
        points([(-1437, 30), (-1436, 30), (-1435, 30)]), points([(0, 50), (1.5, 50), (3, 50)]),
      ])
  }

  @Test func `memory is what was in use, and the disk is what was read and written together`() {
    let history = LoadHistory(
      of: period(0, 60), minutes: [minute(0, memory: 7000, read: 600, written: 1200)], starts: [])

    #expect(
      history.curves(of: .memory, in: period(0, 60))
        == [points([(0, 7000), (0.5, 7000), (1, 7000)])])
    #expect(
      history.curves(of: .disk, in: period(0, 60)) == [points([(0, 30), (0.5, 30), (1, 30)])])
  }

  @Test func `what is chosen is marked where the line is at that time`() {
    let history = LoadHistory(
      of: period(0, 60),
      minutes: [minute(0, cpu: 20), minute(1, cpu: 60), minute(2, cpu: 40), minute(30, cpu: 5)],
      starts: [at(29)])

    func mark(_ choice: HistoryChoice) -> LoadHistory.Mark {
      history.mark(for: choice, of: .cpu, in: period(0, 60))
    }
    #expect(mark(.step(period(1, 2))) == LoadHistory.Mark(moment: at(1.5), amount: 60))
    // Between the middle of one step and that of the next it goes straight.
    #expect(mark(.overload(period(0, 2))) == LoadHistory.Mark(moment: at(1), amount: 40))
    #expect(mark(.overload(period(0, 0.5))) == LoadHistory.Mark(moment: at(0.25), amount: 20))
    // Of a step at the edge only a part is drawn.
    #expect(mark(.step(period(-2, 1))) == LoadHistory.Mark(moment: at(0.5), amount: 20))
    // A start has a line already, and there is nothing to be on.
    #expect(mark(.start(at(29))) == LoadHistory.Mark(moment: at(29), amount: nil))
    // Chosen when it was known, and drawn in steps that leave it out.
    #expect(mark(.step(period(10, 12))) == LoadHistory.Mark(moment: at(11), amount: nil))
  }

  // MARK: How high it goes

  @Test func `the CPU goes up to all of the Mac, however little it was used`() {
    let scale = LoadScale(of: .cpu, on: Self.mac, highest: 3)

    #expect(scale.marks == [0, 25, 50, 75, 100])
    #expect(scale.top == 100)
    #expect(
      scale.marks.map { scale.label(for: $0, locale: Self.british) }
        == ["0 %", "25 %", "50 %", "75 %", "100 %"])
  }

  @Test func `memory goes up to what the Mac has, with marks at the quarters`() {
    let scale = LoadScale(of: .memory, on: Self.mac, highest: 3)

    #expect(scale.marks == [0, 6, 12, 18, 24].map { Double($0 * Self.gigabyte) })
    #expect(
      scale.marks.map { scale.label(for: $0, locale: Self.british) }
        == ["0 GB", "6 GB", "12 GB", "18 GB", "24 GB"])
  }

  /// The highest step in megabytes a second, and what is marked then.
  static let diskMarks: [(highest: Double, marks: [Double])] = [
    (184, [0, 50, 100, 150, 200]), (99, [0, 20, 40, 60, 80, 100]), (7, [0, 2, 4, 6, 8]),
    // Always above the highest step, so that it does not touch the edge.
    (200, [0, 50, 100, 150, 200, 250]), (100, [0, 50, 100, 150]), (20, [0, 5, 10, 15, 20, 25]),
    (1400, [0, 500, 1000, 1500]),
    // What next to nothing is does not look like much.
    (0.3, [0, 0.2, 0.4, 0.6, 0.8, 1]), (0, [0, 0.2, 0.4, 0.6, 0.8, 1]),
  ]

  @Test(arguments: diskMarks)
  func `the disk goes up to a round number above the highest step`(
    highest: Double, marks: [Double]
  ) {
    let scale = LoadScale(of: .disk, on: Self.mac, highest: highest * 1e6)

    #expect(scale.marks.map { ($0 / 1e5).rounded() / 10 } == marks)
    #expect(scale.top > highest * 1e6)
  }

  @Test func `the disk is told as so much a second`() {
    let scale = LoadScale(of: .disk, on: Self.mac, highest: 1400e6)

    #expect(
      scale.marks.map { scale.label(for: $0, locale: Self.british) }
        == ["0 MB/s", "500 MB/s", "1 GB/s", "1.5 GB/s"])
  }

  @Test func `the scale of a history fits its highest step`() {
    let history = LoadHistory(
      of: period(0, 60),
      minutes: [minute(0, written: 600_000_000), minute(1, read: 6_000_000_000), minute(9)],
      starts: [])

    #expect(history.scale(of: .disk, on: Self.mac).top == 150e6)
  }

  // MARK: The time axis

  /// The moments of the marks in minutes since the epoch, which is 9:00 on a Friday in Prague.
  func marks(_ period: HistoryPeriod, until now: Double) -> [(minutes: Double, label: String)] {
    period.marks(
      in: period.interval(until: at(now)), calendar: MomentWordingTests.calendar(),
      locale: Self.british
    ).map { (($0.moment.timeIntervalSince(epoch) / 60), $0.label) }
  }

  @Test func `a day is marked every four hours by the clock`() {
    let marks = marks(.day, until: 4.5 * 60)

    #expect(marks.map(\.minutes) == [-1020, -780, -540, -300, -60, 180])
    #expect(marks.map(\.label) == ["16:00", "20:00", "0:00", "4:00", "8:00", "12:00"])
  }

  @Test func `a week is marked where its days begin`() {
    let marks = marks(.week, until: 4.5 * 60)

    #expect(marks.map(\.minutes) == (-6...0).map { Double($0) * 1440 - 540 })
    #expect(
      marks.map(\.label)
        == ["9 Jan", "10 Jan", "11 Jan", "12 Jan", "13 Jan", "14 Jan", "15 Jan"])
  }

  @Test func `a month is marked where its weeks begin`() {
    var calendar = MomentWordingTests.calendar()
    let month = HistoryPeriod.month.interval(until: epoch)
    func labels() -> [String] {
      HistoryPeriod.month.marks(in: month, calendar: calendar, locale: Self.british).map(\.label)
    }

    calendar.firstWeekday = 2
    #expect(labels() == ["21 Dec", "28 Dec", "4 Jan", "11 Jan"])
    calendar.firstWeekday = 1
    #expect(labels() == ["20 Dec", "27 Dec", "3 Jan", "10 Jan"])
  }

  @Test func `marks stay on the hour when the clock is changed`() throws {
    // In the night to 29 March the clock went from 2:00 to 3:00.
    let period = HistoryPeriod.day.interval(until: try MomentWordingTests.moment(29, 3, 13))

    let marks = HistoryPeriod.day.marks(
      in: period, calendar: MomentWordingTests.calendar(), locale: Self.british)

    #expect(marks.map(\.label) == ["12:00", "16:00", "20:00", "0:00", "4:00", "8:00", "12:00"])
  }

  @Test func `a label right at the beginning has no room and goes`() {
    // It is 19:55, so the day begins five minutes before 20:00.
    let day = HistoryPeriod.day.interval(until: at(655))
    func labels(margin: TimeInterval) -> [String] {
      HistoryPeriod.day.marks(
        in: day, margin: margin, calendar: MomentWordingTests.calendar(), locale: Self.british
      ).map(\.label)
    }

    let others = ["0:00", "4:00", "8:00", "12:00", "16:00"]
    #expect(labels(margin: 300) == ["20:00"] + others)
    #expect(labels(margin: 301) == others)
  }

  @Test func `the periods are the last 24 hours, 7 and 30 days`() {
    #expect(HistoryPeriod.allCases.map(\.label) == ["24 hours", "7 days", "30 days"])
    #expect(
      HistoryPeriod.allCases.map { $0.interval(until: epoch) }
        == [1, 7, 30].map { period(-$0 * 1440, 0) })
  }

  // MARK: Overloads

  @Test func `an overload is wide enough to be seen, however short it was`() {
    let minutes = [0, 15, 30, 31, 32, 33, 34, 35, 36, 59].map {
      minute($0, overload: $0 == 30 ? [] : [.cpu])
    }
    let history = LoadHistory(of: period(0, 60), minutes: minutes, starts: [])

    #expect(
      history.bands(in: period(0, 60), atLeast: 0)
        == [period(0, 1), period(15, 16), period(31, 37), period(59, 60)])
    // It grows to both sides, but not over the edges.
    #expect(
      history.bands(in: period(0, 60), atLeast: 4 * 60)
        == [period(0, 4), period(13.5, 17.5), period(31, 37), period(56, 60)])
  }

  // MARK: Starts of the Mac

  /// The sides of labels that are 100 points wide.
  func sides(_ lines: [Double], in width: Double = 600) -> [LabelSide?] {
    LabelSide.sides(of: lines, widths: lines.map { _ in 100 }, in: width)
  }

  @Test func `a start is labelled beside its line, and without room not at all`() {
    #expect(sides([300]) == [.left])
    // At the left edge there is only room on the other side.
    #expect(sides([40]) == [.right])
    #expect(sides([100]) == [.left])
    #expect(sides([99]) == [.right])
    // The latest is the one a person looks for first.
    #expect(sides([300, 380]) == [.left, .right])
    #expect(sides([300, 380, 440]) == [.left, nil, .right])
    // It would lie over the line of another start.
    #expect(sides([300, 350, 599]) == [.left, .right, .left])
    #expect(sides([540, 560, 580]) == [.left, nil, nil])
    #expect(sides([50], in: 90) == [nil])
    #expect(sides([]) == [])
  }

  @Test func `a label goes to its other side when that makes room for another`() {
    // The first has no room at the edge, and on its right only when the second is not there.
    #expect(sides([40, 180]) == [.right, .right])
    #expect(sides([40, 180, 320, 590]) == [.right, .right, .right, .left])
    // Here the latest cannot move, and it is the one a person looks for first.
    #expect(sides([40, 180], in: 250) == [nil, .left])
    #expect(sides([40, 180, 320], in: 400) == [nil, .left, .left])
    // Where both fit between two lines, nobody has to move.
    #expect(sides([40, 240]) == [.right, .left])
  }
}
