import AAMCore
import Testing

private struct FixedSource: ProcessSource {
  let processes: [ProcessRecord]

  func snapshot() -> Snapshot {
    Snapshot(takenAt: epoch, processes: processes)
  }
}

private struct FixedAdapter: HarnessAdapter {
  let harness: HarnessID
  let markerNames: Set<String> = []
  let rootPID: Int32

  func sessions(in snapshot: Snapshot) -> [Session] {
    snapshot.processes
      .filter { $0.pid == rootPID }
      .map { Session.make("s-\(rootPID)", root: $0, harness: harness) }
  }
}

/// Finds that some processes work for others than those that started them.
private struct GivingAdapter: HarnessAdapter {
  let harness = HarnessID.openCode
  let markerNames: Set<String> = []
  let parents: [Int32: Int32]

  func sessions(in snapshot: Snapshot) -> [Session] { [] }

  func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    HarnessReading(sessions: [], parents: parents)
  }
}

private struct GivingLinker: InducedLoadLinker {
  let given: [Int32: Int32]

  func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] { [] }
  func parents(in snapshot: Snapshot) -> [Int32: Int32] { given }
}

struct ObserverTests {
  let processes: [ProcessRecord] = [
    .make(100, path: "/opt/bin/claude"),
    .make(101, parent: 100, path: "/opt/bin/node"),
    .make(200, path: "/opt/bin/codex"),
    .make(300, path: "/usr/local/bin/other"),
  ]

  var observer: Observer {
    Observer(
      source: FixedSource(processes: processes),
      adapters: [
        FixedAdapter(harness: .claudeCode, rootPID: 100),
        FixedAdapter(harness: .codex, rootPID: 200),
      ])
  }

  @Test func `an observation holds the Sessions of every Harness and where each process belongs`() {
    let observation = observer.observe()

    #expect(observation.sessions.map(\.id.harness) == [.claudeCode, .codex])
    #expect(observation.inventory.projects.flatMap(\.sessions).count == 2)
    #expect(observation.inventory.unattributed.map(\.pid) == [300])
  }

  @Test func `the Session a process belongs to is found from any process in its tree`() {
    let inventory = observer.observe().inventory

    #expect(inventory.session(owning: 101)?.session.id.value == "s-100")
    #expect(inventory.session(owning: 100)?.session.id.value == "s-100")
    #expect(inventory.session(owning: 300) == nil)
  }

  @Test func `what the system started for a tool hangs below that tool`() {
    let observer = Observer(
      source: FixedSource(processes: processes + [.make(400, path: "/opt/bin/pty")]),
      adapters: [
        FixedAdapter(harness: .claudeCode, rootPID: 100), GivingAdapter(parents: [400: 200]),
      ],
      linkers: [GivingLinker(given: [300: 101, 400: 100])])

    let reading = observer.observe()

    // What an adapter found counts as well, and for more.
    #expect(reading.tree.parent(of: 300)?.pid == 101)
    #expect(reading.tree.parent(of: 400)?.pid == 200)
    #expect(reading.inventory.session(owning: 300)?.session.id.value == "s-100")
  }

  @Test func `a Session's memory is what its processes hold together, not their resident pages`()
    throws
  {
    let source = FixedSource(processes: [
      .make(100, path: "/opt/bin/claude", rss: 1_000, footprint: 400),
      .make(101, parent: 100, path: "/opt/bin/node", rss: 2_500, footprint: 900),
      // Of another user's process only the resident memory is known, so that is what counts.
      .make(102, parent: 100, path: "/usr/bin/sudo", rss: 70, user: 0),
    ])
    let observer = Observer(
      source: source, adapters: [FixedAdapter(harness: .claudeCode, rootPID: 100)])

    let group = try #require(observer.observe().inventory.session(owning: 100))

    #expect(group.memoryBytes == 1_370)
  }
}
