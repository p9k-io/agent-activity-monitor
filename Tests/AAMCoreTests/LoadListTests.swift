import AAMCore
import Foundation
import Testing

/// Which rows the list in Overview has, and how large a part of the Mac each of them is.
struct LoadListTests {
  static let gigabyte: UInt64 = 1 << 30

  /// What a Mac with 16 cores and 128 GB does.
  static func machine(
    cpu: Double = 93, used: UInt64 = 48, held: UInt64? = nil, freed: UInt64? = nil,
    disk: Double = 184e6
  ) -> MachineLoad {
    MachineLoad(
      takenAt: epoch, startedAt: epoch, awake: .seconds(3), cores: 16, cpuPercent: cpu,
      memory: MachineMemory(
        physical: 128 * gigabyte, used: used * gigabyte, held: held.map { $0 * gigabyte },
        swapUsed: 0, freed: freed.map { $0 * gigabyte }, pressure: .normal),
      readPerSecond: 0, writtenPerSecond: disk)
  }

  static func group(
    _ title: String, cpu: Double = 0, gigabytes: UInt64 = 0, disk: Double = 0,
    processes: [ProcessRecord.Key] = []
  ) -> LoadGroup {
    LoadGroup(
      id: "machine:name:\(title)", title: title, kind: .program, project: nil, cpuPercent: cpu,
      memoryBytes: gigabytes * gigabyte, writtenPerSecond: disk, processes: processes)
  }

  /// Many that take a little, as there are on every Mac.
  static func small(_ count: Int, cpu: Double = 0, disk: Double = 0) -> [LoadGroup] {
    (0..<count).map { group("small \($0)", cpu: cpu, disk: disk) }
  }

  // MARK: Rows

  @Test func `the heaviest have a row of their own, and the rows add up to the whole Mac`() throws {
    let heavy = [48.0, 1084, 96, 131, 74].map { Self.group("\($0)", cpu: $0) }
    let list = LoadList(
      of: Self.small(28, cpu: 0.5) + heavy + Self.small(40), by: .cpu, on: Self.machine())

    #expect(list.groups.map(\.cpuPercent) == [1084, 131, 96, 74, 48])
    // Those that take nothing of it are not counted.
    #expect(list.rests.map(\.title) == ["28 more programs", "Not traced to a program"])
    #expect(list.rests.map(\.amount) == [14, 41])
    // 93 % of 16 cores, in percent of one.
    let listed = list.groups.map(\.cpuPercent).reduce(0, +)
    #expect(listed + 14 + 41 == 1488)
    // The bar is about the Mac, and not about what is busy of it.
    #expect(list.share(of: 1084) == 0.6775)
  }

  @Test func `no more than seven have a row, and none that takes less than a hundredth`() {
    let many = LoadList(
      of: (1...9).map { Self.group("\($0)", cpu: 50 + Double($0)) }, by: .cpu, on: Self.machine())
    let few = LoadList(
      of: [Self.group("a", cpu: 16), Self.group("b", cpu: 15.9)], by: .cpu, on: Self.machine())

    #expect(many.groups.map(\.title) == ["9", "8", "7", "6", "5", "4", "3"])
    #expect(many.rests.first?.title == "2 more programs")
    #expect(many.rests.first?.amount == 103)
    #expect(few.groups.map(\.title) == ["a"])
    #expect(few.rests.first?.title == "1 more program")
  }

  /// It takes less from then on, so it would be gone just when a person wants to see what came of
  /// it, and they could not give it its full speed back.
  @Test func `what a person has slowed down keeps its row`() {
    let (first, second) = (ProcessRecord.make(200).key, ProcessRecord.make(201).key)
    let slow = Self.group("slow", cpu: 3, processes: [first, second])
    let list = LoadList(
      of: [slow] + (1...9).map { Self.group("\($0)", cpu: 50 + Double($0)) }, by: .cpu,
      on: Self.machine(), slowed: [second])
    let calm = LoadList(
      of: [slow] + Self.small(3, cpu: 0.5), by: .disk, on: Self.machine(disk: 0), slowed: [first])

    #expect(list.groups.map(\.title) == ["9", "8", "7", "6", "5", "4", "3", "slow"])
    #expect(list.rests.first?.title == "2 more programs")
    #expect(list.rests.first?.amount == 103)
    #expect(calm.groups.map(\.title) == ["slow"])
  }

