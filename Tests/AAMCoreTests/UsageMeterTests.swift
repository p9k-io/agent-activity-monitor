import AAMCore
import Foundation
import Testing

/// What a meter made of a series of looks.
struct Measured {
  let usages: [Usage?]

  /// Nil when that look measured nothing at all.
  subscript(look: Int, process: ProcessRecord) -> ProcessUsage? {
    usages[look].map { $0[process.key] }
  }

  /// - Parameter isFresh: Whether a process was read at the look with this number.
  static func of(
    _ looks: [Snapshot], cores: Int = 4, isFresh: (Int, ProcessRecord) -> Bool = { _, _ in true }
  ) -> Measured {
    var meter = UsageMeter(cores: cores)
    return Measured(
      usages: looks.enumerated().map { number, snapshot in
        meter.measure(snapshot) { isFresh(number, $0) }
      })
  }
}

/// A look at made-up processes, so many seconds after the first one.
private func look(_ seconds: TimeInterval, _ processes: ProcessRecord...) -> Snapshot {
  Snapshot(takenAt: epoch.addingTimeInterval(seconds), processes: processes)
}

/// Single processes. The worker is an hour old at the first look unless a test says otherwise.
struct UsageMeterTests {
  func worker(
    cpu: Duration = .zero, collected: Duration = .zero, disk: DiskBytes? = nil,
    startedAfter seconds: TimeInterval = -3600
  ) -> ProcessRecord {
    .make(10, cpu: cpu, collected: collected, disk: disk, startedAfter: seconds)
  }

  @Test func `the first look measures nothing`() {
    let measured = Measured.of([look(0, worker(cpu: .seconds(5)))])

    #expect(measured[0, worker()] == nil)
  }

  @Test func `a process used the difference of its totals over the time between looks`() {
    let measured = Measured.of([
      look(0, worker(cpu: .seconds(100), disk: DiskBytes(read: 1_000, written: 5_000))),
      look(10, worker(cpu: .seconds(105), disk: DiskBytes(read: 3_000, written: 45_000))),
    ])

    #expect(
      measured[1, worker()]
        == ProcessUsage(ownPercent: 50, readPerSecond: 200, writtenPerSecond: 4_000))
  }

  @Test func `a process that started since the last look used all it has`() {
    let started = worker(
      cpu: .seconds(2), collected: .seconds(1), disk: DiskBytes(read: 500, written: 10_000),
      startedAfter: 4)

    let measured = Measured.of([look(0), look(10, started)])

    #expect(
      measured[1, started]
        == ProcessUsage(
          ownPercent: 20, collectedPercent: 10, readPerSecond: 50, writtenPerSecond: 1_000))
  }

  @Test func `a process the system lists only a moment after its start is a new one`() {
    let late = worker(cpu: .seconds(3), startedAfter: -0.03)

    let measured = Measured.of([look(0), look(10, late)])

    #expect(measured[1, late]?.ownPercent == 30)
  }

  @Test func `an older process seen for the first time is measured from then on`() {
    func veteran(cpu: Duration) -> ProcessRecord {
      worker(cpu: cpu, collected: .seconds(50), disk: DiskBytes(read: 900, written: 900))
    }

    let measured = Measured.of([
      look(0), look(10, veteran(cpu: .seconds(900))), look(20, veteran(cpu: .seconds(901))),
    ])

    #expect(measured[1, worker()] == ProcessUsage())
    #expect(measured[2, worker()] == ProcessUsage(ownPercent: 10))
  }

  @Test func `eight hours of sleep between two looks dilute nothing`() {
    let night: TimeInterval = 8 * 3600

    let measured = Measured.of([
      Snapshot(takenAt: epoch, processes: [worker(cpu: .seconds(1))], awake: .seconds(500)),
      Snapshot(
        takenAt: epoch.addingTimeInterval(night + 10), processes: [worker(cpu: .seconds(6))],
        awake: .seconds(510)),
    ])

    #expect(measured[1, worker()]?.ownPercent == 50)
  }

  @Test func `a disk count that runs backwards means that nothing was moved`() {
    let measured = Measured.of([
      look(0, worker(disk: DiskBytes(read: 900, written: 900))),
      look(10, worker(disk: DiskBytes(read: 800, written: 1_000))),
    ])

    #expect(measured[1, worker()] == ProcessUsage(writtenPerSecond: 10))
  }

  @Test func `two looks at the same instant measure nothing and spoil nothing`() {
    let measured = Measured.of([
      look(0, worker(cpu: .seconds(1))), look(0, worker(cpu: .seconds(2))),
      look(10, worker(cpu: .seconds(6))),
    ])

    #expect(measured[1, worker()] == ProcessUsage())
    #expect(measured[2, worker()]?.ownPercent == 50)
  }
}

