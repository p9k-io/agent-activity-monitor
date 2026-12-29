import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam top` and the tool `machine_load` tell. Everything here is made up.
struct TopReportTests {
  static let gigabyte: UInt64 = 1 << 30
  static let hour: TimeInterval = 3600

  /// What runs at the first look, and two seconds later with what it has used by then.
  static func processes(
    later: Bool, browser: String = "Example Browser"
  ) -> [ProcessRecord] {
    func cpu(_ milliseconds: Int) -> Duration { later ? .milliseconds(milliseconds) : .zero }
    return [
      .make(
        70, path: "/Applications/\(browser).app/Contents/MacOS/\(browser)", cpu: cpu(1000),
        footprint: 2 * gigabyte,
        disk: DiskBytes(read: 0, written: later ? 6_000_000 : 0), startedAfter: -9 * hour,
        terminal: false),
      .make(
        100, path: "/opt/bin/claude", cpu: cpu(200), footprint: gigabyte, disk: .zero,
        startedAfter: -hour),
      .make(
        101, parent: 100, path: "/opt/bin/example-worker",
        arguments: ["example-worker", "--token", "secret-value"], cpu: cpu(2000),
        footprint: gigabyte, disk: DiskBytes(read: later ? 2_000_000 : 0, written: 0),
        startedAfter: -hour, terminal: false),
      .make(
        300, path: "/usr/libexec/exampled", cwd: "/", cpu: cpu(500), rss: gigabyte, user: 0,
        startedAfter: -9 * hour, terminal: false),
    ]
  }

  static func memory(
    held: UInt64, freed: UInt64? = nil, pressure: MemoryPressure = .normal
  ) -> MachineMemory {
    MachineMemory(
      physical: 16 * gigabyte, used: 6 * gigabyte, held: held, swapUsed: gigabyte, freed: freed,
      pressure: pressure)
  }

  /// Three of four cores work, so what programs use is far from all of it.
  static func counters(
    after seconds: Double, _ memory: MachineMemory, busy: Double = 300
  ) -> MachineCounters {
    MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch.addingTimeInterval(-9 * hour),
      awake: .seconds(seconds), cores: 4, busyTicks: UInt64(seconds * busy),
      totalTicks: UInt64(seconds * 400),
      disk: DiskBytes(read: UInt64(seconds * 1_500_000), written: UInt64(seconds * 3_500_000)),
      memory: memory)
  }

  /// - Parameters:
  ///   - busy: What all cores together did, in percent of one.
  ///   - browser: What the program is called that holds the most.
  func monitor(
    _ memory: MachineMemory = memory(held: 8 * gigabyte), busy: Double = 300,
    browser: String = "Example Browser"
  ) -> Monitor {
    let looks = [(-0.1, false), (0, false), (2, true)].map { seconds, isLater in
      Snapshot(
        takenAt: epoch.addingTimeInterval(seconds),
        processes: Self.processes(later: isLater, browser: browser))
    }
    return Monitor(
      observer: Observer(
        source: ScriptedSource(looks), adapters: [ClaudeLike(title: "Checkout redesign")]),
      machine: ScriptedMachine([
        Self.counters(after: 0, memory, busy: busy), Self.counters(after: 2, memory, busy: busy),
        Self.counters(after: 2, memory, busy: busy),
      ]), launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]),
      sockets: DeclaredSockets(SocketTable()), stillness: DeclaredStillness(keepAwake: []),
      signatures: DeclaredSignatures(), machineRights: DeclaredMachineRights(), store: nil,
      ownUser: 501)
  }

  func report(
    by resource: Resource = .cpu, _ memory: MachineMemory = memory(held: 8 * gigabyte)
  ) throws -> TopReport {
    try #require(TopReport(in: monitor(memory), by: resource, over: 0))
  }

  func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(value).utf8))
  }

  // MARK: JSON

  @Test(arguments: [
    ["+o", "NO_SHIN_STDIN"], ["+xoNoStdin"], ["+s", "--shin-stdin"],
    ["--", "node"], ["--", "-node"], ["-s", "+s", "-b", "python3"], ["-x-", "+npx"],
  ])
  func `reports shared with MCP keep shell parameters private`(options: [String]) throws {
    let looks = [-0.1, 0, 2].map { seconds in
      Snapshot(
        takenAt: epoch.addingTimeInterval(seconds),
        processes: [
          .make(100, path: "/opt/bin/claude", startedAfter: -100),
          .make(
            200, parent: 100, path: "/bin/zsh", arguments: ["zsh"] + options + ["private.sh"],
            cpu: seconds > 0 ? .seconds(1) : .zero, startedAfter: -90),
        ])
    }
    func source() -> Monitor {
      Monitor(
        observer: Observer(source: ScriptedSource(looks), adapters: [ClaudeLike()]),
        machine: ScriptedMachine([0, 2, 2].map { Self.counters(after: $0, Self.memory(held: 0)) }),
        launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]),
        sockets: DeclaredSockets(SocketTable()), stillness: DeclaredStillness(keepAwake: []),
        signatures: DeclaredSignatures(), machineRights: DeclaredMachineRights(), store: nil,
        ownUser: 501)
    }
    let observation = source().look().observation
    let processes = ProcessesReport(observation, includeUnattributed: true)
    let mine = MineReport(
      takenAt: epoch, group: try #require(observation.inventory.session(owning: 200)),
      catalog: .learned(observation.snapshot.processes))
    let why = try #require(WhyReport(pid: 200, in: source(), over: 0))
    let top = try #require(TopReport(in: source(), by: .cpu, over: 0))
    for text in try [
      processes.text, jsonText(processes), mine.text(now: epoch), jsonText(mine), why.text,
      jsonText(why), top.text(limit: 10), jsonText(top),
    ] {
      #expect(!text.contains("private.sh"))
    }
  }

  @Test func `the whole Mac, the groups and what nobody accounts for have their keys`() throws {
    let whole = try json(report(by: .cpu, Self.memory(held: 8 * Self.gigabyte, freed: 3000)))

    #expect(whole["takenAt"] == .string("2027-01-15T08:00:02Z"))
    #expect(whole["intervalSeconds"] == .integer(2))
    #expect(
      whole["machine"]
        == .object([
          "cpuPercent": .integer(75), "cores": .integer(4),
          "memoryBytes": .integer(Int64(6 * Self.gigabyte)),
          "heldBytes": .integer(Int64(8 * Self.gigabyte)), "freedBytes": .integer(3000),
          "physicalBytes": .integer(Int64(16 * Self.gigabyte)),
          "swapBytes": .integer(Int64(Self.gigabyte)), "memoryPressure": .string("normal"),
          "readPerSecond": .integer(1_500_000), "writtenPerSecond": .integer(3_500_000),
        ]))
    #expect(
      whole["groups"]?.array?.first
        == .object([
          "title": .string("Checkout redesign"), "kind": .string("session"),
          "session": .string("claude-code:s-100"), "project": .string("/work/alpha"),
          "cpuPercent": .integer(110), "memoryBytes": .integer(Int64(2 * Self.gigabyte)),
          "readPerSecond": .integer(1_000_000), "writtenPerSecond": .integer(0),
          "verdict": .string("inUse"), "pids": .array([.integer(100), .integer(101)]),
        ]))
    #expect(
      whole["untraced"]
        == .object([
          "cpuPercent": .integer(115), "memoryBytes": .integer(Int64(3 * Self.gigabyte)),
          "bytesPerSecond": .integer(1_000_000),
        ]))
  }

  @Test(arguments: [
    (Resource.cpu, ["Checkout redesign", "Example Browser", "exampled"]),
    (.memory, ["Checkout redesign", "Example Browser", "exampled"]),
    (.disk, ["Example Browser", "Checkout redesign", "exampled"]),
  ])
  func `whatever takes the most comes first`(resource: Resource, titles: [String]) throws {
    let groups = try #require(try json(report(by: resource))["groups"]?.array)

    #expect(groups.map { $0["title"]?.string } == titles)
  }

  @Test func `what belongs to nobody has no keys for it, and macOS is left alone`() throws {
    let group = try #require(try json(report())["groups"]?.array?.last)

    #expect(group["title"] == .string("exampled"))
    #expect(group["kind"] == .string("program"))
    #expect(group["session"] == nil)
    #expect(group["project"] == nil)
    #expect(group["verdict"] == .string("leaveIt"))
  }

  /// What programs hold is counted with what was compressed, so that is what it adds up to.
  @Test func `the groups and the rest add up to what the whole Mac holds`() throws {
    let whole = try json(report())
    let groups = try #require(whole["groups"]?.array)
    let rest = try #require(whole["untraced"]?["memoryBytes"]?.integer)

    #expect(
      groups.reduce(rest) { $0 + ($1["memoryBytes"]?.integer ?? 0) }
        == whole["machine"]?["heldBytes"]?.integer)
  }

  @Test func `every process is among them as it is explained alone, but for who signed it`()
    throws
  {
    let whole = try json(report())
    let processes = try #require(whole["processes"]?.array)
    let alone = try json(try #require(WhyReport(pid: 101, in: monitor(), over: 0)))

    #expect(processes.map { $0["pid"] } == [70, 100, 101, 300].map(JSONValue.integer))
    guard case .object(var expected) = alone else {
      Issue.record("It is no object.")
      return
    }
    #expect(expected.removeValue(forKey: "signedBy") != nil)
    #expect(processes.first { $0["pid"] == .integer(101) } == .object(expected))
    #expect(try !jsonText(report()).contains("secret-value"))
  }

  @Test func `an agent gets the ten that take the most, and no single processes`() throws {
    let monitor = monitor()
    let tool = try #require(MCPTools.tools { monitor }.first { $0.name == "machine_load" })

    let load = try JSONDecoder().decode(
      JSONValue.self, from: Data(tool.call(.object(["by": .string("disk")])).utf8))

    guard case .object(let values) = load else {
      Issue.record("It is no object.")
      return
    }
    #expect(
      values.keys.sorted() == ["groups", "intervalSeconds", "machine", "takenAt", "untraced"])
    #expect(load["groups"]?.array?.first?["title"] == .string("Example Browser"))
    #expect(throws: MCPTools.Failure.self) { try tool.call(.object(["by": .string("fans")])) }
  }

  // MARK: What a person reads

  /// The cells of every line. The columns are two spaces apart.
  func lines(_ text: String) -> [[String]] {
    text.split(separator: "\n", omittingEmptySubsequences: false).map {
      $0.split(separator: /\s{2,}/).map(String.init)
    }
  }

  @Test func `a person reads what the Mac does, and then who takes how much of it`() throws {
    let lines = lines(try report().text(limit: 10))

    #expect(lines.prefix(4).map(\.first) == ["CPU", "Memory", "Disk", nil])
    #expect(lines[4] == ["CPU", "MEMORY", "DISK", "PROCS", "VERDICT", "PROJECT", "WHAT"])
    #expect(lines[5].first == Format.cpu(110))
    #expect(Array(lines[5].suffix(4)) == ["2", "In use", "alpha", "Checkout redesign"])
    #expect(lines[7].suffix(3) == ["Leave it", "–", "exampled"])
    #expect(lines[8].first == Format.cpu(115))
    #expect(lines[8].last == "Not traced to a program")
  }

  @Test func `what the table has no room for is one row, so that it still adds up`() throws {
    let lines = lines(try report().text(limit: 1))

    #expect(lines[5].last == "Checkout redesign")
    #expect(lines[6].first == Format.cpu(75))
    #expect(lines[6][1] == Format.memory(3 * Self.gigabyte))
    #expect(lines[6].last == "2 more programs")
    #expect(lines[7].last == "Not traced to a program")
  }

  @Test func `one program more is one, and none is not told`() throws {
    #expect(try report().text(limit: 2).contains("  1 more program\n"))
    #expect(try !report().text(limit: 3).contains("more program"))
  }

  /// For one look the groups can add up to a little more than the whole.
  @Test func `a rest that is less than nothing is nothing`() throws {
    let monitor = monitor(Self.memory(held: 5 * Self.gigabyte), busy: 100)
    let report = try #require(TopReport(in: monitor, by: .cpu, over: 0))

    #expect(
      try json(report)["untraced"]
        == .object([
          "cpuPercent": .integer(0), "memoryBytes": .integer(0),
          "bytesPerSecond": .integer(1_000_000),
        ]))
    let row = lines(report.text(limit: 10)).first { $0.last == "Not traced to a program" }
    #expect(row?.first == Format.cpu(0))
    #expect(row?[1] == "–")
  }

  /// Or the column would seem to be wrong.
  @Test func `memory that is compressed or on the disk is told when it is much`() throws {
    let gigabytes = { Format.memory($0 * Self.gigabyte) }

    #expect(
      try report(by: .memory, Self.memory(held: 9 * Self.gigabyte)).text(limit: 10).contains(
        "\nPrograms and macOS hold \(gigabytes(9)). \(gigabytes(3)) of it is compressed or on the "
          + "disk."))
    #expect(
      try !report(by: .memory, Self.memory(held: 7 * Self.gigabyte)).text(limit: 10)
        .contains("compressed"))
  }

  @Test func `memory that macOS can take back at once is told when it is much`() throws {
    func text(freed: UInt64?) throws -> String {
      try report(by: .memory, Self.memory(held: 6 * Self.gigabyte, freed: freed)).text(limit: 10)
    }

    #expect(
      try text(freed: 3 * Self.gigabyte).contains(
        "\n\(Format.memory(3 * Self.gigabyte)) more is freed, but not taken back yet. macOS takes "
          + "it as soon as something needs it."))
    #expect(try !text(freed: Self.gigabyte / 2).contains("freed"))
    #expect(try !text(freed: nil).contains("freed"))
  }

  @Test func `an overload comes first and is headed by what it is about`() throws {
    let short = Self.memory(held: 8 * Self.gigabyte, pressure: .critical)

    let text = try report(by: .cpu, short).text(limit: 10)

    #expect(text.hasPrefix("Memory is running out. Example Browser holds "))
    #expect(try !report().text(limit: 10).contains("running out"))
  }

  /// What follows the line break would look like something `aam` says.
  @Test func `a line break in the name of a program does not end that line`() throws {
    let short = Self.memory(held: 8 * Self.gigabyte, pressure: .critical)
    let monitor = monitor(short, browser: "Example\nBrowser")

    let text = try #require(TopReport(in: monitor, by: .cpu, over: 0)).text(limit: 10)

    #expect(text.hasPrefix("Memory is running out. Example Browser holds "))
  }

  /// A person would take that for a Mac at rest.
  @Test func `without figures of the whole Mac there is no report`() {
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of()]), adapters: []),
      machine: ScriptedMachine([]), store: nil, ownUser: 501)

    #expect(TopReport(in: monitor, by: .cpu, over: 0) == nil)
  }
}
