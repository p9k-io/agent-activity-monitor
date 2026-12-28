import AAMCore
import Foundation
import Testing

/// Which ports are taken and by whom, put together from what the current user's processes tell and
/// from what is known about everybody else's.
struct PortListTests {
  typealias Scene = VerdictScene

  static let server = ProcessRecord.make(200, path: "/opt/bin/example")
  static let daemon = ProcessRecord.make(300, path: "/usr/sbin/exampled", user: 0)

  /// The server listens on port 3000 with a browser connected, and a daemon of macOS on port 631.
  static let scene = Scene(
    processes: [server, daemon, Scene.browser], sockets: .connecting([(70, 200)]),
    foreign: [ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)])

  static func list(_ scene: VerdictScene) -> PortList {
    PortList(facts: scene.facts, profiles: scene.profiler.profiles())
  }

  @Test func `the ports of everybody are listed from the lowest, with who holds them`() {
    let list = Self.list(Self.scene)

    #expect(list.taken.map(\.port) == [631, 3000])
    #expect(list.taken.map(\.pid) == [300, 200])
    #expect(list.taken.map(\.program) == ["exampled", "example"])
    #expect(list.taken.map(\.reach) == [.network, .thisMac])
    #expect(list.taken.map(\.holder?.belonging) == [.macOS, .unknown])
    // Nobody can tell who is connected with the process of another user.
    #expect(list.taken.map(\.clients) == [nil, 1])
    #expect(list.isComplete)
  }

  @Test func `a port is free only when nobody holds it and everybody was asked`() {
    let list = Self.list(Self.scene)

    #expect(list.state(of: 3000) == .taken([list.taken[1]]))
    #expect(list.state(of: 631) == .taken([list.taken[0]]))
    #expect(list.state(of: 8080) == .free)
  }

  @Test func `without the ports of other users a port nobody of yours holds may be taken`() {
    let list = Self.list(Self.scene.with { $0.foreign = nil })

    #expect(!list.isComplete)
    #expect(list.state(of: 3000) == .taken(list.taken))
    #expect(list.state(of: 631) == .unknown)
    #expect(list.state(of: 8080) == .unknown)
  }

  @Test func `without the sockets of your own processes nobody can tell either`() {
    let list = Self.list(Self.scene.with { $0.sockets = nil })

    #expect(list.state(of: 631) == .taken(list.taken))
    #expect(list.state(of: 3000) == .unknown)
  }

  /// It started after the processes were listed, or the system does not list it.
  @Test func `a port is taken also when nothing but a name is known of who holds it`() {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [ForeignListener(pid: 999, name: "somebody", port: 8080, reach: .thisMac)]
      })

    #expect(list.taken.map(\.program) == ["example", "somebody"])
    #expect(list.taken.map(\.holder?.process.pid) == [200, nil])
    #expect(list.state(of: 8080) == .taken([list.taken[1]]))
  }

  @Test func `two processes that hold one port are both listed`() {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [ForeignListener(pid: 300, name: "exampled", port: 3000, reach: .network)]
      })

    #expect(list.taken.map(\.pid) == [200, 300])
    #expect(list.state(of: 3000) == .taken(list.taken))
  }

  /// Of a process that could be read only in part, both sources know something.
  @Test func `a port of one process is listed once, whoever tells about it`() {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [
          ForeignListener(pid: 200, name: "example", port: 3000, reach: .thisMac),
          ForeignListener(pid: 200, name: "example", port: 3001, reach: .thisMac),
        ]
      })

    #expect(list.taken.map(\.port) == [3000, 3001])
    #expect(list.taken.map(\.clients) == [1, nil])
  }

  static let headlines: [(ports: [(UInt16, Reach)], text: String)] = [
    ([], "No port is taken."),
    ([(80, .thisMac)], "1 port taken, none can be reached from the network."),
    ([(80, .network)], "1 port taken, 1 can be reached from the network."),
    (
      [(80, .network), (81, .thisMac), (81, .network), (82, .thisMac)],
      "3 ports taken, 2 can be reached from the network."
    ),
  ]

  @Test(arguments: headlines)
  func `a port counts once, however many hold it`(ports: [(UInt16, Reach)], text: String) {
    let foreign = ports.enumerated().map { place, port in
      ForeignListener(pid: Int32(400 + place), name: "example", port: port.0, reach: port.1)
    }
    let list = PortList(
      facts: MachineFacts(sockets: SocketTable(), foreign: foreign), profiles: [])

    #expect(list.headline == text)
    #expect(list.gap == nil)
  }

  @Test(arguments: [
    ([] as [UInt16], "No process of yours holds a port."),
    ([80, 81], "2 ports taken by processes of yours, 2 can be reached from the network."),
  ])
  func `what is counted without the ports of other users says so`(ports: [UInt16], text: String) {
    let own = ports.map { Listener(pid: 200, port: $0, reach: .network) }
    let list = PortList(
      facts: MachineFacts(sockets: SocketTable(listeners: own)), profiles: [])

    #expect(list.headline == text)
    #expect(list.gap == "The ports of other users could not be read.")
  }

  @Test func `whoever asks about one port is told that nobody knows, and not that it is free`() {
    #expect(PortList.State.free.text(for: 3000) == "Port 3000 is free.")
    #expect(
      PortList.State.unknown.text(for: 3000)
        == "No process of yours holds port 3000. "
        + "Whether another user does cannot be told right now.")
    #expect(PortList.State.taken([]).text(for: 3000) == nil)
  }
}
