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

  @Test(arguments: [Reach.thisMac, .network])
  func `two processes that hold one port are both listed`(reach: Reach) {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [ForeignListener(pid: 300, name: "exampled", port: 3000, reach: reach)]
      })

    #expect(list.taken.map(\.pid) == [200, 300])
    #expect(list.state(of: 3000) == .taken(list.taken))
  }

  /// macOS goes on naming whoever has opened a port, also after they have handed it to another
  /// process and ended, as `ssh -f` does.
  @Test func `a port of yours is not listed again for somebody who is gone`() {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [ForeignListener(pid: 999, name: "example", port: 3000, reach: .thisMac)]
      })

    #expect(list.taken.map(\.pid) == [200])
    #expect(list.state(of: 3000) == .taken(list.taken))
  }

  /// Then it is not the same port, but one of a program that has just started.
  @Test func `somebody nobody knows is listed at a port of yours when they are heard further`() {
    let list = Self.list(
      Self.scene.with {
        $0.foreign = [ForeignListener(pid: 999, name: "somebody", port: 3000, reach: .network)]
      })

    #expect(list.taken.map(\.pid) == [200, 999])
    #expect(list.taken.map(\.reach) == [.thisMac, .network])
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

  /// The app gives the second half a colour of its own as soon as a person should notice it.
  @Test func `the headline is told in two halves`() {
    func list(_ reaches: Reach...) -> PortList {
      let own = reaches.enumerated().map { place, reach in
        Listener(pid: 200, port: UInt16(3000 + place), reach: reach)
      }
      return PortList(
        facts: MachineFacts(sockets: SocketTable(listeners: own), foreign: []), profiles: [])
    }
    let open = list(.network, .thisMac, .network)
    let closed = list(.thisMac)
    let empty = list()

    #expect(open.takenText == "3 ports taken,")
    #expect(open.reachText == "2 can be reached from the network.")
    #expect(open.isReachable)
    #expect(closed.takenText == "1 port taken,")
    #expect(closed.reachText == "none can be reached from the network.")
    #expect(!closed.isReachable)
    #expect(empty.takenText == "No port is taken.")
    #expect(empty.reachText == nil)
    #expect(!empty.isReachable)
  }

  // MARK: What is known about the ports of other users

  static func list(of facts: MachineFacts, wasAsked: Bool = true) -> PortList {
    PortList(facts: facts, profiles: [], wasAsked: wasAsked)
  }

  /// They take a moment to read, so at first they are missing without anything having failed.
  @Test func `ports of others that are still being read are missing, and nothing has failed`() {
    let list = Self.list(of: MachineFacts(sockets: SocketTable(), isReadingForeign: true))

    #expect(list.foreign == .reading)
    #expect(!list.isComplete)
    #expect(list.state(of: 3000) == .unknown)
    #expect(list.headline == "No process of yours holds a port.")
    #expect(list.gap == "The ports of other users are being read.")
  }

  /// They are those from when somebody has seen the list the last time.
  @Test func `ports of others from before stay in the list while they are read again`() {
    func list(_ foreign: [ForeignListener]) -> PortList {
      Self.list(
        of: MachineFacts(
          sockets: SocketTable(listeners: [Listener(pid: 200, port: 3000, reach: .thisMac)]),
          foreign: foreign, isReadingForeign: true))
    }
    let some = list([ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)])

    #expect(some.taken.map(\.port) == [631, 3000])
    #expect(some.headline == "2 ports taken, 1 can be reached from the network.")
    #expect(some.foreign == .reading)
    #expect(some.foreignText == "The ports of other users are being read.")
    #expect(some.state(of: 631) == .taken([some.taken[0]]))
    // Somebody may have taken it since.
    #expect(some.state(of: 8080) == .unknown)
    #expect(list([]).headline == "1 port taken, none can be reached from the network.")
  }

  /// The look that is on show when somebody comes to see the ports was taken for something else.
  @Test func `a look that was not asked about the ports of others knows of no failure`() {
    let facts = MachineFacts(sockets: SocketTable())

    #expect(Self.list(of: facts, wasAsked: false).foreign == .reading)
    #expect(Self.list(of: facts).foreign == .unread)
  }

  @Test func `what was read before is known, whoever asked for it`() {
    let facts = MachineFacts(sockets: SocketTable(), foreign: [])

    #expect(Self.list(of: facts, wasAsked: false).foreign == .read)
    #expect(Self.list(of: facts).isComplete)
  }

  @Test func `whoever watches is told when the ports of others are read again`() {
    func text(_ facts: MachineFacts) -> String { Self.list(of: facts).foreignText }

    #expect(
      text(MachineFacts(sockets: SocketTable(), isReadingForeign: true))
        == "The ports of other users are being read.")
    #expect(
      text(MachineFacts(sockets: SocketTable(), foreign: []))
        == "Ports of other users are read every 30 seconds.")
    #expect(
      text(MachineFacts(sockets: SocketTable()))
        == "The ports of other users could not be read. The next try is in 30 seconds.")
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