  @Test func `a shorter list has the same rests`() {
    let list = LoadList(
      of: (1...9).map { Self.group("\($0)", cpu: 50) }, by: .cpu, on: Self.machine(), atMost: 5)

    #expect(list.groups.count == 5)
    #expect(list.rests.first?.title == "4 more programs")
  }

  @Test func `nothing has a row on a Mac that does nothing`() {
    let list = LoadList(
      of: Self.small(90, cpu: 0.2), by: .cpu, on: Self.machine(cpu: 2, disk: 0))
    let disk = LoadList(
      of: [Self.group("a", disk: 60_000)], by: .disk, on: Self.machine(disk: 70_000))

    #expect(list.groups.isEmpty)
    // That is all there is of it. But nobody would call it work, and it reads as nothing.
    #expect(disk.groups.isEmpty)
    #expect(disk.rests.isEmpty)
  }

  @Test func `what reads as nothing has no row`() {
    let list = LoadList(
      of: [Self.group("a", cpu: 1487.6)] + Self.small(3, cpu: 0.01), by: .cpu, on: Self.machine())

    #expect(list.groups.count == 1)
    #expect(list.rests.isEmpty)
  }

  /// A parent gets the CPU time of a child only when that has finished, so for one look the sum can
  /// be too high.
  @Test func `when the programs add up to more, nothing is untraced and no bar is too long`() {
    let groups = [Self.group("a", cpu: 1700, disk: 150e6), Self.group("b", cpu: 300, disk: 50e6)]
    let cpu = LoadList(of: groups, by: .cpu, on: Self.machine())
    let disk = LoadList(of: groups, by: .disk, on: Self.machine())

    #expect(cpu.rests.isEmpty)
    #expect(cpu.share(of: 1700) == 0.85)
    #expect(disk.rests.isEmpty)
    #expect(disk.share(of: 150e6) == 0.75)
  }

  @Test func `of a Mac that does not tell its load the programs are listed all the same`() {
    let list = LoadList(
      of: [Self.group("a", gigabytes: 3), Self.group("b", gigabytes: 1)], by: .memory, on: nil)

    #expect(list.groups.map(\.title) == ["a", "b"])
    #expect(list.share(of: Double(3 * Self.gigabyte)) == 0.75)
    #expect(list.rests.isEmpty)
    #expect(LoadList(of: [], by: .memory, on: nil).share(of: 1) == 0)
  }

  // MARK: Without a group

