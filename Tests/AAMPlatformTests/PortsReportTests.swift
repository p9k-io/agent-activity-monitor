import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam ports` and the tool `list_ports` tell. Everything here is made up.
struct PortsReportTests {
  static let hour: TimeInterval = 3600
  static let window = ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: -5 * hour)
  static let server = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/example-server", startedAfter: -5 * hour, terminal: false)
  static let daemon = ProcessRecord.make(300, path: "/usr/sbin/exampled", user: 0)
  /// Somebody at the server's port.
  static let connections = [
    Connection(pid: 100, localPort: 50_000, remotePort: 3000, peerIsThisMac: true),
    Connection(pid: 101, localPort: 3000, remotePort: 50_000, peerIsThisMac: true),
  ]
  static let listener = Listener(pid: 101, port: 3000, reach: .thisMac)
  static let foreign = ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)

  /// What the app has saved after it watched both for three hours. Neither did anything, and what
  /// they did before nobody knows.
  static let watched: Memory = {
    let first = Snapshot(
      takenAt: epoch.addingTimeInterval(-3 * hour - 300), processes: [window, server])
    var memory = Memory.empty
    memory.catchUp(with: first)
    memory.watch(first, after: nil, ownUser: 501)
    return memory
  }()

  let scratch: TemporaryDirectory
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appending(path: "aam.sqlite"))
    try store.save(Self.watched)
  }

  func monitor(_ sockets: DeclaredSockets) -> Monitor {
    Monitor(
      observer: Observer(
        source: ScriptedSource([.of(Self.window, Self.server, Self.daemon)]),
        adapters: [ClaudeLike(title: "Fix the login")]),
      sockets: sockets, store: store, ownUser: 501)
  }

  func report(port: UInt16? = nil, foreign: [ForeignListener]? = [foreign]) -> PortsReport {
    PortsReport(
      port: port,
      in: monitor(
        DeclaredSockets(
          SocketTable(listeners: [Self.listener], connections: Self.connections),
          foreign: foreign)),
      over: 0)
  }

  func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(value).utf8))
  }

  @Test func `the opener's old PID does not give a different server its inherited port`() throws {
    let answer = report(
      port: 5432, foreign: [ForeignListener(pid: 101, name: "starter", port: 5432, reach: .network)]
    )
    #expect(answer.exitCode == 0)
    let row = try #require(answer.ports.first)
    #expect(row.program == "starter")
    #expect(row.belongsTo == nil)
    #expect(row.idleSince == nil)

    let sockets = DeclaredSockets(
      foreign: [ForeignListener(pid: 101, name: "starter", port: 5432, reach: .network)])
    let monitor = monitor(sockets)
    let tool = try #require(MCPTools.tools { monitor }.first { $0.name == "list_ports" })
    let json = try tool.call(.object(["port": .integer(5432)]))
    let result = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    #expect(result["ports"]?.array?.first?["program"] == .string("starter"))
    #expect(result["ports"]?.array?.first?["belongsTo"] == nil)
  }

  @Test func `every port tells its holder, whose that is and who can reach it`() throws {
    let report = try json(report())

    #expect(
      report["ports"]
        == .array([
          .object([
            "port": .integer(631), "reach": .string("network"), "program": .string("exampled"),
            "pid": .integer(300),
            "belongsTo": .object(["kind": .string("macOS"), "name": .string("macOS")]),
          ]),
          .object([
            "port": .integer(3000), "reach": .string("thisMac"),
            "program": .string("example-server"), "pid": .integer(101),
            "belongsTo": .object(["kind": .string("session"), "name": .string("Fix the login")]),
            "clients": .integer(1), "idleSince": .string("2027-01-15T04:55:00Z"),
            "idleSinceIsExact": .bool(false),
          ]),
        ]))
    #expect(report["foreignPortsRead"] == .bool(true))
    #expect(report["takenAt"] == .string("2027-01-15T08:00:00Z"))
  }

  @Test func `a person reads how many ports there are, and then each of them`() {
    let lines = report().text.split(separator: "\n").map(String.init)

    #expect(lines.first == "2 ports taken, 1 can be reached from the network.")
    #expect(
      lines.dropFirst().map { $0.split(separator: /\s{2,}/).map(String.init) } == [
        ["PORT", "PROGRAM", "BELONGS TO", "REACH", "CONNECTED", "IDLE", "PID"],
        ["631", "exampled", "macOS", "Network", "–", "–", "300"],
        ["3000", "example-server", "Fix the login", "This Mac", "1", "≥ 3h 5m", "101"],
      ])
  }

  @Test func `a local server cannot account for wider reach under the same PID`() throws {
    let wider = ForeignListener(pid: 101, name: "starter", port: 3000, reach: .network)
    let all = report(foreign: [wider])
    #expect(all.text.hasPrefix("1 port taken, 1 can be reached from the network."))
    let one = report(port: 3000, foreign: [wider])
    #expect(one.exitCode == 0)
    #expect(one.text.split(separator: "\n").count == 3)
    let rows = try #require(try json(one)["ports"]?.array)
    #expect(rows.map { $0["reach"] } == [.string("thisMac"), .string("network")])
    #expect(rows.first?["clients"] == .integer(1))
    let network = try #require(rows.last)
    #expect(network["program"] == .string("starter"))
    #expect(network["belongsTo"] == nil && network["clients"] == nil)
  }

  @Test func `one port is listed alone, and ends well`() throws {
    let report = report(port: 3000)

    #expect(try json(report)["ports"]?.array?.map { $0["port"] } == [.integer(3000)])
    #expect(report.text.split(separator: "\n").count == 2)
    #expect(report.exitCode == 0)
  }

  @Test func `a port that is free and one nobody knows about are two different answers`() throws {
    let free = report(port: 8080)
    let unknown = report(port: 8080, foreign: nil)

    #expect(free.text == "Port 8080 is free.")
    #expect(free.exitCode == 1)
    #expect(unknown.text.hasPrefix("No process of yours holds port 8080."))
    #expect(unknown.exitCode == 2)
    #expect(try json(free)["ports"] == .array([]))
    #expect(try json(free)["foreignPortsRead"] == .bool(true))
    #expect(try json(unknown)["foreignPortsRead"] == .bool(false))
  }

  @Test func `the whole list says when the ports of other users are missing, and ends well`() {
    let report = report(foreign: nil)

    #expect(report.text.hasPrefix("1 port taken by processes of yours"))
    #expect(report.text.hasSuffix("\nThe ports of other users could not be read."))
    #expect(report.exitCode == 0)
  }

  /// `nettop` knows the ports of every process. If those of one that could not be read were left
  /// out of its answer as well, its port would pass for a free one.
  @Test func `a process of yours that cannot be read is asked about elsewhere`() {
    let sockets = DeclaredSockets(
      SocketTable(unreadable: [101]),
      foreign: [ForeignListener(pid: 101, name: "example-server", port: 3000, reach: .thisMac)])

    let report = PortsReport(port: 3000, in: monitor(sockets), over: 0)

    #expect(sockets.foreignQuestions == [[]])
    #expect(report.exitCode == 0)
  }
}
