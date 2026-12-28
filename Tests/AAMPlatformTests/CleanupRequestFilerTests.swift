import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Filing a request writes one row to a scratch store. Nothing is ever ended.
struct CleanupRequestFilerTests {
  let scratch: TemporaryDirectory
  let store: Store
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  let server = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node")
  let asker = ProcessRecord.make(102, parent: 100, path: "/opt/bin/aam")
  let stranger = ProcessRecord.make(900, path: "/usr/libexec/other", cwd: nil)

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
  }

  var reading: Reading {
    Observer(
      source: ScriptedSource([.of(root, server, asker, stranger)]), adapters: [ClaudeLike()]
    ).observe()
  }

  func filer() -> CleanupRequestFiler {
    CleanupRequestFiler(store: store, ownUser: 501)
  }

  @Test func `a request is stored as pending, with the Session the caller runs in`() throws {
    let filed = try filer().file(
      pids: [101], reason: "not needed", in: reading, caller: 102, now: epoch)

    #expect(filed.request.targets == [server.key])
    #expect(filed.request.requester == SessionID(harness: .claudeCode, value: "s-100"))
    #expect(filed.request.engine == nil)
    #expect(filed.request.reason == "not needed")
    #expect(filed.request.createdAt == epoch)
    #expect(filed.request.status == .pending)
    #expect(filed.refused.isEmpty)
    #expect(try store.requests() == [filed.request])
  }

  @Test func `a caller outside every Session files a request that names no Session`() throws {
    let filed = try filer().file(pids: [101], reason: "", in: reading, caller: 900, now: epoch)

    #expect(filed.request.requester == nil)
    #expect(filed.request.engine == nil)
  }

  @Test func `a process named twice is asked for once`() throws {
    let filed = try filer().file(pids: [101, 101], reason: "", in: reading, caller: 102)

    #expect(filed.request.targets == [server.key])
  }

  @Test func `what cannot be asked for is left out and reported`() throws {
    let filed = try filer().file(pids: [101, 4242], reason: "", in: reading, caller: 102)

    #expect(filed.request.targets == [server.key])
    #expect(filed.refused.map(\.reason) == [.gone])
  }

  @Test func `a process that belongs to no Project or Session cannot be asked for`() throws {
    // Anything of the person's own: a browser, a virtual machine, the login window.
    let filed = try filer().file(pids: [101, 900], reason: "", in: reading, caller: 102)

    #expect(filed.request.targets == [server.key])
    #expect(
      filed.refused == [CleanupPlan.Refusal(process: stranger.key, reason: .unattributed)])
    #expect(throws: CleanupRequestFiler.Refusal.nothingToAsk([.unattributed])) {
      try filer().file(pids: [900], reason: "heating the machine", in: reading, caller: 102)
    }
  }

  @Test func `who asks is told by the process tree alone, not by what a process says of itself`()
    throws
  {
    // Outside the Session's tree, but carrying the marker of the Session.
    let impostor = ProcessRecord(
      pid: 950, parentPID: 1, groupID: 950, userID: 501, startedAt: epoch,
      executablePath: "/opt/bin/aam", arguments: [], workingDirectory: nil, cpuTime: .zero,
      residentBytes: 0, isZombie: false, hasTerminal: true, markers: ["ID": "s-100"])
    let snapshot = Snapshot.of(root, server, impostor)
    let session = Session(
      id: SessionID(harness: .claudeCode, value: "s-100"), root: root.key,
      project: Project(root: "/work/alpha"), workingDirectory: "/work/alpha", title: nil,
      state: .idle, lastActivityAt: nil, resumeCommand: nil, markers: ["ID": ["s-100"]])
    let reading = Reading(
      snapshot: snapshot, sessions: [session],
      inventory: Attributor().inventory(of: snapshot, sessions: [session]))

    let filed = try filer().file(pids: [101], reason: "", in: reading, caller: 950)

    #expect(reading.inventory.session(owning: 950)?.session.id == session.id)
    #expect(filed.request.requester == nil)
  }

  @Test func `a shared server cannot be asked for, and whoever asks in there names no Session`()
    throws
  {
    // Only a marker tells which conversation the server runs something for.
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 200, idle: 300)
    var memory = Memory.empty
    let reading = scene.look(
      [
        OpenCodeScene.service(20), OpenCodeScene.shell(30, below: 20),
        OpenCodeScene.tool(31, below: 30, for: "ses_a"),
      ], remembering: &memory)

    let filed = try filer().file(pids: [30, 20], reason: "", in: reading, caller: 31)

    #expect(reading.inventory.session(owning: 31)?.id.value == "ses_a")
    #expect(filed.request.requester == nil)
    // Whoever decides about it is told as much as can be told.
    #expect(filed.request.engine == .openCode)
    #expect(try store.requests() == [filed.request])
    #expect(filed.request.targets.map(\.pid) == [30])
    #expect(filed.refused.map(\.process.pid) == [20])
    #expect(filed.refused.map(\.reason) == [.unattributed])
  }

  @Test func `a Session with a window in a shared server asks in its own name`() throws {
    let service = ProcessRecord.make(20, path: "/opt/bin/opencode")
    let window = ProcessRecord.make(100, parent: 20, path: "/opt/bin/claude")
    let engine = Engine(root: service.key, harness: .openCode, comesBack: true)
    let snapshot = Snapshot.of(service, window, server, asker)
    let session = ClaudeLike().read(snapshot, remembering: .empty).sessions
    let reading = Reading(
      snapshot: snapshot, sessions: session,
      inventory: Attributor().inventory(of: snapshot, sessions: session, engines: [engine]))

    let filed = try filer().file(pids: [101], reason: "", in: reading, caller: 102)

    #expect(filed.request.requester == SessionID(harness: .claudeCode, value: "s-100"))
    #expect(filed.request.engine == nil)
  }

  /// Only the application is asked for. What it has started ends with it, and the dialog says so.
  @Test func `an application a Session has started can be asked for`() throws {
    let application = ProcessRecord.make(
      110, parent: 100, path: "/work/alpha/Example.app/Contents/MacOS/Example")
    let below = ProcessRecord.make(111, parent: 110, path: "/opt/bin/node")
    let reading = Observer(
      source: ScriptedSource([.of(root, server, asker, application, below)]),
      adapters: [ClaudeLike()]
    ).observe()

    #expect(
      try filer().file(pids: [110], reason: "", in: reading, caller: 102).request.targets
        == [application.key])
    #expect(
      try filer().file(pids: [111, 110, 101], reason: "", in: reading, caller: 102)
        .request.targets == [server.key, application.key, below.key])
  }

  /// A plan counts whatever an application has started among what goes, because it ends with it.
  @Test func `what is refused is not asked for below an application either`() throws {
    let application = ProcessRecord.make(
      110, parent: 100, path: "/work/alpha/Example.app/Contents/MacOS/Example")
    let needed = ProcessRecord.make(111, parent: 110, path: "/usr/libexec/lsd")
    let reading = Observer(
      source: ScriptedSource([.of(root, server, asker, application, needed)]),
      adapters: [ClaudeLike()]
    ).observe()

    let filed = try filer().file(pids: [110, 111], reason: "", in: reading, caller: 102)

    #expect(filed.request.targets == [application.key])
    #expect(
      filed.refused == [CleanupPlan.Refusal(process: needed.key, reason: .protected)])
  }

  /// The app runs in a terminal that somebody uses for a Session as well.
  @Test func `what must never be ended cannot be asked for either`() throws {
    let app = ProcessRecord.make(
      110, parent: 100,
      path: "/work/alpha/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor")
    let needed = ProcessRecord.make(111, parent: 100, path: "/usr/libexec/lsd")
    let login = ProcessRecord.make(
      112, parent: 100,
      path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow")
    let reading = Observer(
      source: ScriptedSource([.of(root, server, asker, app, needed, login)]),
      adapters: [ClaudeLike()]
    ).observe()

    let filed = try filer().file(
      pids: [100, 101, 110, 111, 112], reason: "", in: reading, caller: 102)

    #expect(filed.request.targets == [server.key])
    #expect(filed.refused.map(\.process.pid).sorted() == [100, 110, 111, 112])
    #expect(filed.refused.allSatisfy { $0.reason == .protected })
  }

  @Test func `a request with nothing left to ask for is refused and not stored`() throws {
    // Seen by a user who owns none of the processes.
    let foreign = CleanupRequestFiler(store: store, ownUser: 0)

    #expect(throws: CleanupRequestFiler.Refusal.nothingToAsk([.notYours, .gone])) {
      try foreign.file(pids: [101, 4242], reason: "", in: reading, caller: 102)
    }
    #expect(try store.requests().isEmpty)
  }

  @Test func `too many processes in one request are refused`() throws {
    let many = Array(repeating: Int32(101), count: CleanupRequestFiler.processLimit + 1)

    #expect(throws: CleanupRequestFiler.Refusal.tooManyProcesses) {
      try filer().file(pids: many, reason: "", in: reading, caller: 102)
    }
  }

  @Test func `no more requests are taken while too many wait for a decision`() throws {
    for index in 0..<CleanupRequestFiler.pendingLimit {
      try store.add(
        CleanupRequest(
          id: "p\(index)", createdAt: epoch, requester: nil, reason: "", targets: [server.key]))
    }

    #expect(throws: CleanupRequestFiler.Refusal.tooManyPending) {
      try filer().file(pids: [101], reason: "", in: reading, caller: 102)
    }
    #expect(try store.requests().count == CleanupRequestFiler.pendingLimit)
  }

  @Test func `every refusal says what to do about it`() {
    #expect(
      CleanupRequestFiler.Refusal.nothingToAsk([.gone, .notYours]).description
        == "Nothing to ask for: there is no such process any more; it belongs to another user.")
    #expect(
      CleanupRequestFiler.Refusal.tooManyProcesses.description
        == "A Cleanup request takes at most 100 processes.")
    #expect(
      CleanupRequestFiler.Refusal.tooManyPending.description
        == "50 Cleanup requests already wait for a decision in the app. "
        + "Ask again once they are decided.")
  }
}
