import AAMCore
import Foundation
import Testing

/// What Memory knows about the work of processes. The windows are given with the load each
/// process had in them, where 1 makes it busy.
struct MemoryActivityTests {
  /// Runs since an hour before the app began to watch.
  let server = ProcessRecord.make(10, startedAfter: -3600)

  func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

  func look(_ seconds: TimeInterval, _ processes: ProcessRecord...) -> Snapshot {
    Snapshot(takenAt: at(seconds), processes: processes)
  }

  /// Memory of an app that takes its first look now.
  func firstLook(_ processes: ProcessRecord...) -> Memory {
    var memory = Memory.empty
    memory.watch(Snapshot(takenAt: epoch, processes: processes), after: nil, ownUser: 501)
    return memory
  }

  // MARK: Beginning to watch

  @Test(arguments: [-3600.0, -1, 0])
  func `at the first look everything is idle for at least no time, and nothing is working`(
    startedAfter: TimeInterval
  ) {
    let process = ProcessRecord.make(10, startedAfter: startedAfter)

    let memory = firstLook(process)

    #expect(memory.idleTime(of: process.key, now: at(0)) == .idle(since: at(0), exactly: false))
    #expect(memory.idleTime(of: process.key, now: at(60)) == .idle(since: at(0), exactly: false))
  }

  @Test func `a process that started since the last look counts as working for half a minute`() {
    let tool = ProcessRecord.make(20, startedAfter: 4)
    var memory = firstLook(server)

    memory.watch(look(5, server, tool), after: at(0), ownUser: 501)

    #expect(memory.idleTime(of: tool.key, now: at(5)) == .busy(since: nil))
    #expect(memory.idleTime(of: tool.key, now: at(34)) == .busy(since: nil))
    #expect(memory.idleTime(of: tool.key, now: at(35)) == .idle(since: at(5), exactly: true))
    #expect(memory.idleTime(of: server.key, now: at(5)) == .idle(since: at(0), exactly: false))
  }

  @Test func `the system lists a new process a moment late, and it is new all the same`() {
    let tool = ProcessRecord.make(20, startedAfter: -0.03)
    var memory = firstLook(server)

    memory.watch(look(5, server, tool), after: at(0), ownUser: 501)

    #expect(memory.idleTime(of: tool.key, now: at(5)) == .busy(since: nil))
  }

  @Test func `an older process seen for the first time is not taken for a new one`() {
    let late = ProcessRecord.make(20, startedAfter: -600)
    var memory = firstLook(server)

    memory.watch(look(5, server, late), after: at(0), ownUser: 501)

    #expect(memory.idleTime(of: late.key, now: at(5)) == .idle(since: at(5), exactly: false))
  }

  @Test func `every process of the user is watched, and none of anybody else`() {
    let daemon = ProcessRecord.make(20, user: 0, startedAfter: -3600)
    var memory = firstLook(server, daemon)
    #expect(Set(memory.activity.keys) == [server.key])

    memory.absorb(
      window(0, 10, [daemon.key: 50]), in: look(10, server, daemon), ownUser: 501)

    #expect(Set(memory.activity.keys) == [server.key])
    #expect(memory.idleTime(of: daemon.key, now: at(10)) == .notWatched)
  }

  // MARK: Windows

  func window(
    _ start: TimeInterval, _ end: TimeInterval, _ load: [ProcessRecord.Key: Double]
  ) -> ActivityWatch.Window {
    ActivityWatch.Window(start: at(start), end: at(end), awake: end - start, load: load)
  }

  /// Windows after one another in which the server had these loads, ten seconds each.
  func watched(_ loads: Double...) -> Memory {
    var memory = firstLook(server)
    for (index, load) in loads.enumerated() {
      let start = Double(index) * 10
      memory.absorb(
        window(start, start + 10, [server.key: load]), in: look(start + 10, server), ownUser: 501)
    }
    return memory
  }

