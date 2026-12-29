import AAMCore
import Foundation
import Testing

/// What Overview and the panel in the menu bar say about the whole Mac.
struct OverviewWordingTests {
  typealias Words = MachineWordingTests

  static let english = Locale(identifier: "en_US")
  static let gigabyte: UInt64 = 1 << 30

  // MARK: Tiles

  @Test func `each tile has how much is used and what that is of`() {
    // What programs hold is more than what is used, and no tile is about that.
    let load = Words.load(
      used: 48 * Self.gigabyte, held: 60 * Self.gigabyte, read: 20e6, written: 164e6)
    func text(_ resource: Resource) -> [String] {
      [
        load.valueText(of: resource, locale: Self.english),
        load.detail(of: resource, heat: "Very hot", locale: Self.english),
      ]
    }

    #expect(text(.cpu) == ["93 %", "14.9 of 16 cores · very hot"])
    #expect(text(.memory) == [Format.memory(48 * Self.gigabyte), load.memory.text])
    #expect(text(.disk) == ["184 MB/s", "20 MB/s read · 164 MB/s written"])
  }

  /// A bar tells how much of all there is of it. Of the disk nobody knows that.
  @Test func `how full the Mac is`() {
    let load = Words.load(
      cpu: 25, used: 32 * Self.gigabyte, held: 64 * Self.gigabyte, read: 20e6)

    #expect(load.fullness(of: .cpu) == 0.25)
    #expect(load.fullness(of: .memory) == 0.25)
    #expect(load.fullness(of: .disk) == nil)
  }

