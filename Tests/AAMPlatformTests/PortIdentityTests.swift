import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

struct PortIdentityTests {
  private let shown: SampleDetail = [.profiles, .sockets, .foreignPorts]

  @Test func `the first list waits for a verified look before offering End`() async throws {
    let node = ProcessRecord.make(201, path: "/opt/bin/example")
    let mac = Server(node)
    let sampler = Sampler(
      source: mac, observer: Observer(source: mac, adapters: []), sockets: mac, store: nil,
      ownUser: 501)
    let first = await sampler.tick([.profiles, .sockets])
    let list = PortList(facts: first.facts, profiles: first.profiles, wasAsked: false)
    #expect(try #require(list.taken.first).holder == nil)
    let next = await sampler.tick(shown)
    let fresh = PortList(facts: next.facts, profiles: next.profiles)
    #expect(fresh.taken.first?.holder?.id == node.key)
    await sampler.settle()
  }

  private final class Server: SamplingSource, SocketSource {
    let read = Mutex(false)
    let replacement: ProcessRecord?

    init(_ replacement: ProcessRecord?) { self.replacement = replacement }

    func snapshot() -> Snapshot {
      let original = ProcessRecord.make(201, path: "/opt/bin/example")
      let current = read.withLock { $0 } ? replacement : original
      return Snapshot(takenAt: epoch, processes: [current].compactMap { $0 })
    }

    func snapshot(refreshingOtherUsers: Bool) -> Snapshot { snapshot() }

    func table(of pids: [Int32]) -> SocketTable {
      read.withLock { $0 = true }
      return SocketTable(listeners: [Listener(pid: 201, port: 5100, reach: .network)])
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? { [] }
  }

  private func check(_ sample: Sample) throws {
    let list = PortList(facts: sample.facts, profiles: sample.profiles)
    let listing = PortListing(
      of: list, searching: ":5100", sortedBy: PortOrder(by: .port), ownUser: 501, now: epoch)
    let row = try #require(listing.rows.first)
    #expect(row.process == nil)
    #expect(row.belongsTo == nil)
    #expect(row.ending == .notOffered)
    #expect(sample.profiles.allSatisfy { $0.ports.isEmpty })
  }