  /// A backup reads and writes as root, and macOS tells nobody whose traffic that is.
  @Test func `what nobody can tell a program for is told also when no program stands out`() {
    let list = LoadList(
      of: [Self.group("a", disk: 1_200_000)], by: .disk, on: Self.machine(disk: 241.2e6))

    #expect(list.groups.isEmpty)
    #expect(list.rests.map(\.title) == ["1 more program", "Not traced to a program"])
    #expect(list.emptyText == "No program stands out")
    #expect(
      list.untracedText(locale: Locale(identifier: "en_US"))
        == "Not traced to a program · 240 MB/s")
  }

  @Test func `many that take a little are no reason to say that nothing works`() {
    let list = LoadList(
      of: Self.small(90, cpu: 15), by: .cpu, on: Self.machine(cpu: 80))

    #expect(list.groups.isEmpty)
    #expect(list.rests.map(\.title) == ["90 more programs"])
    #expect(list.emptyText == "No program stands out")
    #expect(list.untracedText() == nil)
  }

  @Test func `nothing works hard only when there is no row at all`() {
    let list = LoadList(
      of: [Self.group("a", disk: 60_000)], by: .disk, on: Self.machine(disk: 70_000))

    #expect(list.emptyText == "Nothing is working hard")
    #expect(list.untracedText() == nil)
  }

  @Test(arguments: Resource.allCases)
  func `as soon as one group has a row, nothing stands in the place of the groups`(
    resource: Resource
  ) {
    let heavy = Self.group("a", cpu: 800, gigabytes: 20, disk: 90e6)

    #expect(LoadList(of: [heavy], by: resource, on: Self.machine()).emptyText == nil)
  }

  @Test func `an alert about an overload says it in the same words`() {
    let alert = LoadAlerts.text(for: Overload(firstCause: .cpu, beganAt: epoch, heaviest: []))

    #expect(LoadList(of: [], by: .cpu, on: Self.machine()).emptyText.map { $0 + "." } == alert)
  }

  // MARK: Memory

  @Test func `memory that is compressed or on the disk is taken off, to come to what is used`()
    throws
  {
    let list = LoadList(
      of: [Self.group("a", gigabytes: 30), Self.group("b", gigabytes: 14)], by: .memory,
      on: Self.machine(used: 40, held: 50))

    #expect(
      list.rests.map(\.title) == ["Not traced to a program", "Compressed or on the disk"])
    #expect(list.rests.map(\.amount) == [6, -10].map { $0 * Double(Self.gigabyte) })
    #expect(
      list.rests.map(\.explanation) == [
        "macOS itself and its drivers",
        "macOS compressed it or moved it to the disk, so it takes up little memory or none. "
          + "A program that needs it back is slow for a moment.",
      ])
    // A program is counted as large as it was, so its part is one of what is held.
    #expect(list.share(of: Double(30 * Self.gigabyte)) == 0.6)
  }

  @Test func `memory that is not taken back yet is told below, and is no part of the sum`() throws {
    let explanation =
      "Programs let go of it and macOS takes it as soon as something needs it. "
      + "Until then macOS counts it as used."
    func freed(_ gigabytes: UInt64?, by program: String? = nil) -> LoadList.Rest? {
      LoadList(
        of: [], by: .memory, on: Self.machine(freed: gigabytes), mostlyFreedBy: program
      ).freed
    }

    let row = try #require(freed(39, by: "OpenCode"))
    #expect(row.title == "Freed, but not taken back yet")
    #expect(row.explanation == explanation + " Most of it: OpenCode.")
    #expect(row.amount == Double(39 * Self.gigabyte))
    #expect(freed(39)?.explanation == explanation)
    #expect(freed(1) == nil)
    #expect(freed(nil) == nil)
  }

  @Test func `a little that is compressed or freed is not told`() {
    let little = Self.machine(used: 40, held: 41, freed: 1)

    #expect(little.memory.packed == nil)
    #expect(LoadList(of: [], by: .memory, on: little).rests.map(\.kind) == [.untraced])
  }

  @Test func `only the list of memory has something to say about memory`() {
    let machine = Self.machine(used: 40, held: 50, freed: 39)

    for resource in [Resource.cpu, .disk] {
      let list = LoadList(of: [], by: resource, on: machine)
      #expect(list.freed == nil)
      #expect(list.rests.map(\.kind) == [.untraced])
      #expect(
        list.rests.first?.explanation
          == "Programs that started and ended between two looks, and the system itself")
    }
  }

  // MARK: Numbers

  @Test func `an amount is told in the unit of its resource, with a sign when it is taken off`() {
    let english = Locale(identifier: "en_US")

    #expect(Resource.cpu.rowText(1084.4, locale: english) == "1,084 %")
    #expect(Resource.disk.rowText(164e6, locale: english) == "164 MB/s")
    #expect(
      Resource.memory.rowText(-10 * Double(Self.gigabyte))
        == "−\(Format.memory(10 * Self.gigabyte))")
  }
}