  @Test func `a load of one is work, anything less is not`() {
    #expect(watched(1).idleTime(of: server.key, now: at(10)) == .busy(since: at(0)))
    #expect(
      watched(0.99).idleTime(of: server.key, now: at(10)) == .idle(since: at(0), exactly: false))
  }

  @Test func `a process is idle from the end of the last window it worked in`() {
    let memory = watched(0, 2, 0.5, 0, 0)

    #expect(memory.idleTime(of: server.key, now: at(50)) == .idle(since: at(20), exactly: true))
    #expect(memory.activityAsOf == at(50))
  }

  @Test func `work lasts from the first window without a break, and a quiet window ends it`() {
    #expect(watched(0, 3, 1, 7).idleTime(of: server.key, now: at(40)) == .busy(since: at(10)))
    // It worked ten seconds ago, so it may well go on. Since when, nobody can tell any more.
    #expect(watched(3, 3, 0.2).idleTime(of: server.key, now: at(30)) == .busy(since: nil))
    #expect(watched(3, 3, 0.2, 3).idleTime(of: server.key, now: at(40)) == .busy(since: at(30)))
  }

  @Test func `a process that works from its start does so since it started`() {
    let tool = ProcessRecord.make(20, startedAfter: 4)
    var memory = firstLook(server)

    memory.absorb(window(0, 10, [tool.key: 5]), in: look(10, server, tool), ownUser: 501)

    #expect(memory.idleTime(of: tool.key, now: at(10)) == .busy(since: at(4)))
  }

  @Test func `what no longer runs is forgotten`() {
    let tool = ProcessRecord.make(20, startedAfter: -60)
    var memory = firstLook(server, tool)
    let successor = ProcessRecord.make(20, startedAfter: 4)

    memory.absorb(window(0, 10, [:]), in: look(10, server, successor), ownUser: 501)

    #expect(Set(memory.activity.keys) == [server.key, successor.key])
    #expect(memory.idleTime(of: tool.key, now: at(10)) == .notWatched)
  }

  @Test func `a clock that was set back leaves nothing working in the future`() {
    var memory = watched(3)

    // The clock lost an hour while the Mac was awake for ten seconds.
    memory.absorb(
      ActivityWatch.Window(start: at(10), end: at(-3580), awake: 10, load: [:]),
      in: look(-3580, server), ownUser: 501)

    #expect(
      memory.idleTime(of: server.key, now: at(-3000)) == .idle(since: at(-3580), exactly: true))
  }

  // MARK: What a process is used to

  func quiet(_ memory: Memory) -> Double? {
    memory.activity[server.key]?.quiet.map { ($0 * 1e9).rounded() / 1e9 }
  }

  @Test func `the usual load of a process is a moving average of its quiet windows`() {
    #expect(quiet(firstLook(server)) == nil)
    #expect(quiet(watched(0.4)) == 0.4)
    #expect(quiet(watched(0.4, 0.6)) == 0.42)
    // Nothing is a load like any other: a first window without any must not be passed over.
    #expect(quiet(watched(0, 0.6)) == 0.06)
  }

  @Test func `windows of work and long windows say nothing about the usual load`() {
    #expect(quiet(watched(0.4, 5, 0.6)) == 0.42)

    var memory = watched(0.4)
    memory.absorb(window(10, 71, [server.key: 0.2]), in: look(71, server), ownUser: 501)
    #expect(quiet(memory) == 0.4)
  }

  @Test func `the window a process started in says nothing about its usual load`() {
    let tool = ProcessRecord.make(20, startedAfter: 4)
    var memory = firstLook(server)

    memory.absorb(window(0, 10, [tool.key: 0.8]), in: look(10, server, tool), ownUser: 501)
    #expect(memory.activity[tool.key]?.quiet == nil)

    memory.absorb(window(10, 20, [tool.key: 0.1]), in: look(20, server, tool), ownUser: 501)
    #expect(memory.activity[tool.key]?.quiet == 0.1)
  }
}