  @Test func `the monitor checks the start time at the end of the reading too`() throws {
    let first = ProcessRecord.make(201, path: "/opt/bin/example", user: 0)
    let second = ProcessRecord.make(201, path: "/opt/bin/example", user: 0, startedAfter: 1)
    var answer = ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)
    answer.opener = .found(second.key)
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of(first)]), adapters: []),
      sockets: DeclaredSockets(foreign: [answer]), store: nil, ownUser: 501)
    try check(monitor.sample(over: 0, detail: shown))
  }

  @Test(arguments: [
    ProcessRecord.make(201, path: "/opt/bin/example", startedAfter: 1),
    ProcessRecord.make(201, path: "/opt/bin/example", user: 0), nil,
  ])
  func `a listener whose process changed during the look leads nowhere`(
    replacement: ProcessRecord?
  ) async throws {
    let mac = Server(replacement)
    let sampler = Sampler(
      source: mac, observer: Observer(source: mac, adapters: []), sockets: mac, store: nil,
      ownUser: 501)
    try check(await sampler.tick(shown))
    await sampler.settle()
    let other = Server(replacement)
    let monitor = Monitor(
      observer: Observer(source: other, adapters: []), sockets: other, store: nil, ownUser: 501)
    try check(monitor.sample(over: 0, detail: shown))
  }

  @Test(arguments: ["example", "starter"], [true, false])
  func `a new process with the opener's number cannot rule out a handoff`(
    name: String, keyed: Bool
  ) async throws {
    let root = ProcessRecord.make(202, path: "/opt/bin/helper", user: 0)
    let next = ProcessRecord.make(201, path: "/opt/bin/example", startedAfter: 1)
    var answer = ForeignListener(pid: 201, name: name, port: 5100, reach: .network)
    answer.userAtReading = 501
    if keyed { answer.opener = .found(next.key) }
    let sockets = DeclaredSockets(foreign: [answer], isSlow: true)
    let sampler = SamplerDetailTests().sampler(
      [
        (0, [root]), (3, [root, next]), (6, [root, next]), (30, [root, next]), (33, [root, next]),
      ],
      sockets: sockets)
    _ = await sampler.tick(shown)
    _ = await sampler.tick(shown)
    sockets.letAnswer()
    await sampler.settle()
    let first = await sampler.tick(shown)
    try check(first)
    let list = PortList(facts: first.facts, profiles: first.profiles)
    #expect(list.state(of: 5100) == .unknown)
    #expect(list.taken.first?.belongsToText == "Last seen")
    _ = await sampler.tick(shown)
    sockets.letAnswer()
    await sampler.settle()
    let second = await sampler.tick(shown)
    try check(second)
    let confirmed = PortList(facts: second.facts, profiles: second.profiles)
    #expect(confirmed.state(of: 5100) == .taken(confirmed.taken))
  }

  @Test func `the monitor keeps a listener even if only the answer knows the new process`() throws {
    let root = ProcessRecord.make(202, path: "/opt/bin/helper", user: 0)
    let next = ProcessRecord.make(201, path: "/opt/bin/example", startedAfter: 1)
    var answer = ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)
    answer.userAtReading = 501
    answer.opener = .found(next.key)
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of(root)]), adapters: []),
      sockets: DeclaredSockets(foreign: [answer]), store: nil, ownUser: 501)
    let once = monitor.sample(over: 0, detail: shown)
    try check(once)
    let list = PortList(facts: once.facts, profiles: once.profiles)
    #expect(list.state(of: 5100) == .taken(list.taken))
  }

  @Test(arguments: [UInt32(0), 501])
  func `an opener missing from the first answer stays unidentified across readings`(user: UInt32)
    async throws
  {
    let replacement = ProcessRecord.make(201, path: "/opt/bin/example", user: user, startedAfter: 2)
    let sockets = DeclaredSockets(foreign: [
      ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)
    ])
    let sampler = SamplerDetailTests().sampler(
      [(0, []), (1, []), (30, []), (33, [replacement]), (60, [replacement]), (63, [replacement])],
      sockets: sockets)
    for step in 0..<3 {
      _ = await sampler.tick(shown)
      var answer = ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)
      answer.userAtReading = user
      await sampler.settle()
      try check(await sampler.tick(shown))
      if step == 0 { sockets.change(foreign: [answer]) }
    }
  }

  @Test func `a second listener cannot establish the identity of a missing opener`() async {
    let node = ProcessRecord.make(202, path: "/opt/bin/node")
    let replacement = ProcessRecord.make(201, path: "/opt/bin/example", user: 0, startedAfter: 2)
    let sockets = SharedPort()
    let sampler = SamplerDetailTests().sampler(
      [
        (0, []), (1, []), (30, [node, replacement]), (33, [node, replacement]),
        (60, [replacement]), (63, [replacement]),
      ], sockets: sockets)
    for _ in 0..<3 {
      _ = await sampler.tick(shown)
      await sampler.settle()
      let sample = await sampler.tick(shown)
      let list = PortList(facts: sample.facts, profiles: sample.profiles)
      #expect(list.taken.count == 1)
      #expect(list.taken.first?.holder?.id != replacement.key)
    }
  }

  private struct SharedPort: SocketSource {
    func table(of pids: [Int32]) -> SocketTable {
      SocketTable(
        listeners: pids.contains(202) ? [Listener(pid: 202, port: 5100, reach: .network)] : [])
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
      [ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)]
    }
  }

  @Test func `an inherited socket first seen with its own holder never identifies a reused opener`()
    async throws
  {
    let node = ProcessRecord.make(202, path: "/opt/bin/node")
    let other = ProcessRecord.make(201, path: "/opt/bin/example", user: 0, startedAfter: 6)
    let sampler = SamplerDetailTests().sampler(
      [(0, [node]), (3, [node]), (30, [other]), (33, [other])], sockets: SharedPort())
    _ = await sampler.tick(shown)
    await sampler.settle()
    let first = await sampler.tick(shown)
    #expect(
      PortList(facts: first.facts, profiles: first.profiles).taken.first?.holder?.id == node.key)
    _ = await sampler.tick(shown)
    await sampler.settle()
    let second = await sampler.tick(shown)
    try check(second)
    let list = PortList(facts: second.facts, profiles: second.profiles)
    #expect(list.state(of: 5100) == .taken(list.taken))
  }

  @Test func `only an answer without the port clears the previous opener`() async throws {
    let first = ProcessRecord.make(201, path: "/opt/bin/example", user: 0)
    let next = ProcessRecord.make(201, path: "/opt/bin/example", user: 0, startedAfter: 2)
    let answer = [ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)]
    let sockets = DeclaredSockets(foreign: answer)
    let sampler = SamplerDetailTests().sampler(
      [0.0, 3, 30, 33, 60, 63, 90, 93, 120, 123].map { ($0, [$0 < 30 ? first : next]) },
      sockets: sockets)
    for step in 0..<5 {
      sockets.change(foreign: step == 1 ? nil : step == 3 ? [] : answer)
      _ = await sampler.tick(shown)
      await sampler.settle()
      let sample = await sampler.tick(shown)
      let list = PortList(facts: sample.facts, profiles: sample.profiles)
      switch step {
      case 0: #expect(list.taken.first?.holder?.id == first.key)
      case 1: #expect(list.state(of: 5100) == .unknown)
      case 2: try check(sample)
      case 3: #expect(list.state(of: 5100) == .free)
      default: #expect(list.taken.first?.holder?.id == next.key)
      }
    }
  }

  /// Between two empty socket tables the server may have closed its socket or passed it
  /// to another user. Both give exactly the same answer, down to the opener's user.
  @Test func `an unseen socket leads nowhere until another reading settles it`() async throws {
    let server = ProcessRecord.make(201, path: "/opt/bin/example")
    let root = ProcessRecord.make(202, path: "/opt/bin/helper", user: 0)
    let listeners = SystemSockets.identify(
      [ForeignListener(pid: 201, name: "example", port: 5100, reach: .network)], besides: []
    ) { _ in 501 }
    for inherited in [true, false] {
      let sockets = DeclaredSockets(foreign: listeners)
      let sampler = SamplerDetailTests().sampler(
        [0.0, 3, 27, 30, 33].map { ($0, [server, root]) }, sockets: sockets)
      _ = await sampler.tick(shown)
      await sampler.settle()
      if !inherited { sockets.change(foreign: []) }
      for time in [3, 27, 30] {
        let sample = await sampler.tick(shown)
        try check(sample)
        let list = PortList(facts: sample.facts, profiles: sample.profiles)
        #expect(list.state(of: 5100) == .unknown)
        #expect(list.state(of: 5101) == .free)
        #expect(list.headline == "1 port unconfirmed.")
        #expect(!list.isReachable)
        let listing = PortListing(
          of: list, searching: ":5100", sortedBy: PortOrder(by: .port), ownUser: 501, now: epoch)
        #expect(listing.rows.first?.belongsToText == "Last seen")
        #expect(listing.nothing == nil)
        if time < 30 { #expect(sockets.foreignQuestions.count == 1) }
      }
      await sampler.settle()
      #expect(sockets.foreignQuestions.count == 2)
      let sample = await sampler.tick(shown)
      let list = PortList(facts: sample.facts, profiles: sample.profiles)
      if inherited {
        try check(sample)
        #expect(list.state(of: 5100) == .taken(list.taken))
        #expect(list.taken.first?.belongsToText == "–")
        #expect(list.isReachable)
      } else {
        #expect(list.state(of: 5100) == .free)
      }
    }
  }

  @Test func `a known listener still counts beside a last sighting`() async throws {
    let server = ProcessRecord.make(201, path: "/opt/bin/example")
    let root = ProcessRecord.make(202, path: "/opt/bin/helper", user: 0)
    let sockets = DeclaredSockets(foreign: [
      ForeignListener(pid: 201, name: "example", port: 5100, reach: .network),
      ForeignListener(pid: 202, name: "helper", port: 5100, reach: .thisMac),
      ForeignListener(pid: 201, name: "example", port: 5200, reach: .network),
      ForeignListener(pid: 203, name: "starter", port: 5300, reach: .network),
    ])
    let sampler = SamplerDetailTests().sampler(
      [(0, [server, root]), (3, [server, root])], sockets: sockets)
    _ = await sampler.tick(shown)
    await sampler.settle()
    let sample = await sampler.tick(shown)
    let list = PortList(facts: sample.facts, profiles: sample.profiles)
    guard case .taken(let known) = list.state(of: 5100) else {
      Issue.record("Missing known listener")
      return
    }
    #expect(known.map(\.pid) == [202])
    #expect(known.first?.holder?.id == root.key)
    #expect(list.state(of: 5200) == .unknown)
    #expect(list.state(of: 5300) == .taken(list.taken.filter { $0.port == 5300 }))
    #expect(list.headline == "2 ports taken, 1 unconfirmed, 1 can be reached from the network.")
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([.of(server, root)]), adapters: []),
      sockets: sockets, store: nil, ownUser: 501)
    let once = monitor.sample(over: 0, detail: shown)
    let direct = PortList(facts: once.facts, profiles: once.profiles)
    #expect(direct.state(of: 5200) == .taken(direct.taken.filter { $0.port == 5200 }))
  }
}
