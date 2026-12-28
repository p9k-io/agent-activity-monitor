import AAMCore
import Foundation
import Testing

/// Which programs get a line of their own in a minute, and that all lines together are what the Mac
/// used in it.
struct ProgramHistoryTests {
  static let megabyte = LoadWatcher.megabyte

  func isClose(_ one: Double?, _ other: Double) -> Bool {
    one.map { abs($0 - other) < 0.000_001 } ?? false
  }

  // MARK: Who gets a line

  @Test func `of sixty programs forty get a line, and the rest is told apart from the untraced`()
    throws
  {
    // They use from 1 to 60 % of a core, together 1,830 % of the 2,000 % the Mac uses. Each holds
    // 10 MB and writes 10 kB a second.
    let programs = (1...60).map {
      ProgramShare.taking("program-\($0)", cpu: Double($0), megabytes: 10, written: 0.01)
    }
    var watcher = LoadWatcher(cores: 32)
    for _ in 0..<6 {
      watcher.look(cpu: 2000, megabytes: 1000, written: 0.7, programs: programs)
    }

    let minutes = watcher.history.drain()

    let minute = try #require(minutes.first)
    #expect(minutes.count == 1)
    #expect(
      Set(minute.programs.map(\.program))
        == Set((21...60).map { "program-\($0)" } + ["(other programs)", "(not traced)"]))
    #expect(minute.programs.count == 42)
    #expect(isClose(minute["program-60"]?.cpuSeconds, 36))
    // Programs 1 to 20 used 210 % for a minute, and nobody knows whose the other 170 % were.
    let (others, untraced) = (minute["(other programs)"], minute["(not traced)"])
    #expect(isClose(others?.cpuSeconds, 126))
    #expect(isClose(untraced?.cpuSeconds, 102))
    #expect(others?.peakMemoryBytes == 200 * Self.megabyte)
    #expect(untraced?.peakMemoryBytes == 400 * Self.megabyte)
    #expect(others?.bytesWritten == 12_000_000)
    #expect(untraced?.bytesWritten == 6_000_000)