/// A family in which children end. The parent runs 20 under 10, the child 30 under 20, and all
/// of them are an hour old at the first look.
struct FinishedChildrenTests {
  func grandparent(collected seconds: Int64 = 0) -> ProcessRecord {
    .make(10, collected: .seconds(seconds), startedAfter: -3600)
  }

  func parent(cpu: Int64 = 0, collected: Int64 = 0) -> ProcessRecord {
    .make(20, parent: 10, cpu: .seconds(cpu), collected: .seconds(collected), startedAfter: -3600)
  }

  func child(cpu seconds: Int64 = 0, zombie: Bool = false) -> ProcessRecord {
    .make(30, parent: 20, cpu: .seconds(seconds), startedAfter: -3600, zombie: zombie)
  }

  @Test func `what a child used that came and went between two looks is counted at its parent`() {
    let measured = Measured.of([
      look(0, parent(cpu: 7, collected: 40)), look(10, parent(cpu: 8, collected: 43)),
    ])

    #expect(measured[1, parent()] == ProcessUsage(ownPercent: 10, collectedPercent: 30))
    #expect(measured[1, parent()]?.cpuPercent == 40)
  }

  @Test func `a child that ran for an hour makes no spike at its parent when it ends`() {
    let measured = Measured.of([
      look(0, parent(collected: 100), child(cpu: 3600)),
      look(10, parent(collected: 100), child(cpu: 3605)),
      look(20, parent(collected: 3707)),
    ])

    #expect(measured[1, child()] == ProcessUsage(ownPercent: 50))
    #expect(measured[1, parent()] == ProcessUsage())
    // The parent was handed 3607 seconds, and 3605 of them were counted at the child.
    #expect(measured[2, parent()] == ProcessUsage(collectedPercent: 20))
  }

  @Test func `a zombie is counted until it ends, and its parent is not charged for it again`() {
    let brief = ProcessRecord.make(
      31, parent: 20, cpu: .seconds(2), startedAfter: 4, zombie: true)

    let measured = Measured.of([
      look(0, parent(), child(cpu: 100)),
      look(10, parent(), child(cpu: 103, zombie: true), brief),
      look(20, parent(collected: 105)),
    ])

    #expect(measured[1, child()]?.cpuPercent == 30)
    #expect(measured[1, brief]?.cpuPercent == 20)
    #expect(measured[1, parent()]?.cpuPercent == 0)
    #expect(measured[2, parent()]?.cpuPercent == 0)
  }

  @Test func `a zombie that cannot be read used nothing and keeps what was known about it`() {
    let measured = Measured.of([
      look(0, parent(), child(cpu: 100)),
      look(10, parent(), child(zombie: true)),
      look(20, parent(collected: 101)),
    ])

    #expect(measured[1, child()] == ProcessUsage())
    #expect(measured[2, parent()]?.cpuPercent == 10)
  }

  @Test func `a child its parent has yet to collect is taken off once the parent has it`() {
    let measured = Measured.of([
      look(0, parent(), child(cpu: 100)),
      // The child is gone from the list, but what it used has not reached the parent yet.
      look(10, parent()),
      look(20, parent(collected: 103)),
    ])

    #expect((1...2).map { measured[$0, parent()]?.collectedPercent } == [0, 30])
  }

  @Test func `a child somebody else collected is not waited for any longer than that`() {
    let measured = Measured.of([
      look(0, parent(), child(cpu: 100)), look(10, parent()), look(20, parent(collected: 5)),
      look(30, parent(collected: 8)),
    ])

    #expect((1...3).map { measured[$0, parent()]?.collectedPercent } == [0, 0, 30])
  }

  @Test func `a parent that ends before it was seen to collect its child passes the wait on`() {
    let measured = Measured.of([
      look(0, grandparent(), parent(), child(cpu: 100)), look(10, grandparent(), parent()),
      look(20, grandparent(collected: 103)),
    ])

    #expect(measured[2, grandparent()]?.collectedPercent == 30)
  }

