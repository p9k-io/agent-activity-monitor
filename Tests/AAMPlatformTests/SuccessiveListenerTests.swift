import AAMCore
import Synchronization
import Testing

@testable import AAMPlatform

struct SuccessiveListenerTests {
  private let shown: SampleDetail = [.profiles, .sockets, .foreignPorts]

  @Test func `a later holder cannot make the cached answer current again after closing`()
    async throws
  {
    let node = ProcessRecord.make(200, path: "/opt/bin/example")
    let readings = Readings()
    var reply = ForeignListener(pid: 201, name: "starter", port: 5432, reach: .network)
    reply.opener = .missing
    readings.answer.withLock { $0 = [reply] }
    let sampler = SamplerDetailTests().sampler(
      [0.0, 3, 6, 9].map { ($0, [node]) }, sockets: readings)
    _ = await sampler.tick(shown)
    await sampler.settle()
    let first = await sampler.tick(shown)
    #expect(PortList(facts: first.facts, profiles: first.profiles).isReachable)
    readings.listeners.withLock { $0 = [Listener(pid: 200, port: 5432, reach: .network)] }
    let current = await sampler.tick(shown)
    #expect(PortList(facts: current.facts, profiles: current.profiles).taken.map(\.pid) == [200])
    readings.listeners.withLock { $0 = [] }
    try checkLastSeen(await sampler.tick(shown), reach: .network)
  }

  private final class Readings: SocketSource {
    let listeners = Mutex<[Listener]>([])
    let answer = Mutex<[ForeignListener]?>(nil)

    func table(of pids: [Int32]) -> SocketTable {
      SocketTable(listeners: listeners.withLock { $0 })
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
      answer.withLock { $0 }
    }
  }

  private func checkLastSeen(_ sample: Sample, reach: Reach) throws {
    let list = PortList(facts: sample.facts, profiles: sample.profiles)
    #expect(list.state(of: 5432) == .unknown)
    #expect(list.headline == "1 port unconfirmed.")
    #expect(!list.isReachable)
    let port = try #require(list.taken.first)
    #expect(port.reach == reach)
    #expect(port.holder == nil && port.clients == nil)
    let listing = PortListing(
      of: list, searching: ":5432", sortedBy: PortOrder(by: .port), ownUser: 501, now: epoch)
    let row = try #require(listing.rows.first)
    #expect(row.belongsToText == "Last seen")
    #expect(row.process == nil && row.belongsTo == nil && row.ending == .notOffered)
  }

  @Test(arguments: [Int32(200), 202], [false, true])
  func `an earlier listener cannot account for another socket on its port`(
    pid: Int32, reused: Bool
  ) async throws {
    for oldReach in [Reach.thisMac, .network] {
      for reach in [Reach.thisMac, .network] {
        for passed in [false, true] {
          let old = ProcessRecord.make(200, path: "/opt/bin/example")
          let other = ProcessRecord.make(201, path: "/usr/sbin/exampled", user: 0)
          let next = ProcessRecord.make(pid, path: "/opt/bin/example", startedAfter: 2)
          var reply = ForeignListener(pid: pid, name: "example", port: 5432, reach: reach)
          reply.opener = reused ? .found(next.key) : .missing
          reply.userAtReading = reused ? 501 : nil
          let readings = Readings()
          readings.listeners.withLock { $0 = [Listener(pid: old.pid, port: 5432, reach: oldReach)] }
          readings.answer.withLock { $0 = [reply] }
          let later = reused ? [other, next] : [other]
          let sampler = SamplerDetailTests().sampler(
            [(0, [old, other])] + [3.0, 30, 33, 60, 63].map { ($0, later) }, sockets: readings)
          _ = await sampler.tick(shown)
          await sampler.settle()
          readings.listeners.withLock { $0 = [] }
          try checkLastSeen(await sampler.tick(shown), reach: reach)
          readings.answer.withLock { $0 = nil }
          try checkLastSeen(await sampler.tick(shown), reach: reach)
          await sampler.settle()
          let failed = await sampler.tick(shown)
          let incomplete = PortList(facts: failed.facts, profiles: failed.profiles)
          #expect(!incomplete.isComplete && incomplete.state(of: 5432) == .unknown)
          #expect(incomplete.foreign == .unread)
          try checkLastSeen(failed, reach: reach)
          readings.answer.withLock { $0 = passed ? [reply] : [] }
          _ = await sampler.tick(shown)
          await sampler.settle()
          let fresh = await sampler.tick(shown)
          let list = PortList(facts: fresh.facts, profiles: fresh.profiles)
          #expect(list.state(of: 5432) == (passed ? .taken(list.taken) : .free))
          #expect(list.taken.first?.holder == nil)
        }
      }
    }
  }

  @Test func `a change at answer time breaks an apparent repeat between identical looks`()
    async throws
  {
    let server = ProcessRecord.make(200, path: "/opt/bin/example")
    let replacement = ProcessRecord.make(200, path: "/opt/bin/example", startedAfter: 31)
    let readings = Readings()
    var reply = ForeignListener(pid: 200, name: "example", port: 5432, reach: .network)
    reply.opener = .found(server.key)
    reply.userAtReading = 501
    readings.answer.withLock { $0 = [reply] }
    let sampler = SamplerDetailTests().sampler(
      [0.0, 3, 30, 33].map { ($0, [server]) }, sockets: readings)
    _ = await sampler.tick(shown)
    await sampler.settle()
    try checkLastSeen(await sampler.tick(shown), reach: .network)
    reply.opener = .found(replacement.key)
    readings.answer.withLock { $0 = [reply] }
    _ = await sampler.tick(shown)
    await sampler.settle()
    try checkLastSeen(await sampler.tick(shown), reach: .network)
  }

