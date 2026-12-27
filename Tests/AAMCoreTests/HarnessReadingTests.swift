import AAMCore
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

  @Test func `an adapter gets what is remembered`() {
    var memory = Memory.empty
    memory.lineage[marked.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "theirs"), project: Project(root: "/work/alpha")
    )
    let observer = Observer(
      source: FixedSource(processes: [marked]), adapters: [Unsure(unknown: [:])])

    #expect(observer.observe(remembering: memory).unknownMarkers == ["ID": ["theirs"]])
  }
}
