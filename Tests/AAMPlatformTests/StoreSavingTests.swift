import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

private func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

private let alpha = Project(root: "/work/alpha")

private func id(_ number: Int) -> SessionID { SessionID(harness: .claudeCode, value: "s\(number)") }

private func session(title: String? = nil, seen: TimeInterval = 0) -> Memory.PastSession {
  Memory.PastSession(
    project: alpha, title: title, markers: ["ID": ["s"]], lastSeenAt: at(seen), endedAt: nil)
}

/// A process that started at the epoch.
private func key(_ pid: Int32) -> ProcessRecord.Key {
  ProcessRecord.Key(pid: pid, startedAt: epoch)
}

/// Memory of so many Sessions, each with one process that has done nothing since the epoch.
private func memory(sessions count: Int = 3) -> Memory {
  var memory = Memory.empty
  for number in 0..<count {
    let process = key(Int32(100 + number))
    memory.sessions[id(number)] = session()
    memory.lineage[process] = Memory.Lineage(session: id(number), project: alpha)
    memory.activity[process] = Memory.Activity(
      lastBusyAt: epoch, isExact: true, quiet: 0.1, cpu: .seconds(10), disk: 5_000_000)
  }
  memory.activityAsOf = at(180)
  memory.activityAwake = .seconds(1000)
  return memory
}