  @Test func `an earlier answer cannot confirm a new service with a reused number`() async throws {
    let old = ProcessRecord.make(200, path: "/opt/bin/example")
    let next = ProcessRecord.make(200, path: "/opt/bin/example", startedAfter: 31)
    let readings = Readings()
    let sampler = SamplerDetailTests().sampler(
      [(0, [old]), (3, [old]), (30, [old]), (33, [next]), (60, [next]), (63, [next])],
      sockets: readings)
    var reply = ForeignListener(pid: 200, name: "example", port: 5432, reach: .thisMac)
    reply.opener = .found(old.key)
    readings.answer.withLock { $0 = [reply] }
    readings.listeners.withLock { $0 = [Listener(pid: 200, port: 5432, reach: .thisMac)] }
    _ = await sampler.tick(shown)
    await sampler.settle()
    let first = await sampler.tick(shown)
    #expect(PortList(facts: first.facts, profiles: first.profiles).taken.map(\.pid) == [200])
    reply.opener = .found(next.key)
    readings.answer.withLock { $0 = [reply] }
    _ = await sampler.tick(shown)
    await sampler.settle()
    readings.listeners.withLock { $0 = [] }
    try checkLastSeen(await sampler.tick(shown), reach: .thisMac)
    _ = await sampler.tick(shown)
    await sampler.settle()
    let fresh = await sampler.tick(shown)
    let list = PortList(facts: fresh.facts, profiles: fresh.profiles)
    #expect(list.state(of: 5432) == .taken(list.taken))
    #expect(list.taken.first?.holder == nil)
  }

  @Test func `a current listener hides a missing opener only while its reach covers the answer`()
    async throws
  {
    let server = ProcessRecord.make(200, path: "/opt/bin/example")
    let other = ProcessRecord.make(201, path: "/usr/sbin/exampled", user: 0)
    let readings = Readings()
    var reply = ForeignListener(pid: 202, name: "starter", port: 5432, reach: .network)
    reply.opener = .missing
    readings.answer.withLock { $0 = [reply] }
    let sampler = SamplerDetailTests().sampler(
      [0.0, 3, 6, 9].map { ($0, [server, other]) }, sockets: readings)
    readings.listeners.withLock { $0 = [Listener(pid: 200, port: 5432, reach: .network)] }
    _ = await sampler.tick(shown)
    await sampler.settle()
    let both = await sampler.tick(shown)
    #expect(PortList(facts: both.facts, profiles: both.profiles).taken.map(\.pid) == [200])
    readings.listeners.withLock { $0 = [Listener(pid: 200, port: 5432, reach: .thisMac)] }
    let narrower = await sampler.tick(shown)
    let list = PortList(facts: narrower.facts, profiles: narrower.profiles)
    #expect(list.taken.map(\.pid) == [200, 202])
    #expect(!list.isReachable)
    readings.listeners.withLock { $0 = [] }
    try checkLastSeen(await sampler.tick(shown), reach: .network)
  }

  @Test func `two simultaneous listeners stay distinct when a later look reuses a PID`()
    async throws
  {
    let server = ProcessRecord.make(200, path: "/opt/bin/example")
    let other = ProcessRecord.make(201, path: "/usr/sbin/exampled", user: 0)
    let next = ProcessRecord.make(201, path: "/opt/bin/example", startedAfter: 5)
    let readings = Readings()
    var reply = ForeignListener(pid: 201, name: "exampled", port: 5432, reach: .thisMac)
    reply.opener = .found(other.key)
    reply.userAtReading = 0
    readings.answer.withLock { $0 = [reply] }
    readings.listeners.withLock { $0 = [Listener(pid: 200, port: 5432, reach: .network)] }
    let sampler = SamplerDetailTests().sampler(
      [(0, [server, other]), (3, [server, other]), (6, [next])], sockets: readings)
    _ = await sampler.tick(shown)
    await sampler.settle()
    let both = await sampler.tick(shown)
    let list = PortList(facts: both.facts, profiles: both.profiles)
    #expect(list.taken.map(\.pid) == [200, 201])
    #expect(list.taken.last?.holder?.id == other.key)
    readings.listeners.withLock { $0 = [] }
    try checkLastSeen(await sampler.tick(shown), reach: .thisMac)
  }

  @Test func `a changed foreign PID cannot confirm a previous sighting of the same opener`()
    async throws
  {
    let first = ProcessRecord.make(201, path: "/usr/sbin/exampled", user: 0)
    let next = ProcessRecord.make(201, path: "/usr/sbin/exampled", user: 0, startedAfter: 31)
    var reply = ForeignListener(pid: 201, name: "exampled", port: 5432, reach: .thisMac)
    reply.opener = .found(first.key)
    reply.userAtReading = 0
    let readings = Readings()
    readings.answer.withLock { $0 = [reply] }
    let sampler = SamplerDetailTests().sampler(
      [(0, [first]), (3, [first]), (30, [first]), (33, [next])], sockets: readings)
    _ = await sampler.tick(shown)
    await sampler.settle()
    _ = await sampler.tick(shown)
    reply.opener = .found(next.key)
    readings.answer.withLock { $0 = [reply] }
    _ = await sampler.tick(shown)
    await sampler.settle()
    try checkLastSeen(await sampler.tick(shown), reach: .thisMac)
  }
}
