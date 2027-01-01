import AAMCore
import Foundation
import Testing

/// One Session can mark its processes with many values: a new one for each agent it starts. What it
/// marked must be found by all of them, while it lives and after it ended.
struct MemoryMarkersTests {
  let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)

  func session(_ id: String = "s1", markers: [String: Set<String>]) -> Session {
    .make(id, root: root, markers: markers)
  }

  /// A process with this marker that no longer hangs below any Session.
  func detached(_ value: String) -> ProcessRecord {
    .make(300, path: "/opt/bin/node", cwd: "/work/alpha", markers: ["ID": value])
  }

  /// Somebody looks and finds these Sessions, and as many seconds have passed since the epoch.
  @discardableResult
  func look(
    _ memory: inout Memory, after seconds: TimeInterval, finding sessions: Session...,
    and processes: [ProcessRecord] = []
  ) -> Inventory {
    let snapshot = Snapshot(
      takenAt: epoch.addingTimeInterval(seconds),
      processes: (sessions.isEmpty ? [] : [root]) + processes)
    let inventory = Attributor().inventory(of: snapshot, sessions: sessions, memory: memory)
    memory.absorb(Reading(snapshot: snapshot, sessions: sessions, inventory: inventory))
    return inventory
  }

  @Test func `a process carries one of the values its Session claims, and belongs to it`() throws {
    var memory = Memory.empty

    let inventory = look(
      &memory, after: 0, finding: session(markers: ["ID": ["s1", "agent-1"]]),
      and: [detached("agent-1")])

    let found = try #require(inventory.session(owning: 300))
    #expect(found.session.id.value == "s1")
    #expect(found.processes.last?.evidence == .tagged)
  }

  @Test func `what a Session claimed once stays its own for as long as it lives`() throws {
    var memory = Memory.empty
    let id = session(markers: [:]).id
    look(&memory, after: 0, finding: session(markers: ["ID": ["s1", "agent-1"]]))
    look(&memory, after: 10, finding: session(markers: ["ID": ["s1", "agent-2"], "MORE": ["m"]]))
    #expect(
      memory.sessions[id]?.markers == ["ID": ["s1", "agent-1", "agent-2"], "MORE": ["m"]])

    // Nobody claims the first agent any more, yet nobody else can have started this process.
    let inventory = look(
      &memory, after: 20, finding: session(markers: ["ID": ["s1"]]), and: [detached("agent-1")])

    let found = try #require(inventory.session(owning: 300))
    #expect(found.session.id == id)
    #expect(found.processes.last?.evidence == .tagged)
    #expect(inventory.projects.flatMap(\.loose).isEmpty)
  }

  @Test(arguments: ["s1", "agent-1", "agent-2"])
  func `after its end a Session is known by every value it ever claimed`(value: String) throws {
    var memory = Memory.empty
    look(&memory, after: 0, finding: session(markers: ["ID": ["s1", "agent-1"]]))
    look(&memory, after: 10, finding: session(markers: ["ID": ["s1", "agent-2"]]))
    look(&memory, after: 20)

    let left = try #require(
      look(&memory, after: 30, and: [detached(value)]).projects.first?.loose.first)

    #expect(left.isOrphan)
    #expect(left.formerSession?.value == "s1")
  }

  @Test func `a marker several Sessions ended with belongs to the one that ended last`() {
    var memory = Memory.empty
    var processes: [ProcessRecord] = []
    // The order in which Sessions are remembered is up to chance, so one marker proves nothing.
    for number in Int32(0)..<20 {
      for (id, end) in [("first", 10.0), ("last", 30), ("second", 20)] {
        memory.sessions[SessionID(harness: .claudeCode, value: "\(id)-\(number)")] =
          Memory.PastSession(
            project: Project(root: "/work/alpha"), title: nil, markers: ["ID": ["\(number)"]],
            lastSeenAt: epoch, endedAt: epoch.addingTimeInterval(end))
      }
      processes.append(.make(300 + number, markers: ["ID": "\(number)"]))
    }

    let left = look(&memory, after: 60, and: processes).projects.flatMap(\.loose)

    #expect(left.map(\.formerSession?.value) == (0..<20).map { "last-\($0)" })
  }

  @Test func `a process with the markers of two Sessions does not change hands`() {
    let other = ProcessRecord.make(200, path: "/opt/bin/other", terminal: true)
    let sessions = [
      session(markers: ["OUTER": ["o"]]), .make("s2", root: other, markers: ["INNER": ["i"]]),
    ]
    let processes = (Int32(0)..<20).map {
      ProcessRecord.make(300 + $0, markers: ["OUTER": "o", "INNER": "i"])
    }

    let inventory = Attributor().inventory(
      of: Snapshot(takenAt: epoch, processes: [root, other] + processes), sessions: sessions)

    #expect(Set(processes.map { inventory.session(owning: $0.pid)?.id.value }) == ["s2"])
  }

  @Test func `a Session under a new identifier is still known by what it claimed before`() throws {
    var memory = Memory.empty
    look(&memory, after: 0, finding: session(markers: ["ID": ["s1", "agent-1"]]))
    look(&memory, after: 10, finding: session("s2", markers: ["ID": ["s2"]]))

    let inventory = look(
      &memory, after: 20, finding: session("s2", markers: ["ID": ["s2"]]),
      and: [detached("agent-1")])

    #expect(memory.sessions.keys.map(\.value) == ["s2"])
    #expect(memory.sessions.values.first?.markers == ["ID": ["s1", "s2", "agent-1"]])
    #expect(inventory.session(owning: 300)?.session.id.value == "s2")
  }
}