  @Test func `whoever does not see the course hears between what it went`() {
    let course = [20, 95.4, 63].map { Words.load(cpu: $0, read: $0 * 1e6) }

    #expect(
      Resource.cpu.courseText(course, locale: Self.english)
        == "CPU in the last 10 minutes: between 20 % and 95 %")
    #expect(
      Resource.disk.courseText(course, locale: Self.english)
        == "Disk in the last 10 minutes: between 20 MB/s and 95 MB/s")
    #expect(Resource.cpu.courseText([]) == "CPU in the last 10 minutes: not measured yet")
  }

  // MARK: Overload

  static func overload(_ cause: Overload.Cause, _ programs: [(String, Double)]) -> Overload {
    Overload(
      firstCause: cause, beganAt: epoch.addingTimeInterval(-245),
      heaviest: programs.map { name, amount in
        ProgramShare(
          program: Program(name: name, recordedName: name),
          usage: ProcessUsage(ownPercent: cause == .cpu ? amount : 1),
          memoryBytes: cause == .memory ? UInt64(amount) * gigabyte : 1)
      })
  }

  static let busy = overload(.cpu, [("vitest", 1012), ("Spotlight", 131), ("train.py", 96)])
  static let short = overload(.memory, [("Unity", 18), ("opencode", 9)])

  @Test func `an overload is told with its cause, since when, and what is most of it`() {
    #expect(
      Self.busy.headline(now: epoch)
        == "This Mac is overloaded: its CPU has been almost full for 4m.")
    #expect(
      Self.busy.programsText(locale: Self.english)
        == "vitest 1,012 %, Spotlight 131 %, train.py 96 %")
    #expect(
      Self.short.headline(now: epoch)
        == "This Mac is overloaded: memory has been short for 4m.")
    #expect(
      Self.short.programsText()
        == "Unity \(Format.memory(18 * Self.gigabyte)), opencode \(Format.memory(9 * Self.gigabyte))"
    )
    #expect(Self.overload(.cpu, []).programsText() == nil)
  }

  @Test func `where there is less room an overload is told in a few words`() {
    #expect(Self.busy.shortHeadline(now: epoch) == "Overloaded for 4m")
    #expect(Self.short.shortHeadline(now: epoch) == "Short of memory for 4m")
  }

  @Test func `an overload knows what there is too little of`() {
    #expect(Self.busy.resource == .cpu)
    #expect(Self.short.resource == .memory)
  }

  // MARK: The icon

  @Test(arguments: [
    (0, "gauge.with.dots.needle.0percent"), (9.9, "gauge.with.dots.needle.0percent"),
    (10, "gauge.with.dots.needle.33percent"), (29.9, "gauge.with.dots.needle.33percent"),
    (30, "gauge.with.dots.needle.50percent"), (54.9, "gauge.with.dots.needle.50percent"),
    (55, "gauge.with.dots.needle.67percent"), (79.9, "gauge.with.dots.needle.67percent"),
    (80, "gauge.with.dots.needle.100percent"), (100, "gauge.with.dots.needle.100percent"),
  ])
  func `the gauge goes by the CPU of the whole Mac`(percent: Double, symbol: String) {
    let status = MenuBarStatus(machine: Words.load(cpu: percent), overload: nil)

    #expect(status.symbol == symbol)
  }

  @Test func `an overload shows a sign of its own, whatever it is about`() {
    for overload in [Self.busy, Self.short] {
      let status = MenuBarStatus(machine: Words.load(cpu: 12), overload: overload)
      #expect(status.symbol == "exclamationmark.triangle.fill")
    }
  }

  @Test func `whoever does not see the icon hears what it shows`() {
    func text(_ load: MachineLoad?, _ overload: Overload? = nil) -> String {
      MenuBarStatus(machine: load, overload: overload).label
    }

    #expect(text(Words.load(cpu: 3)) == "Agent Activity Monitor, CPU hardly used")
    #expect(text(Words.load(cpu: 21)) == "Agent Activity Monitor, CPU lightly used")
    #expect(text(Words.load(cpu: 48)) == "Agent Activity Monitor, CPU half used")
    #expect(text(Words.load(cpu: 63.2)) == "Agent Activity Monitor, CPU mostly used")
    #expect(text(Words.load(cpu: 93)) == "Agent Activity Monitor, CPU almost full")
    #expect(
      text(Words.load(cpu: 95), Self.busy) == "Agent Activity Monitor, this Mac is overloaded")
    #expect(text(Words.load(cpu: 9), Self.short) == "Agent Activity Monitor, memory is running out")
    // Before the first look there is nothing to tell.
    #expect(text(nil) == "Agent Activity Monitor")
    #expect(
      MenuBarStatus(machine: nil, overload: nil).symbol == "gauge.with.dots.needle.0percent")
  }

  /// macOS draws the whole icon again for every change, and there is a look every few seconds.
  @Test func `the icon stays the same while it would show the same`() {
    func status(_ percent: Double, _ overload: Overload? = nil) -> MenuBarStatus {
      MenuBarStatus(machine: Words.load(cpu: percent), overload: overload)
    }

    #expect(status(56) == status(79))
    #expect(status(96, Self.busy) == status(99, Self.busy))
    #expect(status(79) != status(81))
    #expect(status(99) != status(99, Self.busy))
    #expect(status(99, Self.busy) != status(99, Self.short))
  }

  // MARK: The list

  static func list(by resource: Resource, cpu: Double = 93) -> LoadList {
    LoadList(
      of: [LoadListTests.group("a", cpu: 1084, gigabytes: 12, disk: 164e6)], by: resource,
      on: LoadListTests.machine(cpu: cpu, held: 58, freed: 39))
  }

  @Test func `a row has a bar, says what that is a part of, and how much it is`() {
    func part(_ resource: Resource, _ amount: Double) -> LoadList.Part {
      Self.list(by: resource).part(of: amount, locale: Self.english)
    }

    #expect(
      part(.cpu, 1084) == .init(length: 0.68, text: "68 % of all cores", amount: "1,084 %"))
    #expect(
      part(.disk, 164e6)
        == .init(length: 0.89, text: "89 % of what this Mac reads and writes", amount: "164 MB/s"))
    #expect(part(.memory, 12 * Double(Self.gigabyte)).text == "21 % of the memory in use")
    #expect(part(.cpu, 4).text == "Less than 1 % of all cores")
  }

  /// There is a look every few seconds, and a row that has changed has to be drawn again.
  @Test func `a row is the same for as long as nobody can see a difference`() {
    func part(_ amount: Double, cpu: Double = 93) -> LoadList.Part {
      Self.list(by: .cpu, cpu: cpu).part(of: amount)
    }

    #expect(part(1071.6) == part(1072.4, cpu: 90))
    #expect(part(1072) != part(1073))
  }

  @Test func `what is taken off, and what is no part of the sum, have no bar`() throws {
    let list = Self.list(by: .memory)
    let parts = try (list.rests + [#require(list.freed)]).map { rest in
      (rest.kind, list.part(of: rest))
    }

    #expect(parts.map(\.0) == [.untraced, .packed, .freed])
    #expect(parts.map { $0.1.length != nil } == [true, false, false])
    #expect(parts[1].1.amount == "−\(Format.memory(10 * Self.gigabyte))")
    #expect(parts[2].1.amount == Format.memory(39 * Self.gigabyte))
  }

  @Test func `a group that is open lists its heaviest processes and counts the rest`() throws {
    func members(_ count: Int32) throws -> GroupMembers {
      let scene = VerdictScene(processes: (1...count).map { GroupProfileTests.example(200 + $0) })
      let group = try GroupProfileTests.group(scene, of: 201)
      let processes = GroupProfileTests.profiler(of: scene).processes(of: group, by: .cpu)
      return LoadList(of: [group], by: .cpu, on: nil).members(processes)
    }

    let few = try members(20)
    let many = try members(34)

    #expect(few.rows.count == 20)
    #expect(few.moreText == nil)
    #expect(many.rows.map(\.id.pid) == Array(201...220))
    #expect(many.moreText == "and 14 more")
  }

  /// The sign alone says that everything is slow, so it has the numbers when that is not so.
  @Test func `the sign of a group that is slow in part says how much of it is`() {
    typealias Slowness = GroupProfile.Slowness

    #expect(Slowness.whole.numbers == nil)
    #expect(Slowness.whole.text == "Slowed down")
    #expect(Slowness.part(3, of: 14).numbers == "3 of 14")
    #expect(Slowness.part(3, of: 14).text == "3 of 14 processes are slowed down")
    #expect(Slowness.part(1, of: 14).text == "1 of 14 processes is slowed down")
  }

  @Test func `a process below its group says what the group says, about itself`() throws {
    let scene = GroupProfileTests.busy(
      GroupProfileTests.tests.with { $0.slowed = [GroupProfileTests.example(201).key] },
      [100: 5, 201: 160])
    let group = try GroupProfileTests.group(scene, of: 201)
    let processes = GroupProfileTests.profiler(of: scene).processes(of: group, by: .cpu)

    let rows = LoadList(of: [group], by: .cpu, on: LoadListTests.machine())
      .members(processes, locale: Self.english).rows

    #expect(rows.map(\.name) == ["vitest", "Claude Code", "vitest", "esbuild"])
    #expect(rows.map(\.isSlowed) == [true, false, false, false])
    #expect(rows[0].part == .init(length: 0.1, text: "10 % of all cores", amount: "160 %"))
    #expect(rows[0].verdict == scene.verdict(of: 201))
  }

  @Test func `memory is freed mostly by a program only when that let go of more than half`() {
    func process(_ pid: Int32, _ name: String, resident: UInt64, held: UInt64) -> ProcessRecord {
      .make(
        pid, path: "/opt/bin/\(name)", rss: resident * Self.gigabyte,
        footprint: held * Self.gigabyte)
    }
    let profiles = VerdictScene(processes: [
      process(1, "one", resident: 3, held: 1), process(2, "two", resident: 9, held: 1),
      process(3, "two", resident: 9, held: 1),
      // Compressed memory is held and not resident.
      process(4, "three", resident: 1, held: 60),
    ]).profiler.profiles()
    func program(of freed: UInt64?) -> String? {
      Words.load(freed: freed.map { $0 * Self.gigabyte }).memory.mostlyFreed(by: profiles)
    }

    #expect(program(of: 30) == "two")
    #expect(program(of: 32) == nil)
    #expect(program(of: nil) == nil)
  }

  /// More of it is resident than it holds. macOS counts twice what both the machine and the program
  /// around it have written, and what the guest has may be shared with it.
  @Test(arguments: [
    (BelongingTests.machine.executablePath, UInt64(16)),
    (ProposalOfMachineTests.engines[0], UInt64(1)),
  ])
  func `a virtual machine is never the one that let go of memory`(path: String, held: UInt64) {
    let machine = ProcessRecord.make(
      1, path: path, rss: 24 * Self.gigabyte, footprint: held * Self.gigabyte)
    let editor = ProcessRecord.make(
      2, path: "/opt/bin/editor", rss: 7 * Self.gigabyte, footprint: Self.gigabyte)
    func program(of freed: UInt64) -> String? {
      Words.load(freed: freed * Self.gigabyte).memory.mostlyFreed(
        by: VerdictScene(processes: [machine, editor]).profiler.profiles())
    }

    #expect(program(of: 15) == nil)
    #expect(program(of: 11) == "editor")
  }

  // MARK: Cleanup

  static func finding(_ megabytes: UInt64) -> StaleFinding {
    StaleFinding(
      kind: .idleHelper, reason: .serverIdle(since: epoch), title: "x", project: nil, session: nil,
      processes: [], memoryBytes: megabytes << 20)
  }

  @Test func `what can go is counted, with the memory it holds`() {
    #expect(
      Format.canGo([Self.finding(100), Self.finding(300)])
        == "2 things can go · \(Format.memory(400 << 20))")
    #expect(Format.canGo([Self.finding(100)]) == "1 thing can go · \(Format.memory(100 << 20))")
    #expect(Format.canGo([]) == "Nothing can go right now")
  }

  @Test func `what the last days came to is memory that was cleaned up, and not freed`() {
    let total = CleanupTotal(cleanups: 3, heldBytes: 14 * Self.gigabyte)

    #expect(total.lastDaysText == "Last 7 days: \(Format.memory(14 * Self.gigabyte)) cleaned up")
    #expect(
      CleanupTotal(cleanups: 0, heldBytes: 0).lastDaysText
        == "Nothing cleaned up in the last 7 days")
  }

  static func record(
    _ cause: CleanupRecord.Cause, things: Int, ended: Int = 4, at date: Date = epoch
  ) -> CleanupRecord {
    CleanupRecord(
      id: "x", at: date, cause: cause, things: things, programs: [],
      outcome: .init(ended: ended, endedByForce: 1, survived: 0, refused: 0),
      heldBytes: 412 << 20, usedBefore: nil, usedAfter: nil)
  }

  @Test func `the last Cleanup says when it was, what has gone and what that held`() throws {
    let now = try MomentWordingTests.moment(28, 12, 13)
    func text(_ cause: CleanupRecord.Cause, _ things: Int, day: Int = 28) throws -> String {
      Self.record(cause, things: things, at: try MomentWordingTests.moment(day, 12, 8, 12)).text(
        now: now, calendar: MomentWordingTests.calendar(), locale: MomentWordingTests.british)
    }
    let held = Format.memory(412 << 20)

    #expect(
      try text(.rule(.leftovers), 3) == "Cleaned up today at 8:12: 3 leftovers, \(held)")
    #expect(try text(.person, 5, day: 27) == "Cleaned up yesterday at 8:12: 5 things, \(held)")
  }

  @Test(arguments: [
    (CleanupRecord.Cause.rule(.leftovers), 1, "1 leftover"),
    (.rule(.idleDevServers), 1, "1 dev server"), (.rule(.idleDevServers), 2, "2 dev servers"),
    (.person, 1, "1 thing"), (.request("1a2b3c4d"), 2, "2 things"),
    // Something of each of them still runs, so none is gone.
    (.person, 0, "5 processes"), (.rule(.leftovers), 0, "5 processes"),
  ])
  func `what has gone is called by whoever has decided it`(
    cause: CleanupRecord.Cause, things: Int, text: String
  ) {
    #expect(Self.record(cause, things: things).thingsText == text)
  }

  @Test func `requests that wait are counted`() {
    #expect(Format.waitingRequests(1) == "1 Cleanup request waits for you")
    #expect(Format.waitingRequests(2) == "2 Cleanup requests wait for you")
  }
}
