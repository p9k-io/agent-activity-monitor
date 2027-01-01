import AAMCore
import Foundation
import Testing

/// When the Mac as a whole cannot keep up, and what is to blame.
struct OverloadDetectorTests {
  /// A made-up Mac somebody looks at again and again, from the epoch on.
  private struct Scene {
    var detector = OverloadDetector()
    var now = epoch

    init(pressure: MemoryPressure = .normal) {
      // What was before the first look nobody knows, so it counts for nothing.
      _ = look(after: 0, cpu: 100, pressure: pressure)
    }

    /// - Parameters:
    ///   - seconds: How long after the look before, awake.
    ///   - asleep: How long the Mac slept in between.
    @discardableResult
    mutating func look(
      after seconds: Double = 10, asleep: Double = 0, cpu: Double,
      pressure: MemoryPressure = .normal, programs: [ProgramShare] = []
    ) -> OverloadDetector.Change? {
      now += seconds + asleep
      return detector.update(
        MachineLoad(
          takenAt: now, startedAt: epoch, awake: .seconds(seconds), cores: 4, cpuPercent: cpu,
          memory: MachineMemory(
            physical: 16, used: 8, swapUsed: 0, freed: nil, pressure: pressure),
          readPerSecond: 0, writtenPerSecond: 0),
        programs: programs)
    }

    /// Looks every ten seconds until something changes. Returns after how many seconds that was.
    mutating func secondsToChange(
      cpu: Double, pressure: MemoryPressure = .normal, within limit: Int = 300
    ) -> Int? {
      let start = now
      for _ in 0..<limit / 10 where look(cpu: cpu, pressure: pressure) != nil {
        return Int(now.timeIntervalSince(start))
      }
      return nil
    }
  }

  static func share(_ name: String, cpu: Double = 0, megabytes: UInt64 = 0) -> ProgramShare {
    ProgramShare(
      program: Program(name: name, recordedName: name), usage: ProcessUsage(ownPercent: cpu),
      memoryBytes: megabytes << 20)
  }

  // MARK: CPU

