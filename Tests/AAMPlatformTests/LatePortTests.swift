import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct LatePortTests {
  private struct Servers: SocketSource {
    let answer = DispatchSemaphore(value: 0)
    let opener: Int32

    func table(of pids: [Int32]) -> SocketTable {
      SocketTable(
        listeners: pids.contains(201) ? [Listener(pid: 201, port: 5100, reach: .network)] : [])
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
      _ = answer.wait(timeout: .now() + 3)
      let listener = ForeignListener(pid: opener, name: "node", port: 5100, reach: .network)
      if handoff { return pids.contains(opener) ? [] : [listener] }
      return [
        listener,
        ForeignListener(pid: 300, name: "exampled", port: 5100, reach: .network),
        ForeignListener(pid: 400, name: "other", port: 5200, reach: .thisMac),
      ]
    }

    var handoff = false
  }

  @Test func `the next reading finds a port passed to root under its old opener`() async {
    let sockets = Servers(opener: 201, handoff: true)
    let server = ProcessRecord.make(201, path: "/opt/bin/node")
    let root = ProcessRecord.make(210, path: "/usr/bin/exampled", user: 0)
    let sampler = SamplerDetailTests().sampler(
      [
        (71.2, [server]), (74.2, [server, root]), (77.3, [root]), (101.1, [root]),
        (101.3, [root]), (104.3, [root]),
      ], sockets: sockets)
    let shown: SampleDetail = [.profiles, .sockets, .foreignPorts]
    var holders: [[Int32]] = []
    for step in 0..<6 {
      let sample = await sampler.tick(shown)
      let list = PortList(facts: sample.facts, profiles: sample.profiles)
      holders.append(list.taken.filter { $0.port == 5100 }.map(\.pid))
      if step == 0 || step == 4 {
        sockets.answer.signal()
        await sampler.settle()
      }
    }
    #expect(holders == [[201], [201], [], [], [], [201]])
  }

  /// The server may have opened its own port or inherited it from a process that has ended.
  @Test(arguments: [Int32(201), 200])
  func `a late answer does not bring back a server seen only while waiting`(opener: Int32) async {
    let sockets = Servers(opener: opener)
    let other = ProcessRecord.make(300, path: "/usr/bin/exampled", user: 0)
    let server = ProcessRecord.make(201, path: "/opt/bin/node", startedAfter: 1)
    let sampler = SamplerDetailTests().sampler(
      [(0, [other]), (3, [other, server]), (6, [other]), (9, [other]), (27, [other])],
      sockets: sockets)
    let shown: SampleDetail = [.profiles, .sockets, .foreignPorts]
    var lists: [PortList] = []
    for step in 0..<5 {
      let sample = await sampler.tick(shown)
      lists.append(PortList(facts: sample.facts, profiles: sample.profiles))
      if step == 2 {
        sockets.answer.signal()
        await sampler.settle()
      }
    }
    #expect(lists.map(\.foreign) == [.reading, .reading, .reading, .read, .read])
    #expect(lists.map { $0.taken.map(\.pid) } == [[], [201], [], [300, 400], [300, 400]])
  }

  @Test func `a server seen only when the answer comes is gone by the next look`() async {
    let server = ForeignListener(pid: 201, name: "node", port: 5100, reach: .network)
    let other = ForeignListener(pid: 300, name: "exampled", port: 5200, reach: .network)
    let known = ForeignListener(pid: 100, name: "tool", port: 5300, reach: .network)
    let second = ForeignListener(pid: 201, name: "node", port: 5101, reach: .thisMac)
    var asked: [Int32] = []
    let answer = SystemSockets.identify([server, known, other, second], besides: [100]) { pid in
      asked.append(pid)
      return pid == 201 ? 501 : nil
    }
    #expect(asked == [201, 300])
    let sockets = DeclaredSockets(foreign: answer)
    let sampler = SamplerDetailTests().sampler([(0, []), (3, [])], sockets: sockets)
    let shown: SampleDetail = [.profiles, .sockets, .foreignPorts]
    _ = await sampler.tick(shown)
    await sampler.settle()
    let sample = await sampler.tick(shown)
    let list = PortList(facts: sample.facts, profiles: sample.profiles)
    #expect(list.state(of: 5100) == .free)
    #expect(list.taken.map(\.pid) == [300])
  }
}