    #expect(isClose(minute.cpuSeconds, 1200))
    #expect(minute.programs.reduce(0) { $0 + $1.bytesWritten } == 42_000_000)
    #expect(minute.machine.bytesWritten == 42_000_000)
  }

  @Test(arguments: [
    (ProgramShare.taking("tool", cpu: 1), true), (.taking("tool", cpu: 0.9), false),
    (.taking("tool", megabytes: 200), true), (.taking("tool", megabytes: 199), false),
    (.taking("tool", read: 0.5, written: 0.5), true),
    (.taking("tool", read: 0.5, written: 0.4), false),
  ])
  func `a program gets a line for what it used, held, or read and wrote`(
    share: ProgramShare, hasLine: Bool
  ) {
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, megabytes: 1000, read: 10, written: 10, share)

    let minute = watcher.history.drain(includingRunning: true).first

    #expect((minute?["tool"] != nil) == hasLine)
    #expect((minute?["(other programs)"] != nil) == !hasLine)
  }

  @Test func `whoever takes the largest share of anything comes before those that take less`() {
    // Forty-five that use the CPU a little, and two that use it even less.
    let compilers = (10..<55).map { ProgramShare.taking("compiler-\($0)", cpu: 2) }
    var watcher = LoadWatcher()
    watcher.look(
      cpu: 100, megabytes: 10_000, written: 6,
      programs: compilers + [
        .taking("database", cpu: 1, megabytes: 8000), .taking("backup", cpu: 1, written: 5),
      ])

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?["database"]?.peakMemoryBytes == 8000 * Self.megabyte)
    #expect(minute?["backup"]?.bytesWritten == 50_000_000)
    // Those that take the same go by their names, so that it does not change from look to look.
    #expect(minute?["compiler-47"] != nil)
    #expect(minute?["compiler-48"] == nil)
    #expect(isClose(minute?["(other programs)"]?.cpuSeconds, 7 * 0.2))
  }

  // MARK: Names

  @Test func `a program is recorded only by the name that may be stored`() {
    var watcher = LoadWatcher()
    watcher.look(
      cpu: 100, megabytes: 1000,
      .taking("import-customers.py", recorded: "python3", cpu: 10, megabytes: 100),
      .taking("train.py", recorded: "python3", cpu: 20, megabytes: 150),
      .taking("reindex.py", recorded: "python3", cpu: 0.1, megabytes: 1))

    let minute = watcher.history.drain(includingRunning: true).first

    // Scripts that go by the same name are one line, and count for it together.
    #expect(minute?.programs.map(\.program) == ["(not traced)", "python3"])
    #expect(isClose(minute?["python3"]?.cpuSeconds, 3.01))
    #expect(minute?["python3"]?.peakMemoryBytes == 251 * Self.megabyte)
  }

  @Test func `a program that calls itself like one of the two rests is part of the others`() {
    var watcher = LoadWatcher()
    watcher.look(
      cpu: 100, .taking("(not traced)", cpu: 30), .taking("(other programs)", cpu: 20),
      .taking("vite", cpu: 10))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?.programs.map(\.program) == ["(not traced)", "(other programs)", "vite"])
    #expect(minute?.programs.map { ($0.cpuSeconds * 10).rounded() } == [40, 50, 10])
  }

  // MARK: It adds up

  @Test func `programs that are over for one look do not leave the minute with too much`() {
    // A parent gets the CPU time of a child when the child has finished, all of it at once.
    var watcher = LoadWatcher()
    watcher.look(cpu: 300, read: 2, .taking("make", cpu: 100, read: 1))
    watcher.look(cpu: 300, read: 2, .taking("make", cpu: 400, read: 5))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(isClose(minute?["make"]?.cpuSeconds, 50))
    #expect(isClose(minute?["(not traced)"]?.cpuSeconds, 10))
    #expect(minute?["make"]?.bytesRead == 40_000_000)
    #expect(minute?["(not traced)"] != nil)
    #expect(minute?["(not traced)"]?.bytesRead == 0)
  }

  @Test func `nobody uses more than there was, though the programs add up to more`() {
    var watcher = LoadWatcher()
    watcher.look(
      cpu: 200, read: 2, written: 1, .taking("make", cpu: 180, read: 3),
      .taking("vite", cpu: 60, read: 1, written: 1))

    let minute = watcher.history.drain(includingRunning: true).first

    // What the Mac used is divided three to one, as the programs would have it.
    #expect(minute?.programs.map(\.program) == ["make", "vite"])
    #expect(isClose(minute?["make"]?.cpuSeconds, 15))
    #expect(isClose(minute?["vite"]?.cpuSeconds, 5))
    #expect(minute?.programs.map(\.bytesRead) == [15_000_000, 5_000_000])
    #expect(minute?.programs.map(\.bytesWritten) == [0, 10_000_000])
  }

  @Test func `what is only left over because numbers are rounded gets no line`() {
    // For the computer 0.1 and 0.7 are a tiny bit less than 0.8.
    var watcher = LoadWatcher()
    watcher.look(after: 1, cpu: 80, .taking("git", cpu: 10), .taking("vite", cpu: 70))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?.programs.map(\.program) == ["git", "vite"])
  }

  @Test func `parts of a byte are not lost`() {
    // Each writes 100.5 bytes, and the Mac 600.4.
    let programs = (1...5).map {
      ProgramShare.taking("log-\($0)", cpu: 5, written: 10.05 / 1_000_000)
    }
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, written: 60.04 / 1_000_000, programs: programs)

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?.machine.bytesWritten == 600)
    #expect(minute?.programs.reduce(0) { $0 + $1.bytesWritten } == 600)
    #expect(minute?["log-1"].map { (100...101).contains($0.bytesWritten) } == true)
  }

  @Test(arguments: [1e9, 1e13, 1e300])
  func `a counter that jumps by more than there is does no harm`(megabytesPerSecond: Double) {
    // The app watches all the time, and must not end because of a drive that counts wrong.
    let programs = (1...9).map {
      ProgramShare.taking("log-\($0)", cpu: 5, written: megabytesPerSecond / Double($0))
    }
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, written: megabytesPerSecond, programs: programs)

    let minute = watcher.history.drain(includingRunning: true).first

    #expect((minute?.machine.bytesWritten ?? 0) > 1_000_000_000_000)
    #expect(minute?.programs.reduce(0) { $0 + $1.bytesWritten } == minute?.machine.bytesWritten)
  }

  @Test func `memory is what a program held at the look that found the most`() {
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, megabytes: 1500, .taking("tests", cpu: 50, megabytes: 700))
    watcher.look(cpu: 100, megabytes: 1500, .taking("tests", cpu: 50, megabytes: 900))
    watcher.look(cpu: 100, megabytes: 1000, .taking("tests", cpu: 50, megabytes: 300))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?["tests"]?.peakMemoryBytes == 900 * Self.megabyte)
    // 800, 600 and 700 MB were not its own.
    #expect(minute?["(not traced)"]?.peakMemoryBytes == 800 * Self.megabyte)
  }

  @Test func `programs that hold more than the Mac tells leave no memory untraced`() {
    // What two processes share is counted at both of them.
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, megabytes: 800, .taking("database", cpu: 50, megabytes: 900))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?["(not traced)"]?.peakMemoryBytes == 0)
    #expect(minute?["database"]?.peakMemoryBytes == 900 * Self.megabyte)
  }

  @Test func `small programs that take turns did not hold their memory together`() {
    var watcher = LoadWatcher()
    watcher.look(cpu: 100, .taking("clang", megabytes: 150), .taking("git", megabytes: 10))
    watcher.look(cpu: 100, .taking("ld", megabytes: 120), .taking("git", megabytes: 10))

    let minute = watcher.history.drain(includingRunning: true).first

    #expect(minute?["(other programs)"]?.peakMemoryBytes == 160 * Self.megabyte)
  }

  @Test func `what nobody runs for is untraced, and a Mac that does nothing has no lines`() {
    var watcher = LoadWatcher()
    watcher.look(after: 60, cpu: 40)
    watcher.look(after: 60)

    let minutes = watcher.history.drain()

    #expect(minutes.map { $0.programs.map(\.program) } == [["(not traced)"], []])
    #expect(minutes.map(\.machine.cpuPercent) == [10, 0])
    #expect(minutes.map(\.cpuSeconds) == [24, 0])
  }

  /// Everything at once, against a count that goes second by second.
  @Test(arguments: 1...20 as ClosedRange<UInt64>)
  func `whatever happens, the lines of a minute add up to what the Mac used in it`(seed: UInt64) {
    var random = FixedRandom(seed: seed)
    var watcher = LoadWatcher(after: Double(random.next() % 60), cores: 8)
    var used: [Date: (cpu: Double, read: Double, written: Double)] = [:]
    var found: [Date: LoadMinute] = [:]

    for _ in 0..<150 {
      let programs = (0..<Int.random(in: 0...70, using: &random)).map { number in
        ProgramShare.taking(
          "script-\(number)", recorded: "program-\(number % 50)",
          cpu: .random(in: 0...25, using: &random), megabytes: random.next() % 300,
          read: .random(in: 0...0.2, using: &random), written: .random(in: 0...2, using: &random))
      }
      let seconds = Int.random(in: 1...(random.next() % 10 == 0 ? 200 : 12), using: &random)
      let asleep = random.next() % 20 == 0 ? Double(random.next() % 30_000) : 0
      if random.next() % 15 == 0 {
        watcher.lookInVain(after: Double(seconds), .taking("make", cpu: 100))
        continue
      }
      let (cpu, read, written) = (
        Double.random(in: 0...800, using: &random), Double.random(in: 0...8, using: &random),
        Double.random(in: 0...80, using: &random)
      )
      watcher.look(
        after: Double(seconds), asleep: asleep, cpu: cpu, megabytes: 9000, read: read,
        written: written, programs: programs)
      for second in 1...seconds {
        let moment = watcher.now.timeIntervalSinceReferenceDate - Double(second)
        let minute = Date(timeIntervalSinceReferenceDate: (moment / 60).rounded(.down) * 60)
        used[minute, default: (0, 0, 0)].cpu += cpu / 100
        used[minute]?.read += read * 1_000_000
        used[minute]?.written += written * 1_000_000
      }
      // A minute that is not over comes again, whole, and stands for what was known before.
      for minute in watcher.history.drain(includingRunning: random.next() % 2 == 0) {
        found[minute.start] = minute
      }
    }
    for minute in watcher.history.drain(includingRunning: true) { found[minute.start] = minute }

    #expect(Set(found.keys) == Set(used.keys))
    for (start, minute) in found {
      let mac = used[start] ?? (0, 0, 0)
      #expect(isClose(minute.cpuSeconds, mac.cpu))
      #expect(minute.programs.reduce(0) { $0 + $1.bytesRead } == minute.machine.bytesRead)
      #expect(minute.programs.reduce(0) { $0 + $1.bytesWritten } == minute.machine.bytesWritten)
      #expect(abs(Double(minute.machine.bytesRead) - mac.read) < 1)
      #expect(abs(Double(minute.machine.bytesWritten) - mac.written) < 1)
      #expect(minute.programs.count <= 42)
      #expect(Set(minute.programs.map(\.program)).count == minute.programs.count)
    }
  }
}