/// What reaches the file when memory is saved again and again.
struct StoreSavingTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  // MARK: Only what changed

  @Test func `what has not changed is not written again, and nobody has to wait for it`() throws {
    let store = try Store(url: url)
    try store.save(memory(), now: at(180))
    let counter = try WriteCounter(url)
    let other = try Database(url: url)

    // Somebody else is writing all the while.
    try other.transaction(.writing) {
      try store.save(memory(), now: at(360))
    }

    #expect(try counter.take() == [:])
    // The same goes for whoever loaded it.
    let reader = try Store(url: url)
    try reader.save(reader.loadMemory(), now: at(360))
    #expect(try counter.take() == [:])
  }

  @Test func `of a thousand Sessions, the one that changed is written`() throws {
    let store = try Store(url: url)
    var memory = memory(sessions: 1000)
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)

    let changes: [(inout Memory.PastSession) -> Void] = [
      { $0.title = "Fix login" }, { $0.project = Project(root: "/work/beta") },
      { $0.markers["ID"] = ["other"] }, { $0.endedAt = epoch.addingTimeInterval(300) },
    ]
    for change in changes {
      change(&memory.sessions[id(500), default: session()])
      try store.save(memory, now: at(360))
      #expect(try counter.take() == ["sessions": 1])
    }
    memory.sessions[id(1000)] = session()
    memory.sessions[id(3)] = nil
    try store.save(memory, now: at(540))

    #expect(try counter.take() == ["sessions": 2])
    #expect(try Store(url: url).loadMemory() == memory)
  }

  @Test func `that a Session was seen again is written every ten minutes at most`() throws {
    let store = try Store(url: url)
    var memory = memory(sessions: 1)
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)
    func saved(seen seconds: TimeInterval) throws -> [String: Int] {
      memory.sessions[id(0)]?.lastSeenAt = at(seconds)
      try store.save(memory, now: at(seconds))
      return try counter.take()
    }

    #expect(try saved(seen: 180) == [:])
    #expect(try saved(seen: 590) == [:])
    #expect(try saved(seen: 600) == ["sessions": 1])
    #expect(try Store(url: url).loadMemory() == memory)
    #expect(try saved(seen: 1190) == [:])
    // The clock was set back.
    #expect(try saved(seen: -60) == ["sessions": 1])
  }

  @Test(arguments: [(0.0, false), (59.9, false), (60, true), (-0.1, false), (-3600, true)])
  func `a process is remembered once it has run for a minute`(age: Double, isSaved: Bool) throws {
    let memory = memory(sessions: 1)

    try Store(url: url).save(memory, now: at(age))

    // Just below zero is a process that started while the others were being listed. Far below it
    // is what a clock that was set back has put in the future.
    let loaded = try Store(url: url).loadMemory()
    #expect(loaded.lineage.count == (isSaved ? 1 : 0))
    #expect(loaded.activity.count == (isSaved ? 1 : 0))
    #expect(loaded.sessions.count == 1)
  }

  @Test func `a process that was too young is written as soon as it is old enough`() throws {
    let store = try Store(url: url)
    try store.save(memory(), now: at(30))

    try store.save(memory(), now: at(210))

    #expect(try Store(url: url).loadMemory() == memory())
  }

  @Test func `what ended is dropped, and each of its rows is written once`() throws {
    let store = try Store(url: url)
    var memory = memory(sessions: 1000)
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)

    memory.lineage[key(200)] = nil
    memory.activity[key(200)] = nil
    memory.activity[key(201)] = nil
    try store.save(memory, now: at(360))

    #expect(try counter.take() == ["lineage": 1, "activity": 2])
    #expect(try Store(url: url).loadMemory() == memory)
  }

  // MARK: Activity

  /// A change to what is known about a process, and whether that is worth a row.
  struct ActivityChange: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let isWritten: Bool
    let apply: @Sendable (inout Memory.Activity) -> Void

    init(
      _ name: String, _ isWritten: Bool,
      _ apply: @escaping @Sendable (inout Memory.Activity) -> Void
    ) {
      (testDescription, self.isWritten, self.apply) = (name, isWritten, apply)
    }
  }

  @Test(arguments: [
    ActivityChange("it worked", true) { $0.lastBusyAt += 180 },
    ActivityChange("nobody knows any more when it worked", true) { $0.isExact = false },
    ActivityChange("it began to work", true) { $0.busySince = epoch },
    ActivityChange("it has settled", true) { $0.settled = .init(bytes: 1, at: epoch) },
    ActivityChange("a little less than 0.1 s of CPU time", false) { $0.cpu += .milliseconds(99) },
    ActivityChange("0.1 s of CPU time", true) { $0.cpu += .milliseconds(100) },
    ActivityChange("less CPU time than before", true) { $0.cpu -= .milliseconds(1) },
    ActivityChange("a little less than 100 kB", false) { $0.disk += 99_999 },
    ActivityChange("100 kB", true) { $0.disk += 100_000 },
    ActivityChange("fewer bytes than before", true) { $0.disk -= 1 },
    ActivityChange("about its usual load", false) { $0.quiet = 0.105 },
    ActivityChange("another usual load", true) { $0.quiet = 0.08 },
    ActivityChange("no usual load any more", true) { $0.quiet = nil },
  ])
  func `a process is written when what is known about it changed`(change: ActivityChange) throws {
    let store = try Store(url: url)
    var memory = memory(sessions: 10)
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)

    change.apply(&memory.activity[key(104)]!)
    try store.save(memory, now: at(360))

    #expect(try counter.take() == (change.isWritten ? ["activity": 1] : [:]))
  }

  @Test func `small amounts of work add up until they are worth a row`() throws {
    let store = try Store(url: url)
    var memory = memory()
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)

    var written: [Int?] = []
    for _ in 0..<4 {
      memory.activity[key(100)]?.cpu += .milliseconds(40)
      try store.save(memory, now: at(360))
      written.append(try counter.take()["activity"])
    }

    #expect(written == [nil, nil, 1, nil])
  }

  @Test func `when activity was judged is written, though nobody worked`() throws {
    let store = try Store(url: url)
    var memory = memory()
    try store.save(memory, now: at(180))
    let counter = try WriteCounter(url)

    memory.activityAsOf = at(360)
    memory.activityAwake = .seconds(1180)
    try store.save(memory, now: at(360))

    #expect(try counter.take() == ["meta": 2])
    #expect(try Store(url: url).loadMemory() == memory)
  }

  // MARK: Until it is on the disk

  @Test func `what is saved is on the disk when saving is over, should the Mac freeze then`() throws
  {
    let store = try Store(url: url)

    // Left alone, the SQLite in macOS answers 1 for a file with a log: the system writes it when
    // it gets to it.
    let full: Int64 = 2
    #expect(try store.locked { try $0.rows("PRAGMA synchronous") { $0.integer(0) } } == [full])
    // An ordinary `fsync` leaves it to macOS when it writes down how long the log has become.
    #expect(try store.locked { try $0.rows("PRAGMA fullfsync") { $0.integer(0) } } == [1])
  }

  // MARK: More than one connection

  @Test func `a save that failed is made up for by the next one`() throws {
    let store = try Store(url: url)
    try store.save(memory(sessions: 1), now: at(180))
    let other = try Database(url: url)
    try other.execute(
      """
      CREATE TRIGGER refusal BEFORE INSERT ON activity
      BEGIN SELECT RAISE(ABORT, 'not now'); END
      """)

    #expect(throws: StoreError.self) { try store.save(memory(), now: at(360)) }
    #expect(try Store(url: url).loadMemory() == memory(sessions: 1))
    try other.execute("DROP TRIGGER refusal")
    try store.save(memory(), now: at(540))

    #expect(try Store(url: url).loadMemory() == memory())
  }

  @Test func `the app and the command line tool do not undo what the other one saved`() throws {
    let (app, tool) = (try Store(url: url), try Store(url: url))
    var watched = memory(sessions: 2)
    try app.save(watched, now: at(180))
    var looked = try tool.loadMemory()

    // Each finds a Session of its own, and the app learns something about one both know.
    watched.sessions[id(10)] = session(title: "Found by the app")
    watched.sessions[id(0)]?.title = "Fix login"
    try app.save(watched, now: at(360))
    looked.sessions[id(20)] = session(title: "Found by the tool")
    looked.lineage[key(20)] = Memory.Lineage(session: id(20), project: alpha)
    try tool.save(looked, includingActivity: false, now: at(361))
    watched.sessions[id(1)]?.title = "Import job"
    try app.save(watched, now: at(540))

    let titles = try Store(url: url).loadMemory().sessions.mapValues(\.title)
    #expect(
      titles == [
        id(0): "Fix login", id(1): "Import job", id(10): "Found by the app",
        id(20): "Found by the tool",
      ])
  }

  @Test func `two connections that write at the same moment lose nothing`() throws {
    let url = url
    let (first, second) = (try Store(url: url), try Store(url: url))
    let failures = Mutex<[String]>([])

    DispatchQueue.concurrentPerform(iterations: 2) { writer in
      var memory = Memory.empty
      do {
        for number in 0..<40 {
          memory.sessions[id(1000 * writer + number)] = session()
          try (writer == 0 ? first : second).save(memory, includingActivity: writer == 0)
        }
      } catch {
        failures.withLock { $0.append("\(error)") }
      }
    }

    #expect(failures.withLock { $0 } == [])
    #expect(try Store(url: url).loadMemory().sessions.count == 80)
  }

  @Test func `what is loaded is from one moment, though somebody writes meanwhile`() throws {
    let url = url
    let (writer, reader) = (try Store(url: url), try Store(url: url))
    // The only Session is another one after each save, and the only process belongs to it.
    @Sendable func moment(_ number: Int) -> Memory {
      var memory = Memory.empty
      memory.sessions[id(number)] = session()
      memory.lineage[key(1)] = Memory.Lineage(session: id(number), project: alpha)
      return memory
    }
    try writer.save(moment(0), now: at(180))
    let isDone = Mutex(false)
    let torn = Mutex(0)

    DispatchQueue.concurrentPerform(iterations: 2) { part in
      if part == 0 {
        for number in 1..<400 { try? writer.save(moment(number), now: at(180)) }
        isDone.withLock { $0 = true }
      } else {
        while !isDone.withLock({ $0 }) {
          guard let memory = try? reader.loadMemory() else { continue }
          if Set(memory.lineage.values.map(\.session)) != Set(memory.sessions.keys) {
            torn.withLock { $0 += 1 }
          }
        }
      }
    }

    #expect(torn.withLock { $0 } == 0)
  }

  @Test func `a report names Sessions the app has not seen, and they stay in the file`() throws {
    let (app, tool) = (try Store(url: url), try Store(url: url))
    try app.save(memory(sessions: 1), now: at(180))
    var looked = Memory.empty
    looked.sessions[id(7)] = session(title: "Seen by the tool alone")
    try tool.save(looked, includingActivity: false, now: at(181))
    try app.record([
      HistoryBucket(
        minute: epoch, project: alpha, session: id(7), kind: .testRunner, cpuSeconds: 5,
        peakResidentBytes: 1, peakMemoryBytes: 1)
    ])

    let report = try app.usageReport(since: epoch)
    try app.save(memory(sessions: 1), now: at(360))

    #expect(report.rows.map(\.title) == ["Seen by the tool alone"])
    #expect(try Set(Store(url: url).loadMemory().sessions.keys) == [id(0), id(7)])
  }

  // MARK: What nobody needs any more

  @Test func `processes only the command line tool knew are dropped when the app prunes`() throws {
    let (app, tool) = (try Store(url: url), try Store(url: url))
    try app.save(memory(sessions: 2), now: at(180))
    var looked = try tool.loadMemory()
    looked.lineage[key(20)] = Memory.Lineage(session: id(0), project: alpha)
    try tool.save(looked, includingActivity: false, now: at(181))
    // Whoever has neither loaded nor saved anything knows nothing, not even what is unknown.
    try Store(url: url).prune(before: at(-3600))
    #expect(try Store(url: url).loadMemory().lineage.count == 3)

    try app.prune(before: at(-3600))

    #expect(try Store(url: url).loadMemory() == memory(sessions: 2))
  }

  @Test func `what version 0.1.1 left without totals is dropped when the app prunes`() throws {
    let app = try Store(url: url)
    let other = try Database(url: url)
    try other.execute("INSERT INTO activity (pid, started_at, last_busy_at) VALUES (1, 2, 3)")
    try app.save(memory(sessions: 2), now: at(180))
    func rows() throws -> Int64? {
      try other.rows("SELECT count(*) FROM activity") { $0.integer(0) }.first
    }
    #expect(try rows() == 3)

    try app.prune(before: at(-3600))

    #expect(try rows() == 2)
  }
}
