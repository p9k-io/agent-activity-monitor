import AAMCore
import Foundation
import Testing

/// What an adapter says besides which Sessions there are.
struct HarnessReadingTests {
  struct FixedSource: ProcessSource {
    let processes: [ProcessRecord]
    func snapshot() -> Snapshot { Snapshot(takenAt: epoch, processes: processes) }
  }

  /// Knows only its Sessions, like most adapters.
  struct Simple: HarnessAdapter {
    let harness = HarnessID.claudeCode
    let markerNames: Set<String> = ["ID"]
    var found: [Session] = []

    func sessions(in snapshot: Snapshot) -> [Session] { found }
  }

  /// Cannot place some markers, and tells what it was given to remember.
  struct Unsure: HarnessAdapter {
    let harness = HarnessID.openCode
    let markerNames: Set<String> = ["ID"]
    var found: [Session] = []
    let unknown: [String: Set<String>]

    func sessions(in snapshot: Snapshot) -> [Session] {
      read(snapshot, remembering: .empty).sessions
    }

    func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
      let remembered = Set(memory.lineage.values.map(\.session.value))
      return HarnessReading(
        sessions: found,
        unknownMarkers: unknown.union(remembered.isEmpty ? [:] : ["ID": remembered]))
    }
  }

  let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)
  let marked = ProcessRecord.make(300, cwd: "/work/alpha", markers: ["ID": "theirs"])

  @Test func `an adapter that says nothing else reads its Sessions`() {
    let session = Session.make("s1", root: root)
    let adapter: any HarnessAdapter = Simple(found: [session])

    let reading = adapter.read(Snapshot(takenAt: epoch, processes: [root]), remembering: .empty)

    #expect(reading == HarnessReading(sessions: [session]))
    #expect(reading.engines.isEmpty && reading.tools.isEmpty && reading.unknownMarkers.isEmpty)
  }

  @Test func `what no adapter can place is put together, without what a live Session claims`() {
    let live = Session.make("s1", root: root, markers: ["ID": ["mine"], "OTHER": ["m"]])
    let observer = Observer(
      source: FixedSource(processes: [root, marked]),
      adapters: [
        Simple(found: [live]), Unsure(unknown: ["ID": ["mine", "theirs"], "OTHER": ["m"]]),
        Unsure(unknown: ["ID": ["nobody's"], "MORE": ["x"]]),
      ])

    let reading = observer.observe()

    #expect(reading.unknownMarkers == ["ID": ["theirs", "nobody's"], "MORE": ["x"]])
    #expect(reading.inventory.projects.flatMap(\.loose).map(\.isOwnerUnknown) == [true])
  }

  @Test func `what a live Session gave up may be anybody's again once another one had it`() throws {
    let live = Session.make("s1", root: root)
    var memory = Memory.empty
    func remember(_ id: SessionID, endedAt: Date?) {
      memory.sessions[id] = Memory.PastSession(
        project: live.project, title: nil, markers: ["ID": ["theirs"]], lastSeenAt: epoch,
        endedAt: endedAt)
    }
    let observer = Observer(
      source: FixedSource(processes: [root, marked]),
      adapters: [Simple(found: [live]), Unsure(unknown: ["ID": ["theirs"]])])

    // It no longer names everything it has started. That is its own all the same.
    remember(live.id, endedAt: nil)
    let before = observer.observe(remembering: memory)
    #expect(before.unknownMarkers == [:])
    #expect(before.inventory.session(owning: 300)?.id == live.id)

    // Another one ended with it, and may go on where nobody can tell.
    remember(SessionID(harness: .openCode, value: "theirs"), endedAt: epoch)
    let after = observer.observe(remembering: memory)
    #expect(after.unknownMarkers == ["ID": ["theirs"]])
    let left = try #require(after.inventory.projects.flatMap(\.loose).first)
    #expect(left.process.pid == 300)
    #expect(left.isOwnerUnknown && !left.isOrphan)
  }

  @Test func `an adapter gets what is remembered`() {
    var memory = Memory.empty
    memory.lineage[marked.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "theirs"), project: Project(root: "/work/alpha")
    )
    let observer = Observer(
      source: FixedSource(processes: [marked]), adapters: [Unsure(unknown: [:])])

    #expect(observer.observe(remembering: memory).unknownMarkers == ["ID": ["theirs"]])
  }

  // MARK: Engines and tools

  /// Has an answer ready.
  struct Prepared: HarnessAdapter {
    let harness = HarnessID.openCode
    let markerNames: Set<String> = []
    let answer: HarnessReading

    func sessions(in snapshot: Snapshot) -> [Session] { answer.sessions }
    func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading { answer }
  }

  /// Takes every `claude` it is shown for the root of a Session.
  struct Eager: HarnessAdapter {
    let harness = HarnessID.claudeCode
    let markerNames: Set<String> = []

    func sessions(in snapshot: Snapshot) -> [Session] {
      snapshot.processes.filter { $0.name == "claude" }.map { .make("s-\($0.pid)", root: $0) }
    }
  }

  /// Claims to be where every Session is that it is asked about.
  struct Everywhere: HostAdapter {
    func refine(
      _ places: [SessionID: HostPlace], sessions: [Session]
    ) -> [SessionID: HostPlace] {
      sessions.reduce(into: places) {
        $0[$1.id] = HostPlace(host: "Example", hostPID: 1, location: nil, reference: [:])
      }
    }

    func show(_ place: HostPlace) -> Bool { false }
  }

  let terminal = ProcessRecord.make(
    10, path: "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal")
  let window = ProcessRecord.make(20, parent: 10, path: "/opt/bin/opencode", terminal: true)
  let service = ProcessRecord.make(30, parent: 20, path: "/opt/bin/opencode")
  let tool = ProcessRecord.make(31, parent: 30, path: "/opt/bin/claude")
  /// The Session of the window, and one that runs in the engine alone.
  var serving: HarnessReading {
    HarnessReading(
      sessions: [
        .make("ses_a", root: window, harness: .openCode),
        .make(
          "ses_b", root: service, harness: .openCode, ownsRoot: false, branches: [tool],
          engines: [service]),
      ],
      engines: [Engine(root: service.key, harness: .openCode, comesBack: true)],
      tools: [tool.key])
  }

  func observer(hosts: [any HostAdapter] = []) -> Observer {
    Observer(
      source: FixedSource(processes: [terminal, window, service, tool, root]),
      adapters: [Prepared(answer: serving), Eager()], hosts: hosts)
  }

  @Test func `what one adapter knows for a tool is no Session to those after it`() {
    let reading = observer().observe()

    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b", "s-100"])
    #expect(reading.inventory.session(owning: 31)?.id.value == "ses_b")
    // It still runs, and whoever asks what runs is told so.
    #expect(reading.snapshot.processes.count == 5)
  }

  @Test func `an engine is cut off from the window that started it, whoever asks`() {
    let reading = observer().observe()

    #expect(reading.engines.map(\.engine) == serving.engines)
    #expect(reading.engines.first?.processes.map(\.process.pid) == [30])
    #expect(reading.tree.descendants(of: 20).isEmpty)
    #expect(reading.tree.descendants(of: 30).map(\.pid) == [31])
  }

  @Test func `nobody looks for the terminal of a Session without a window`() {
    let shown = SessionID(harness: .openCode, value: "ses_a")

    #expect(observer().observe().places.mapValues(\.host) == [shown: "Example Terminal"])
    #expect(
      Set(observer(hosts: [Everywhere()]).observe().places.keys)
        == [shown, SessionID(harness: .claudeCode, value: "s-100")])
  }
}
