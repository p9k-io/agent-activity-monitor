import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam why` and the tool `explain_process` tell. Everything here is made up.
struct WhyReportTests {
  static let hour: TimeInterval = 3600
  static let gone = SessionID(harness: .claudeCode, value: "gone")
  static let alpha = Project(root: "/work/alpha")
  static let browser = ProcessRecord.make(
    70, path: "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
    startedAfter: -9 * hour, terminal: false)
  static let daemon = ProcessRecord.make(
    300, path: "/usr/libexec/exampled", cwd: nil, rss: 40_000_000, user: 0,
    startedAfter: -9 * hour, terminal: false)
  /// Left behind by a Session that ended five hours ago, and idle since.
  static let left = ProcessRecord.make(
    101, path: "/opt/bin/example-server",
    arguments: ["example-server", "--token", "secret-value"], rss: 500_000_000,
    footprint: 400_000_000, disk: .zero, startedAfter: -9 * hour, terminal: false)
  /// Belongs to it.
  static let worker = ProcessRecord.make(
    102, parent: 101, path: "/opt/bin/example-worker", footprint: 100_000_000, disk: .zero,
    startedAfter: -9 * hour, terminal: false)

  let scratch: TemporaryDirectory
  let store: Store
  let signatures = DeclaredSignatures()

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appending(path: "aam.sqlite"))
    try store.save(Self.remembered)
  }

  /// What the app has saved a minute ago.
  static let remembered: Memory = {
    var memory = Memory.empty
    memory.sessions[gone] = Memory.PastSession(
      project: alpha, title: "Import job", markers: [:],
      lastSeenAt: epoch.addingTimeInterval(-5 * hour),
      endedAt: epoch.addingTimeInterval(-5 * hour))
    for process in [left, worker] {
      memory.lineage[process.key] = Memory.Lineage(session: gone, project: alpha)
    }
    let earlier = Snapshot(
      takenAt: epoch.addingTimeInterval(-60), processes: [browser, daemon, left, worker])
    memory.activityAsOf = earlier.takenAt
    memory.activityAwake = earlier.awake
    for process in earlier.processes where process.userID == 501 {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: epoch.addingTimeInterval(-3 * hour), isExact: true)
    }
    return memory
  }()

  func monitor(
    sockets: SocketTable = SocketTable(), mayRunMachines programs: Set<String> = [],
    labels: [Int32: String] = [:], _ processes: [ProcessRecord]? = nil
  ) -> Monitor {
    let processes = processes ?? [Self.browser, Self.daemon, Self.left, Self.worker]
    return Monitor(
      observer: Observer(
        source: ScriptedSource([Snapshot(takenAt: epoch, processes: processes)]),
        adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([
        LaunchState(readAt: epoch, person: .init(labelByPID: labels))
      ]), sockets: DeclaredSockets(sockets), stillness: DeclaredStillness(keepAwake: []),
      signatures: signatures, machineRights: DeclaredMachineRights(programs), store: store,
      ownUser: 501)
  }

  func report(on pid: Int32, _ monitor: Monitor) throws -> WhyReport {
    try #require(WhyReport(pid: pid, in: monitor, over: 0))
  }

  func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(value).utf8))
  }

  @Test func `everything there is to say about a process has its key`() throws {
    let sockets = SocketTable(
      listeners: [Listener(pid: 101, port: 3000, reach: .network)],
      connections: [
        Connection(pid: 70, localPort: 50_000, remotePort: 3000, peerIsThisMac: true),
        Connection(pid: 101, localPort: 3000, remotePort: 50_000, peerIsThisMac: true),
        Connection(pid: 101, localPort: 50_001, remotePort: 443, peerIsThisMac: false),
      ])

    let row = try json(report(on: 101, monitor(sockets: sockets)))

    #expect(
      row
        == .object([
          "pid": .integer(101), "parentPID": .integer(1),
          "startedAt": .string("2027-01-14T23:00:00Z"),
          "executablePath": .string("/opt/bin/example-server"),
          "name": .string("example-server"),
          "belongsTo": .object(["kind": .string("project"), "name": .string("alpha")]),
          "startedBy": .array([]), "cpuPercent": .integer(0),
          "finishedChildrenCpuPercent": .integer(0), "memoryBytes": .integer(400_000_000),
          "residentBytes": .integer(500_000_000), "readPerSecond": .integer(0),
          "writtenPerSecond": .integer(0), "activity": .string("idle"),
          "idleSince": .string("2027-01-15T05:00:00Z"), "idleSinceIsExact": .bool(true),
          "ports": .array([
            .object([
              "port": .integer(3000), "reach": .string("network"), "clients": .integer(1),
            ])
          ]),
          "connectedTo": .object([
            "processes": .array([
              .object(["pid": .integer(70), "name": .string("Example Browser")])
            ]), "outsideThisMac": .integer(1), "unknown": .integer(0),
          ]), "verdict": .string("yourCall"),
          "reason": .string(
            "Its Session ended 5h 0m ago, but Example Browser is connected to it."),
          "signedBy": .object(["kind": .string("localOnly")]), "isSlowed": .bool(false),
          "isKept": .bool(false), "oddities": .array([]), "commands": .array([]),
        ]))
  }

  @Test func `a person reads the Verdict first, then what it is and the facts`() throws {
    let text = try report(on: 101, monitor()).text

    let paragraphs = text.split(separator: "\n\n").map {
      $0.split(separator: "\n").map(String.init)
    }
    #expect(paragraphs.first == ["example-server (101)", "Can go. Its Session ended 5h 0m ago."])
    #expect(paragraphs.count == 2)
    let facts = paragraphs.last?.map { $0.split(separator: /\s{2,}/).map(String.init) }
    #expect(facts?.first == ["What it is", "Nothing is known about this program."])
    #expect(facts?.dropFirst().first == ["Belongs to", "Project alpha"])
    #expect(facts?.contains(["Idle", "3h 0m"]) == true)
    #expect(facts?.contains(["File", "/opt/bin/example-server"]) == true)
  }

  /// What it means stands right below, and what is odd comes after everything else.
  @Test func `memory that has grown and what is odd are explained`() throws {
    let path = "/Users/me/Library/Example/sync"
    let grown = ProcessRecord.make(
      200, path: path, footprint: 9 << 30, disk: .zero, startedAfter: -9 * Self.hour,
      terminal: false)
    var memory = Memory.empty
    memory.activity[grown.key] = Memory.Activity(
      lastBusyAt: epoch.addingTimeInterval(-60), isExact: true,
      settled: Memory.Settled(bytes: 2 << 30, at: epoch.addingTimeInterval(-5 * Self.hour)))
    let earlier = Snapshot(takenAt: epoch.addingTimeInterval(-60), processes: [grown])
    memory.activityAsOf = earlier.takenAt
    memory.activityAwake = earlier.awake
    try store.save(memory)
    let broken = CodeSignature(
      signer: .invalid(status: -67061), identifier: nil,
      file: FileStamp(size: 1, modifiedSeconds: 0, modifiedNanoseconds: 0))
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of(grown)]), adapters: []),
      signatures: DeclaredSignatures([path: broken]), store: store, ownUser: 501)

    let lines = try report(on: 200, monitor).text.split(separator: "\n").map(String.init)

    let note = "A program that keeps growing may have a leak. Restarting it frees the memory."
    let place = try #require(lines.firstIndex { $0.hasPrefix("Memory") })
    #expect(lines[place].contains("up from 2 GB 5h 0m ago"))
    #expect(lines[place + 1].trimmingCharacters(in: .whitespaces) == note)
    #expect(lines[place + 2].hasPrefix("Disk"))
    #expect(
      lines.last?.split(separator: /\s{2,}/).map(String.init) == [
        "Worth a look", "Its signature is broken: the file was changed after it was signed.",
      ])
  }

  /// The inspector of the app says it in the same words. Whoever reads the JSON gets whole paths.
  @Test func `a path in the home folder of the person is short, but not in the JSON`() throws {
    let process = ProcessRecord.make(
      200, path: "/Users/me/bin/sync", cwd: "/Users/me/code/storefront", terminal: false)
    let report = try #require(
      WhyReport(pid: 200, in: monitor([process]), over: 0, home: "/Users/me"))

    let lines = report.text.split(separator: "\n").map {
      $0.split(separator: /\s{2,}/).map(String.init)
    }

    #expect(lines.contains(["File", "~/bin/sync"]))
    #expect(lines.contains(["Working directory", "~/code/storefront"]))
    #expect(try json(report)["executablePath"] == .string("/Users/me/bin/sync"))
  }

  /// Whether something in it is in use, nobody can tell from outside.
  @Test func `something Stale that may run a virtual machine is up to a person`() throws {
    let row = try json(
      report(on: 101, monitor(mayRunMachines: ["/opt/bin/example-worker"])))

    #expect(try json(report(on: 101, monitor()))["verdict"] == .string("canGo"))
    #expect(row["verdict"] == .string("yourCall"))
    #expect(
      row["reason"]
        == .string(
          "Its Session ended 5h 0m ago, but a virtual machine may run in it, and nobody can tell "
            + "whether something uses that."))
  }

  @Test func `a process of somebody else is left alone, and nothing is made up about it`() throws {
    let row = try json(report(on: 300, monitor()))

    #expect(row["verdict"] == .string("leaveIt"))
    #expect(row["belongsTo"] == .object(["kind": .string("macOS"), "name": .string("macOS")]))
    #expect(row["activity"] == .string("notWatched"))
    #expect(row["memoryBytes"] == .integer(40_000_000))
    for key in [
      "ports", "connectedTo", "idleSince", "idleSinceIsExact", "readPerSecond", "writtenPerSecond",
    ] {
      #expect(row[key] == nil, "\(key)")
    }
  }

  /// Of a zombie the system knows no more. A program finds the name in place of the path, as in the
  /// list of processes, while a person would take it for where the file is.
  @Test func `a person is not told of a file when only the name of the program is known`() throws {
    let zombie = ProcessRecord.make(
      400, parent: 101, path: "example-worker", startedAfter: -Self.hour, zombie: true)
    let report = try report(on: 400, monitor([Self.left, zombie]))

    #expect(try json(report)["name"] == .string("example-worker"))
    #expect(try json(report)["executablePath"] == .string("example-worker"))
    #expect(!report.text.split(separator: "\n").contains { $0.hasPrefix("File") })
    // A file of that name may lie in the folder where somebody asks.
    #expect(signatures.read.isEmpty)
  }

  @Test func `there is nothing to say about a process that does not run`() throws {
    let monitor = monitor()
    let explain = try #require(
      MCPTools.tools { monitor }.first { $0.name == "explain_process" })

    #expect(WhyReport(pid: 999, in: monitor, over: 0) == nil)
    #expect(throws: MCPTools.Failure.self) {
      try explain.call(.object(["pid": .integer(999)]))
    }
  }

  @Test func `only the file of the process in question is read`() throws {
    _ = try report(on: 101, monitor())

    #expect(signatures.read == ["/opt/bin/example-server"])
  }

  @Test func `a command that does it better is printed as it is, on a line of its own`() throws {
    let manager = ProcessRecord.make(
      200, path: "/opt/bin/example-daemon", disk: .zero, startedAfter: -9 * Self.hour,
      terminal: false)
    let label = "com.example.my sync"
    let item = LaunchItem(
      label: label, file: "/Users/me/Library/LaunchAgents/example.plist",
      program: "/opt/bin/example-daemon", restart: .always)
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of(manager)]), adapters: []),
      launchItems: ScriptedLaunchItems([
        LaunchState(
          readAt: epoch, person: .init(labelByPID: [200: label], items: [label: item]))
      ]), sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: []),
      machineRights: DeclaredMachineRights(), store: nil, ownUser: 501)

    let report = try report(on: 200, monitor)

    let command = try #require(item.stopCommand)
    #expect(try json(report)["command"] == .string(command))
    #expect(try json(report)["verdict"] == .string("comesBack"))
    #expect(
      try json(report)["backgroundItem"]
        == .object(["label": .string(label), "file": .string(item.file)]))
    #expect(report.text.split(separator: "\n").contains("Better than ending it: \(command)"))
  }

  @Test func `nothing of a command line gets out, neither for a person nor for a program`() throws {
    let report = try report(on: 101, monitor())

    #expect(!report.text.contains("secret-value"))
    #expect(!report.text.contains("--token"))
    #expect(try !jsonText(report).contains("secret-value"))
  }
}