  @Test func `a parent that ends with its child leaves only the news to who collects them`() {
    let measured = Measured.of([
      look(0, grandparent(), parent(cpu: 50, collected: 5), child(cpu: 200)),
      // The child ended at 203 seconds and the parent at 51, having collected the child.
      look(10, grandparent(collected: 51 + 5 + 203)),
    ])

    #expect(measured[1, grandparent()] == ProcessUsage(collectedPercent: 40))
  }

  @Test func `what is gone is taken off the nearest ancestor left, through others that are gone`() {
    let grandchild = ProcessRecord.make(40, parent: 30, cpu: .seconds(300), startedAfter: -3600)

    let measured = Measured.of([
      look(0, grandparent(), parent(cpu: 50), child(cpu: 200), grandchild),
      look(10, grandparent(collected: 50 + 201 + 302)),
    ])

    #expect(measured[1, grandparent()]?.collectedPercent == 30)
  }

  @Test func `a process that took over the identifier of a parent does not stand in for it`() {
    let successor = ProcessRecord.make(20, cpu: .seconds(1), startedAfter: 5)

    let measured = Measured.of([
      look(0, grandparent(), parent(cpu: 50), child(cpu: 200)),
      look(10, grandparent(collected: 50 + 202), successor),
    ])

    #expect(measured[1, grandparent()]?.collectedPercent == 20)
    #expect(measured[1, successor]?.cpuPercent == 10)
  }

  @Test func `a parent that never collected its child is charged nothing, not less`() {
    let measured = Measured.of([
      look(0, parent(cpu: 1), child(cpu: 200)), look(10, parent(cpu: 2, collected: 3)),
    ])

    #expect(measured[1, parent()] == ProcessUsage(ownPercent: 10))
  }
}

/// Processes whose figures were not read at every look, as those of other users.
struct CarriedOverFiguresTests {
  func daemon(cpu seconds: Int64 = 0, startedAfter start: TimeInterval = -3600) -> ProcessRecord {
    .make(50, cpu: .seconds(seconds), user: 0, startedAfter: start)
  }

  func parent(collected seconds: Int64 = 0) -> ProcessRecord {
    .make(20, collected: .seconds(seconds), startedAfter: -3600)
  }

  func child(cpu seconds: Int64) -> ProcessRecord {
    .make(30, parent: 20, cpu: .seconds(seconds), startedAfter: -3600)
  }

  func everyOther(_ look: Int, _ process: ProcessRecord) -> Bool {
    look.isMultiple(of: 2)
  }

  @Test func `between two readings a process keeps the use measured last`() {
    let measured = Measured.of(
      [
        look(0, daemon(cpu: 100)), look(10, daemon(cpu: 100)), look(20, daemon(cpu: 110)),
        look(30, daemon(cpu: 110)), look(40, daemon(cpu: 130)),
      ], isFresh: everyOther)

    // Ten seconds over the twenty between two readings, not over the ten since the last look.
    #expect((1...4).map { measured[$0, daemon()]?.ownPercent } == [0, 50, 50, 100])
  }

  @Test func `what was measured more than five minutes ago says nothing about now`() {
    let measured = Measured.of(
      [
        look(0, daemon(cpu: 100)), look(60, daemon(cpu: 130)), look(360, daemon(cpu: 130)),
        look(361, daemon(cpu: 130)), look(420, daemon(cpu: 310)),
      ], isFresh: { look, _ in [0, 1, 4].contains(look) })

    // The last reading is about all the time since the one before.
    #expect((1...4).map { measured[$0, daemon()]?.ownPercent } == [50, 50, 0, 50])
  }

  @Test func `a process that started between two readings is measured from its start on`() {
    let started = daemon(cpu: 4, startedAfter: 5)

    let measured = Measured.of(
      [look(0), look(10, daemon(startedAfter: 5)), look(20, started)], isFresh: everyOther)

    #expect((1...2).map { measured[$0, started]?.ownPercent } == [0, 20])
  }

  @Test func `a process that could not be read once is measured over the whole time after that`() {
    let measured = Measured.of([
      look(0, daemon(cpu: 100)), look(10, daemon()), look(20, daemon(cpu: 110)),
    ])

    #expect((1...2).map { measured[$0, daemon()]?.ownPercent } == [0, 50])
  }

