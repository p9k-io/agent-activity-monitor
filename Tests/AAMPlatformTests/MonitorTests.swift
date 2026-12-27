import AAMCore
import AAMPlatform
import Foundation
import Testing

private struct ListedSource: ProcessSource {
  let processes: [ProcessRecord]
  let after: TimeInterval
  /// What somebody else does while the processes are listed.
  let meanwhile: @Sendable () -> Void

  func snapshot() -> Snapshot {
    meanwhile()
    return Snapshot(takenAt: epoch.addingTimeInterval(after), processes: processes)
  }
}

struct MonitorTests {
  let scratch: TemporaryDirectory
  let url: URL
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  let child = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node")

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  func monitor(
    _ processes: [ProcessRecord], after: TimeInterval = 0, store: Store?,
    meanwhile: @escaping @Sendable () -> Void = {}
  ) -> Monitor {
    Monitor(
      observer: Observer(
        source: ListedSource(processes: processes, after: after, meanwhile: meanwhile),
        adapters: [ClaudeLike()]),
      store: store, ownUser: 501)
  }

  @Test func `a process that outlives its Session is an Orphan on a later look`() throws {
    _ = monitor([root, child], after: 60, store: try Store(url: url)).look()
    let reparented = ProcessRecord.make(101, parent: 1, path: "/opt/bin/node")

    // A new connection, as when the command line tool runs again.
    let later = monitor([reparented], after: 300, store: try Store(url: url)).look()

    let orphan = try #require(later.observation.inventory.projects.first?.loose.first)
    #expect(orphan.isOrphan)
    #expect(orphan.formerSession == SessionID(harness: .claudeCode, value: "s-100"))
    #expect(orphan.evidence == .remembered)
  }

  @Test func `a process is remembered from the first look that finds it a minute old`() throws {
    let store = try Store(url: url)

    _ = monitor([root, child], after: 59, store: store).look()
    let early = try store.loadMemory()
    _ = monitor([root, child], after: 60, store: store).look()

    #expect(early.lineage.isEmpty)
    #expect(early.sessions.count == 1)
    #expect(try Set(store.loadMemory().lineage.keys) == [root.key, child.key])
  }

  @Test func `the end of a Session is remembered from the look that missed it`() throws {
    _ = monitor([root, child], store: try Store(url: url)).look()

    let later = monitor([child], after: 300, store: try Store(url: url)).look()

    let session = SessionID(harness: .claudeCode, value: "s-100")
    #expect(later.memory.sessions[session]?.endedAt == epoch.addingTimeInterval(300))
  }

  @Test func `usage is measured only by a look that follows another`() {
    let first = monitor([root, child], store: nil).look()
    let second = monitor([root, child], after: 5, store: nil).look(after: first.observation)

    #expect(first.usage == nil)
    #expect(second.usage != nil)
  }

  /// The child after it computed for a tenth of a second.
  let working = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/node", cpu: .milliseconds(100))

  @Test func `what works from one look to the next is working, and of the rest nothing is known`() {
    let first = monitor([root, child], store: nil).look()

    let second = monitor([root, working], after: 1, store: nil).look(after: first.observation)

    let now = second.observation.snapshot.takenAt
    #expect(first.memory.idleTime(of: child.key, now: epoch) == .notWatched)
    #expect(second.memory.idleTime(of: child.key, now: now) == .busy(since: nil))
    #expect(second.memory.idleTime(of: root.key, now: now) == .notWatched)
  }

  /// What the app saved about the child at the epoch: it had done nothing for three hours.
  var saved: Memory {
    var memory = Memory.empty
    memory.activity[child.key] = Memory.Activity(
      lastBusyAt: epoch.addingTimeInterval(-3 * 3600), isExact: false)
    memory.activityAsOf = epoch
    return memory
  }

  @Test func `what the app saves about activity while somebody looks is not overwritten`() throws {
    let (store, app) = (try Store(url: url), try Store(url: url))
    try app.save(saved)
    let first = monitor([root, child], after: 60, store: store).look()
    var changed = saved
    changed.activity[child.key]?.lastBusyAt = epoch.addingTimeInterval(55)
    changed.activityAsOf = epoch.addingTimeInterval(55)

    let newer = changed
    _ = monitor([root, working], after: 61, store: store, meanwhile: { try? app.save(newer) })
      .look(after: first.observation)

    let kept = try store.loadMemory()
    #expect(kept.activity == newer.activity)
    #expect(kept.activityAsOf == newer.activityAsOf)
    #expect(kept.sessions.count == 1)
  }

  @Test func `a process is not taken for idle when nobody can tell what it did since the save`()
    throws
  {
    let store = try Store(url: url)
    try store.save(saved)

    let look = monitor([root, child], after: 60, store: store).look()

    #expect(
      look.memory.idleTime(of: child.key, now: epoch.addingTimeInterval(60)) == .notWatched)
  }

  @Test func `what worked since the app saved is not idle for the command line, the rest still is`()
    throws
  {
    let (app, tool) = (try Store(url: url), try Store(url: url))
    var saved = saved
    saved.activity[root.key] = saved.activity[child.key]
    saved.activityAwake = .seconds(epoch.timeIntervalSinceReferenceDate)
    try app.save(saved)
    let computed = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node", cpu: .seconds(3))

    let look = monitor([root, computed], after: 180, store: tool).look()

    let now = epoch.addingTimeInterval(180)
    #expect(look.memory.idleTime(of: computed.key, now: now) == .idle(since: now, exactly: false))
    #expect(
      look.memory.idleTime(of: root.key, now: now)
        == .idle(since: epoch.addingTimeInterval(-3 * 3600), exactly: false))
  }

  @Test func `without a store a look still sorts what it sees`() {
    let look = monitor([root, child], store: nil).look()

    #expect(look.observation.inventory.projects.first?.sessions.first?.processes.count == 2)
    #expect(look.memory.sessions.count == 1)
  }
}