  @Test func `a CPU that is almost full for a minute is an overload`() throws {
    var scene = Scene()

    for _ in 0..<5 { #expect(scene.look(cpu: 97) == nil) }
    let change = scene.look(cpu: 97)

    let overload = try #require(scene.detector.current)
    #expect(change == .began(overload))
    #expect(overload.causes == [.cpu])
    // It has been going on for the whole minute.
    #expect(overload.beganAt == epoch)
    #expect(overload.endedAt == nil)
  }

  @Test(arguments: [(90, 60), (89, nil)] as [(Double, Int?)])
  func `it takes nine tenths of all cores`(cpu: Double, seconds: Int?) {
    var scene = Scene()

    #expect(scene.secondsToChange(cpu: cpu) == seconds)
  }

  @Test func `load that comes in waves is one overload`() {
    var scene = Scene()
    var changes: [Int] = []

    // Tests fill the CPU for fifty seconds, and for ten it drops.
    for look in 1...36 where scene.look(cpu: look % 6 == 0 ? 79 : 100) != nil {
      changes.append(look * 10)
    }

    #expect(changes == [60])
    #expect(scene.detector.current != nil)
  }

  @Test func `an overload outlives a short drop and ends when the minute was calm enough`() throws {
    var scene = Scene()
    #expect(scene.secondsToChange(cpu: 100) == 60)
    let began = try #require(scene.detector.current)

    // Ten seconds of nothing leave an average of 83 %.
    #expect(scene.look(cpu: 0) == nil)
    #expect(scene.look(cpu: 100) == nil)
    // Twenty seconds of nothing in one minute leave 67 %.
    let change = scene.look(cpu: 0)

    guard case .ended(let ended) = change else {
      Issue.record("The overload still goes on.")
      return
    }
    #expect(ended.beganAt == began.beganAt)
    #expect(ended.endedAt == scene.now)
    #expect(scene.detector.current == nil)
  }

  @Test func `an overload goes on while the CPU is between busy and calm`() {
    var scene = Scene()
    _ = scene.secondsToChange(cpu: 100)

    #expect(scene.secondsToChange(cpu: 75) == nil)
    #expect(scene.detector.current != nil)
    #expect(scene.secondsToChange(cpu: 74) == 10)
  }

  @Test func `a long look weighs more than a short one`() {
    var scene = Scene()

    // Half a minute at 82 % in ten looks, and half a minute at 100 % in three.
    for _ in 0..<10 { #expect(scene.look(after: 3, cpu: 82) == nil) }
    for _ in 0..<2 { #expect(scene.look(after: 10, cpu: 100) == nil) }

    // That makes 91 % on average. By the number of looks it would be 86 %.
    #expect(scene.look(after: 10, cpu: 100) != nil)
  }

  @Test func `only the last minute counts, even when it begins in the middle of a look`() {
    var scene = Scene()

    #expect(scene.look(after: 25, cpu: 40) == nil)
    #expect(scene.look(after: 25, cpu: 100) == nil)

    // Ten seconds of the first look are in the minute, which makes 90 %.
    #expect(scene.look(after: 25, cpu: 100) != nil)
    #expect(scene.detector.current?.beganAt == epoch.addingTimeInterval(15))
  }

  // MARK: Gaps

  @Test func `the time asleep does not count`() {
    var scene = Scene()
    for _ in 0..<3 { scene.look(cpu: 100) }

    // Two minutes from one look to the next are not a gap yet.
    #expect(scene.look(after: 10, asleep: 110, cpu: 100) == nil)
    #expect(scene.look(cpu: 100) == nil)

    // By the clock almost three minutes have passed, but only one of them awake.
    #expect(scene.look(cpu: 100) != nil)
    #expect(scene.detector.current?.beganAt == epoch)
  }

  @Test(
    arguments: [
      (awake: 5, asleep: 8 * 3600), (awake: 121, asleep: 0),
      // The clock was set back by an hour meanwhile.
      (awake: 121, asleep: -3600),
    ] as [(Double, Double)])
  func `after a gap the minute starts over`(awake: Double, asleep: Double) {
    var scene = Scene()
    for _ in 0..<5 { scene.look(cpu: 100) }

    #expect(scene.look(after: awake, asleep: asleep, cpu: 100) == nil)

    let start = scene.now
    #expect(scene.secondsToChange(cpu: 100) == 60)
    #expect(scene.detector.current?.beganAt == start)
  }

  @Test func `an overload ends with the last look before a gap`() throws {
    var scene = Scene()
    _ = scene.secondsToChange(cpu: 100)
    let evening = scene.now
    var expected = try #require(scene.detector.current)

    let change = scene.look(after: 5, asleep: 8 * 3600, cpu: 100, pressure: .critical)

    expected.endedAt = evening
    #expect(change == .ended(expected))
    #expect(scene.detector.current == nil)
    // What the morning brings is a new one.
    let morning = scene.now
    #expect(scene.look(cpu: 5, pressure: .critical) != nil)
    #expect(scene.detector.current?.beganAt == morning)
  }

  // MARK: Memory

  @Test func `memory that is short for a minute is an overload`() throws {
    var scene = Scene()
    scene.look(cpu: 5, pressure: .warning)
    let start = scene.now

    for _ in 0..<5 { #expect(scene.look(cpu: 5, pressure: .warning) == nil) }
    #expect(scene.look(cpu: 5, pressure: .warning) != nil)

    #expect(scene.detector.current?.causes == [.memory])
    #expect(scene.detector.current?.beganAt == start)
  }

  @Test func `memory that is short now and then is no overload`() {
    var scene = Scene()

    for look in 1...60 {
      #expect(scene.look(cpu: 5, pressure: look % 6 == 0 ? .normal : .warning) == nil)
    }
    // From the first look at which it is short it has to stay so for a minute.
    #expect(scene.secondsToChange(cpu: 5, pressure: .warning) == 70)
  }

  @Test func `memory that has run out is an overload at once`() {
    var scene = Scene()

    #expect(scene.look(cpu: 5, pressure: .critical) != nil)
    #expect(scene.detector.current?.causes == [.memory])

    var fromTheStart = Scene(pressure: .critical)
    #expect(fromTheStart.detector.current?.causes == [.memory])
    #expect(fromTheStart.look(cpu: 5, pressure: .critical) == nil)
  }

  @Test func `an overload lasts until there has been enough memory for a minute`() {
    var scene = Scene()
    scene.look(cpu: 5, pressure: .critical)

    for _ in 0..<5 { #expect(scene.look(cpu: 5) == nil) }
    // One look at which memory was short, and the minute starts over.
    #expect(scene.look(cpu: 5, pressure: .warning) == nil)

    #expect(scene.secondsToChange(cpu: 5) == 70)
    #expect(scene.detector.current == nil)
  }

  // MARK: Causes

  @Test func `an overload names what makes it last, and first what came first`() {
    var scene = Scene()
    _ = scene.secondsToChange(cpu: 100)
    #expect(scene.detector.current?.firstCause == .cpu)

    scene.look(cpu: 100, pressure: .critical)
    #expect(scene.detector.current?.causes == [.cpu, .memory])
    #expect(scene.detector.current?.firstCause == .cpu)

    // The tests are done, but they have left the memory full.
    for _ in 0..<6 { #expect(scene.look(cpu: 5, pressure: .critical) == nil) }
    #expect(scene.detector.current?.causes == [.memory])
    #expect(scene.detector.current?.firstCause == .memory)

    // The CPU fills up again. By now memory has been short for longer.
    for _ in 0..<6 { #expect(scene.look(cpu: 100, pressure: .critical) == nil) }
    #expect(scene.detector.current?.causes == [.cpu, .memory])
    #expect(scene.detector.current?.firstCause == .memory)
    #expect(scene.detector.current?.beganAt == epoch)
  }

  @Test func `of two causes found at the same look the one that began earlier is the first`() {
    var scene = Scene()
    scene.look(cpu: 5, pressure: .warning)
    let start = scene.now
    // A look that is longer than the minute, so both are known after it.
    #expect(scene.look(after: 70, cpu: 100, pressure: .warning) != nil)

    #expect(scene.detector.current?.causes == [.cpu, .memory])
    #expect(scene.detector.current?.firstCause == .memory)
    #expect(scene.detector.current?.beganAt == start)
  }

  @Test func `when only the memory keeps an overload going, that is its cause`() {
    var scene = Scene()
    _ = scene.secondsToChange(cpu: 100)

    // The CPU is calm after two looks, but memory was short a moment ago.
    #expect(scene.look(cpu: 0, pressure: .warning) == nil)
    #expect(scene.detector.current?.causes == [.cpu])
    #expect(scene.look(cpu: 0) == nil)

    #expect(scene.detector.current?.causes == [.memory])
    #expect(scene.secondsToChange(cpu: 0) == 60)
  }

  // MARK: Programs

  @Test func `the heaviest programs are the ones of the whole minute`() {
    var scene = Scene()
    let small = [Self.share("Spotlight", cpu: 120), Self.share("train.py", cpu: 60)]
    for _ in 0..<5 {
      scene.look(cpu: 100, programs: small + [Self.share("vitest", cpu: 1_200)])
    }

    // The tests are over, and what they used last is found at the program that ran them.
    scene.look(cpu: 100, programs: small + [Self.share("shell", cpu: 180)])

    let heaviest = scene.detector.current?.heaviest
    #expect(heaviest?.map(\.program.name) == ["vitest", "Spotlight", "train.py"])
    #expect(heaviest?.map { $0.usage.cpuPercent.rounded() } == [1_000, 120, 60])
  }

  @Test func `memory goes by what programs hold now`() {
    var scene = Scene()
    let browser = Self.share("Example Browser", cpu: 300, megabytes: 8_000)
    for _ in 0..<5 {
      scene.look(cpu: 5, programs: [browser, Self.share("Example Editor", megabytes: 9_000)])
    }

    // The editor was closed, and a script has read a large file within a few seconds.
    scene.look(
      cpu: 5, pressure: .critical, programs: [browser, Self.share("train.py", megabytes: 20_000)])

    let heaviest = scene.detector.current?.heaviest
    #expect(heaviest?.map(\.program.name) == ["train.py", "Example Browser"])
    #expect(heaviest?.map(\.memoryBytes) == [20_000 << 20, 8_000 << 20])
  }

  @Test func `the heaviest programs change while an overload lasts`() {
    var scene = Scene()
    for _ in 0..<6 { scene.look(cpu: 100, programs: [Self.share("vitest", cpu: 380)]) }
    #expect(scene.detector.current?.heaviest.map(\.program.name) == ["vitest"])

    for _ in 0..<6 { scene.look(cpu: 100, programs: [Self.share("cargo", cpu: 390)]) }
    #expect(scene.detector.current?.heaviest.map(\.program.name) == ["cargo"])
  }

  @Test func `programs that take the same are named in a fixed order`() {
    var scene = Scene()
    let programs = ["d", "b", "a", "c"].map { Self.share($0, cpu: 95) }

    for _ in 0..<6 { scene.look(cpu: 100, programs: programs) }

    #expect(scene.detector.current?.heaviest.map(\.program.name) == ["a", "b", "c"])
  }
}