  @Test func `an older process is measured from its first reading on, not from the first look`() {
    let measured = Measured.of(
      [
        look(0), look(10, daemon()), look(20, daemon(cpu: 900)), look(30, daemon(cpu: 900)),
        look(40, daemon(cpu: 910)),
      ], isFresh: everyOther)

    #expect((1...4).map { measured[$0, daemon()]?.ownPercent } == [0, 0, 0, 50])
  }

  @Test func `what was counted for a child between readings is taken off its parent as well`() {
    let measured = Measured.of(
      [
        look(0, parent(), child(cpu: 100)), look(10, parent(), child(cpu: 105)),
        look(20, parent(), child(cpu: 105)), look(30, parent(collected: 111)),
      ], isFresh: { look, process in !(look == 2 && process.pid == 30) })

    #expect(measured[2, child(cpu: 0)]?.ownPercent == 50)
    #expect(measured[3, parent()]?.collectedPercent == 10)
  }

  @Test func `a child that ends while its parent is not read is taken off at the next reading`() {
    let measured = Measured.of(
      [look(0, parent(), child(cpu: 100)), look(10, parent()), look(20, parent(collected: 101))],
      isFresh: everyOther)

    #expect((1...2).map { measured[$0, parent()]?.collectedPercent } == [0, 5])
  }
}

/// Totals of a parent that do not say what they seem to.
struct CollectedTotalTests {
  func parent(collected seconds: Int64 = 0, twice: Bool = false) -> ProcessRecord {
    .make(
      20, collected: .seconds(seconds), startedAfter: -3600, countsChildrenTwice: twice)
  }

  @Test func `a process that replaces its program goes on being measured`() {
    // The system keeps its own totals then, but starts counting its children from zero.
    func script(cpu: Int64, collected: Int64, written: UInt64) -> ProcessRecord {
      .make(
        20, cpu: .seconds(cpu), collected: .seconds(collected),
        disk: DiskBytes(read: 0, written: written), startedAfter: -3600)
    }

    let measured = Measured.of([
      look(0, script(cpu: 10, collected: 50, written: 100)),
      look(10, script(cpu: 12, collected: 3, written: 300)),
      look(20, script(cpu: 13, collected: 5, written: 400)),
    ])

    #expect(measured[1, parent()] == ProcessUsage(ownPercent: 20, writtenPerSecond: 20))
    #expect(
      measured[2, parent()]
        == ProcessUsage(ownPercent: 10, collectedPercent: 20, writtenPerSecond: 10))
  }

  @Test func `the end of another user's process hides what its parent collected at that look`() {
    // A terminal window closes. Nobody can tell how much of what ran in it was counted already,
    // because the process between the window and its shell belongs to the administrator.
    let login = ProcessRecord.make(30, parent: 20, cpu: .seconds(1), user: 0, startedAfter: -3600)
    let shell = ProcessRecord.make(40, parent: 30, cpu: .seconds(60), startedAfter: -3600)

    let measured = Measured.of([
      look(0, parent(), login, shell), look(10, parent(collected: 5000)),
      look(20, parent(collected: 5003)),
    ])

    #expect((1...2).map { measured[$0, parent()]?.collectedPercent } == [0, 30])
  }

  @Test func `a parent the system credits twice for each child is charged once`() {
    let child = ProcessRecord.make(30, parent: 20, cpu: .seconds(2), startedAfter: -3600)
    let started = ProcessRecord.make(
      21, collected: .seconds(4), startedAfter: 14, countsChildrenTwice: true)

    let measured = Measured.of([
      look(0, parent(collected: 10, twice: true), child),
      // The child ended at three seconds, two of which were counted already.
      look(10, parent(collected: 16, twice: true)),
      look(20, parent(collected: 20, twice: true), started),
    ])

    #expect((1...2).map { measured[$0, parent()]?.collectedPercent } == [10, 20])
    #expect(measured[2, started]?.collectedPercent == 20)
  }

  @Test func `finished children never used more than all cores can do`() {
    let started = ProcessRecord.make(21, collected: .seconds(1000), startedAfter: 4)

    let measured = Measured.of(
      [look(0, parent()), look(10, parent(collected: 1000), started)], cores: 4)

    #expect(measured[1, parent()]?.collectedPercent == 400)
    #expect(measured[1, started]?.collectedPercent == 400)
  }
}
