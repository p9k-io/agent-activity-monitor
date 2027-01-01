import AAMCore
import Foundation
import Testing

/// What is said beside the chart about a time a person chose in it.
struct ChosenTimeTests {
  static let gigabyte: UInt64 = 1 << 30
  static let mac = MachineSize(cores: 12, memory: 24 * gigabyte)
  static let british = Locale(identifier: "en_GB")

  /// The epoch is 9:00 on 15 January in Prague, and now it is 13:00.
  static func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }
  static let now = at(240)

  static func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  static func step(
    cpu: Double = 50, peak: Double? = nil, memory: UInt64 = 12 * gigabyte, swap: UInt64 = 0,
    pressure: MemoryPressure = .normal, read: Double = 0, written: Double = 0
  ) -> LoadHistory.Step {
    LoadHistory.Step(
      period: period(110, 115), cpuPercent: cpu, peakCPUPercent: peak ?? cpu, memoryUsed: memory,
      swapUsed: swap, pressure: pressure, readPerSecond: read, writtenPerSecond: written)
  }

  static func overload(
    _ start: Double, _ end: Double, _ causes: Set<Overload.Cause> = [.cpu]
  ) -> LoadHistory.OverloadedTime {
    LoadHistory.OverloadedTime(period: period(start, end), causes: causes)
  }

  static func total(
    _ program: String, cpu: Double = 0, memory: UInt64 = 0, read: UInt64 = 0, written: UInt64 = 0
  ) -> ProgramTotal {
    ProgramTotal(
      program: program, cpuSeconds: cpu, peakMemoryBytes: memory, bytesRead: read,
      bytesWritten: written)
  }

  static func time(
    _ choice: HistoryChoice = .step(period(110, 115)),
    about known: DateInterval? = period(110, 115),
    programs: [ProgramTotal] = [total("vite", cpu: 1)], machine: LoadHistory.Step? = step(),
    overloads: [LoadHistory.OverloadedTime] = []
  ) -> ChosenTime {
    ChosenTime(
      choice, programs: ProgramReport(period: known, programs: programs), machine: machine,
      overloads: overloads)
  }

  static func title(_ time: ChosenTime, _ resource: Resource = .cpu) -> String {
    time.title(
      of: resource, now: now, calendar: MomentWordingTests.calendar(), locale: british)
  }

  static func detail(_ time: ChosenTime, _ resource: Resource = .cpu) -> String? {
    time.detail(
      of: resource, now: now, calendar: MomentWordingTests.calendar(), locale: british)
  }

  // MARK: Which time it is

  @Test func `the title says which time the list is about, and what the Mac used in it`() {
    let machine = Self.step(cpu: 95.2, memory: 11 * Self.gigabyte, read: 20e6, written: 164e6)

    #expect(Self.title(Self.time(machine: machine)) == "Today 10:50–10:55 · 95 %")
    #expect(Self.title(Self.time(machine: machine), .memory) == "Today 10:50–10:55 · 11 GB")
    #expect(Self.title(Self.time(machine: machine), .disk) == "Today 10:50–10:55 · 184 MB/s")
  }

  @Test func `after a few days it is about the whole hours that are left`() {
    let asked = Self.period(-8635, -8630)

    #expect(
      Self.title(Self.time(.step(asked), about: Self.period(-8640, -8580)))
        == "9 Jan 9:00–10:00 · 50 %")
  }

  @Test func `without anything known it says which time was chosen`() {
    #expect(Self.title(Self.time(about: nil, programs: [], machine: nil)) == "Today 10:50–10:55")
    #expect(
      Self.title(Self.time(.start(Self.at(-62)), about: nil, programs: [], machine: nil))
        == "Started today, 7:58")
  }

  @Test func `when only the Mac is known it says which time that is about`() {
    // The programs of the oldest hour go before the last of its minutes.
    let step = Self.time(.step(Self.period(100, 120)), about: nil, programs: [])
    let start = Self.time(.start(Self.at(116)), about: nil, programs: [])

    #expect(Self.title(step) == "Today 10:50–10:55 · 50 %")
    #expect(Self.title(start) == "Today 10:50–10:55 · 50 %")
    #expect(Self.detail(start) == "The last minutes before the start today, 10:56")
  }

  // MARK: What applies

  @Test func `an ordinary time needs no explanation`() {
    #expect(Self.detail(Self.time()) == nil)
    #expect(Self.detail(Self.time(), .memory) == nil)
  }

  @Test func `an overload is told as long as it was, and its cause when it is another resource`() {
    let byCPU = Self.time(overloads: [Self.overload(108, 115)])
    let byMemory = Self.time(overloads: [Self.overload(108, 115, [.memory])])
    let byBoth = Self.time(overloads: [Self.overload(108, 115, [.memory, .cpu])])

    #expect(Self.detail(byCPU) == "Overloaded for 7m")
    #expect(Self.detail(byCPU, .memory) == "Overloaded for 7m by CPU")
    #expect(Self.detail(byMemory) == "Overloaded for 7m by memory")
    #expect(Self.detail(byBoth) == "Overloaded for 7m")
    #expect(
      Self.detail(byBoth, .disk)
        == "Overloaded for 7m by CPU and memory · 0 MB/s read · 0 MB/s written")
  }

  @Test func `several overloads in one step are told together`() {
    let overloads = [Self.overload(0, 50), Self.overload(60, 71, [.memory])]

    #expect(Self.detail(Self.time(overloads: overloads)) == "Overloaded for 1h 1m")
  }

  @Test(arguments: [(50.0, 54.9, nil), (50, 55, "Up to 55 %"), (95.2, 97.1, nil)])
  func `the highest look is told when it found clearly more than the average`(
    average: Double, peak: Double, expected: String?
  ) {
    #expect(
      Self.detail(Self.time(machine: Self.step(cpu: average, peak: peak))) == expected)
  }

  @Test func `memory is told with its swap and with a pressure that is not normal`() {
    func detail(swap: UInt64, _ pressure: MemoryPressure) -> String? {
      Self.detail(Self.time(machine: Self.step(swap: swap, pressure: pressure)), .memory)
    }

    #expect(detail(swap: 2 * Self.gigabyte, .normal) == "2 GB swap")
    #expect(detail(swap: 2 * Self.gigabyte, .warning) == "2 GB swap · pressure warning")
    #expect(detail(swap: 0, .critical) == "Pressure critical")
  }

  @Test func `the disk is told by what was read and what was written`() {
    #expect(
      Self.detail(Self.time(machine: Self.step(read: 20e6, written: 164e6)), .disk)
        == "20 MB/s read · 164 MB/s written")
  }

  /// The Mac was started at 7:58 today, or at 10:12 on 9 January.
  static let starts: [(start: Double, known: DateInterval?, text: String)] = [
    (-62, period(-67, -62), "The last minutes before the start today, 7:58"),
    // The Mac was off for the night.
    (-62, period(-600, -595), "The last minutes before the start today, 7:58"),
    // After three days nobody can tell the minutes of an hour any more.
    (-8568, period(-8640, -8580), "The last hour before the start 9 Jan, 10:12"),
    (-8568, period(-8580, -8520), "The hour around the start 9 Jan, 10:12"),
    (-8568, period(-8640, -8520), "The 2 hours around the start 9 Jan, 10:12"),
    (-62, nil, "Nothing is recorded from before it."),
  ]

  @Test(arguments: starts)
  func `of a start it is told what the list has to do with it`(
    start: Double, known: DateInterval?, text: String
  ) {
    let time = Self.time(
      .start(Self.at(start)), about: known, machine: known == nil ? nil : Self.step())

    #expect(Self.detail(time) == text)
  }

  @Test func `a freeze is told by the start, the overload before it and the memory`() {
    let time = Self.time(
      .start(Self.at(-62)), about: Self.period(-67, -62),
      machine: Self.step(memory: 23 * Self.gigabyte, swap: 6 * Self.gigabyte, pressure: .critical),
      overloads: [Self.overload(-75, -62, [.memory])])

    #expect(
      Self.detail(time, .memory)
        == "The last minutes before the start today, 7:58 · Overloaded for 13m · 6 GB swap · "
        + "pressure critical")
  }

  @Test func `in a narrow place a new line begins with the next thing that is said`() {
    #expect(
      Format.brokenBetweenParts("Overloaded for 7m by CPU · 0.7 MB/s read")
        == "Overloaded\u{a0}for\u{a0}7m\u{a0}by\u{a0}CPU\u{a0}· 0.7\u{a0}MB/s\u{a0}read")
    // What is longer than a line has to be broken itself.
    let long = "The last minutes before the start today, 7:58"
    #expect(
      Format.brokenBetweenParts("\(long) · up to 97 %")
        == "\(long)\u{a0}· up\u{a0}to\u{a0}97\u{a0}%")
  }

  // MARK: The programs

  @Test func `programs are listed by what they used of the resource on show`() {
    let time = Self.time(
      programs: [
        Self.total("vite", cpu: 90, memory: Self.gigabyte, read: 5, written: 0),
        Self.total(ProgramTotal.untraced, cpu: 600, memory: 0, read: 0, written: 80),
        Self.total("clang", cpu: 180, memory: 3 * Self.gigabyte, read: 0, written: 10),
        Self.total(ProgramTotal.others, cpu: 30, memory: 2 * Self.gigabyte, read: 5, written: 0),
      ], machine: Self.step(cpu: 50, read: 10e6, written: 90e6))

    func rows(_ resource: Resource) -> [[String]] {
      time.rows(by: resource, on: Self.mac, locale: Self.british).map { [$0.label, $0.text] }
    }
    // Together 900 seconds, which is 600 % of one core.
    #expect(
      rows(.cpu) == [
        ["clang", "120 %"], ["vite", "60 %"], ["Other programs", "20 %"],
        ["Not traced to a program", "400 %"],
      ])
    // Nobody can tell what the system itself holds, so there is nothing to say about it.
    #expect(
      rows(.memory) == [["clang", "3 GB"], ["vite", "1 GB"], ["Other programs", "2 GB"]])
    #expect(
      rows(.disk) == [
        ["clang", "10 MB/s"], ["vite", "5 MB/s"], ["Other programs", "5 MB/s"],
        ["Not traced to a program", "80 MB/s"],
      ])
  }

  @Test func `what would read as nothing is left out`() {
    let time = Self.time(
      programs: [
        Self.total("vite", cpu: 9990, memory: 1, read: 999_000),
        Self.total("cron", cpu: 5, memory: 0, read: 500),
        Self.total("git", cpu: 9, memory: 0, read: 2000),
      ], machine: Self.step(cpu: 10, read: 100e6))

    func programs(_ resource: Resource) -> [String] {
      time.rows(by: resource, on: Self.mac).map(\.program)
    }
    #expect(programs(.cpu) == ["vite"])
    #expect(programs(.memory) == ["vite"])
    // 200 kB a second are told, 50 are not.
    #expect(programs(.disk) == ["vite", "git"])
  }

  @Test func `a list without programs says why`() {
    #expect(
      Self.time(about: nil, programs: [], machine: nil).emptyText(for: .cpu)
        == "Which programs ran then is not recorded.")
    #expect(Self.time(programs: []).emptyText(for: .cpu) == "Hardly anything used the CPU then.")
    #expect(Self.time(programs: []).emptyText(for: .disk) == "Hardly anything used the disk then.")
    #expect(Self.time(programs: []).rows(by: .cpu, on: Self.mac).isEmpty)
    #expect(
      Self.time(machine: nil).rows(by: .disk, on: Self.mac).isEmpty)
  }

  // MARK: The line of a start

  @Test func `a start is labelled with its day and its time`() {
    func label(_ minutes: Double) -> String {
      LoadHistory.startLabel(
        Self.at(minutes), now: Self.now, calendar: MomentWordingTests.calendar(),
        locale: Self.british)
    }

    #expect(label(-62) == "Started today, 7:58")
    #expect(label(-8568) == "Started 9 Jan, 10:12")
  }
}
