import AAMCore
import Foundation
import Testing

/// How long something must have done nothing before a rule ends it, and what counts as doing
/// something.
struct AutomaticCleanupQuietTests {
  typealias Mac = WatchedMac
  typealias Scene = VerdictScene

  // MARK: What begins the time anew

  /// Something that happens to a leftover.
  struct Event: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let begins: @Sendable (inout Mac) -> Void
    let ends: @Sendable (inout Mac) -> Void

    init(
      _ description: String, _ begins: @escaping @Sendable (inout Mac) -> Void,
      ends: @escaping @Sendable (inout Mac) -> Void = { _ in }
    ) {
      testDescription = description
      self.begins = begins
      self.ends = ends
    }
  }

  static let child = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")

  /// What is over when a look finds out about it.
  static let deeds: [Event] = [
    Event("it works") { $0.work(200) },
    Event("something it has started ends") { $0.finishChild(of: 200) },
    Event("it takes 6 ms of CPU time") { $0.use(200, cpu: .milliseconds(6)) },
    Event("it takes 5 ms of CPU time") { $0.use(200, cpu: .milliseconds(5)) },
    // Whatever that means, nobody can tell what it has used since.
    Event("its CPU time is less than before") { $0.use(200, cpu: .milliseconds(-1)) },
    // Whoever listens nowhere and waits for nothing does not call it at all.
    Event("it calls the system once") { $0.use(200, calls: 1) },
    Event("it starts something that goes on") { $0.processes.append(child) },
  ]

  @Test(arguments: deeds)
  func `whatever is done begins the time anew`(event: Event) {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    event.begins(&mac)
    mac.look()

    // The time runs from the look that has seen it.
    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending.contains(200))
  }

  /// What goes on when a look finds out about it.
  static let states: [Event] = [
    Event("nobody can tell how often it has called the system") {
      $0.calls[200] = .some(nil)
    } ends: {
      $0.calls[200] = 0
    },
    Event("it is suspended") {
      $0.suspended = [200]
    } ends: {
      $0.suspended = []
    },
    Event("it keeps the Mac awake") {
      $0.keepAwake = [200]
    } ends: {
      $0.keepAwake = []
    },
    Event("something is connected with it") {
      $0.processes.append(Scene.browser)
      $0.connect(70, to: 200)
    } ends: {
      $0.disconnect()
    },
    Event("it is connected with something") {
      $0.processes.append(Scene.browser)
      $0.connect(200, to: 70)
    } ends: {
      $0.disconnect()
    },
    Event("it is connected with something outside this Mac") {
      $0.sockets = .callingOut(200)
    } ends: {
      $0.disconnect()
    },
    Event("something reads what it writes") {
      $0.processes.append(Scene.browser)
      $0.sockets = .piping([(from: 200, to: 70)])
    } ends: {
      $0.disconnect()
    },
    Event("something writes what it reads") {
      $0.processes.append(Scene.browser)
      $0.sockets = .piping([(from: 70, to: 200)])
    } ends: {
      $0.disconnect()
    },
    Event("nobody has found the other end of its pipe") {
      $0.sockets = SocketTable(pipes: [PipeEnd(pid: 200, pipe: 1, peer: 2, isWriting: true)])
    } ends: {
      $0.disconnect()
    },
    Event("nobody can tell who is connected with it") {
      $0.sockets = SocketTable(unreadable: [200])
    } ends: {
      $0.disconnect()
    },
    Event("anybody may send something to it") {
      $0.sockets = SocketTable(datagramPorts: [DatagramPort(pid: 200, port: 4000)])
    } ends: {
      $0.disconnect()
    },
  ]

  /// It may have gone on until right before the look that finds it over.
  @Test(arguments: states)
  func `whatever goes on begins the time anew when it is over`(event: Event) {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    event.begins(&mac)
    mac.look()
    event.ends(&mac)
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending.contains(200))
  }

  /// Nobody has looked before that.
  @Test(arguments: states)
  func `the time does not begin while something goes on`(event: Event) {
    var mac = Mac.leftover
    event.begins(&mac)
    mac.look()
    event.ends(&mac)
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending.contains(200))
  }

  @Test func `the end of something it has started begins the time anew`() {
    var mac = Mac.leftover.with { $0.processes.append(Self.child) }
    mac.rest(minutes: 20)
    mac.end(201)
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  // MARK: What does not

  @Test func `whatever takes less than 5 ms of CPU time is noise`() {
    var mac = Mac.leftover
    let judgement = mac.rest(minutes: 30, every: 10) { $0.use(200, cpu: .microseconds(4_999)) }

    #expect(judgement.ending == [200])
  }

  /// A person can set any time, and something may have joined them ten seconds ago.
  @Test func `nothing goes before it has rested for a minute`() {
    var mac = Mac.leftover.with {
      $0.rules.leftoversAfter = .zero
      $0.processes = []
    }
    mac.rest(minutes: 10)
    mac.processes = [Mac.script]

    #expect((0...6).map { _ in mac.look().ending } == [[], [], [], [], [], [], [200]])
  }

  /// Several of them do a little each, and together that is more than nothing.
  @Test func `what all of them do counts together`() {
    var mac = Mac.leftover.with { $0.processes.append(Self.child) }
    let judgement = mac.rest(minutes: 31, every: 10) {
      $0.use(200, cpu: .milliseconds(3))
      $0.use(201, cpu: .milliseconds(3))
    }

    #expect(judgement.obstacles(to: 200) == [.neverStill])
  }

  @Test func `the time the Mac sleeps does not count`() {
    var mac = Mac.leftover
    mac.rest(minutes: 10)
    let awake = mac.look(asleep: 8 * 3600)

    #expect(
      awake.obstacles(to: 200) == [
        .quiet(for: .seconds(610), of: .seconds(1800)),
        .newlyWatched(for: .zero, afterSleep: true),
      ])
    #expect(mac.rest(minutes: 19.5).order == nil)
    #expect(mac.rest(minutes: 0.5).ending == [200])
  }

  /// The app was held up. What went on meanwhile nobody has seen.
  @Test func `one look stands for a minute at most`() {
    var mac = Mac.leftover
    mac.look()

    #expect(
      mac.look(after: 1700).obstacles(to: 200) == [
        .quiet(for: .seconds(60), of: .seconds(1800)),
        .newlyWatched(for: .zero, afterSleep: false),
      ])
  }

  // MARK: Those that wait for others

  static let port = SocketTable(listeners: [Listener(pid: 200, port: 3000, reach: .thisMac)])
  static let unixSocket = SocketTable(unixListeners: [200])

  @Test(arguments: [port, unixSocket])
  func `a leftover that waits for others is left as long as a dev server`(sockets: SocketTable) {
    var mac = Mac.leftover.with {
      $0.sockets = sockets
      $0.rules.devServersAfter = .seconds(3600)
    }

    #expect(
      mac.rest(minutes: 59).obstacles(to: 200) == [
        .quiet(for: .seconds(59 * 60), of: .seconds(3600))
      ])
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  @Test func `a leftover that waits for others never goes sooner than any other`() {
    var mac = Mac.leftover.with {
      $0.sockets = Self.port
      $0.rules.devServersAfter = .seconds(900)
    }

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  // MARK: Test browsers

  static func browser(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
    .make(
      pid, parent: parent,
      path: "/Users/me/Library/Caches/ms-playwright/chromium-1/chrome-mac/Chromium.app/Contents"
        + "/MacOS/Chromium", cwd: Scene.storefront, markers: Scene.markerOfGone, listed: true)
  }

  /// Two browsers of a test run, one with a page in a process of its own. macOS lists them among the
  /// running applications although nobody sees them.
  static var browsers: Mac {
    WatchedMac(browser(300), browser(301, parent: 300), browser(310)).with {
      $0.sockets = SocketTable(listeners: [Listener(pid: 300, port: 9222, reach: .thisMac)])
    }
  }

  static func rests(_ mac: inout Mac) {
    for pid: Int32 in [300, 301, 310] { mac.use(pid, calls: 248) }
    mac.use(300, cpu: .milliseconds(2))
    mac.use(301, cpu: .milliseconds(2))
    mac.use(310, cpu: .milliseconds(4))
  }

  @Test func `a test browser with a still page is at rest`() {
    var mac = Self.browsers

    #expect(mac.rest(minutes: 29.5, every: 10, while: Self.rests).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10, while: Self.rests).ending == [300, 310, 301])
  }

  @Test(arguments: [300, 301, 310])
  func `a test browser that goes on drawing is left to a person`(pid: Int32) {
    var mac = Self.browsers

    let judgement = mac.rest(minutes: 31, every: 10) {
      Self.rests(&$0)
      $0.use(pid, cpu: .milliseconds(8))
    }
    #expect(judgement.obstacles(to: 300) == [.neverStill])
  }

  // MARK: What nobody can tell

  /// A Session that goes on with an earlier conversation may be the one that has started it.
  @Test func `the time stands still while nobody can tell whose it is`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.unknownMarkers = ["ID": ["gone"]]

    #expect(mac.rest(minutes: 45) == AutomaticCleanup.Judgement())
    mac.unknownMarkers = [:]
    mac.look(after: 60)
    #expect(mac.rest(minutes: 9).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// Otherwise nobody could tell afterwards what it did meanwhile.
  @Test func `the next look has to ask about everything that is watched, also while in doubt`() {
    var mac = Mac.leftover.with { $0.processes.append(Self.child) }
    mac.look()
    #expect(mac.cleanup.watching == [200, 201])

    mac.unknownMarkers = ["ID": ["gone"]]
    mac.look()
    #expect(mac.cleanup.watching == [200, 201])

    mac.rules.enabled = []
    mac.look()
    #expect(mac.cleanup.watching == [])
  }

  @Test func `what is done while nobody can tell whose it is counts`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.unknownMarkers = ["ID": ["gone"]]
    mac.look()
    mac.use(200, calls: 15)
    mac.look()
    mac.unknownMarkers = [:]
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// It could go for a while already, and only nobody would have heard of that.
  static let ready = Mac.leftover.with {
    $0.processes.append(
      .make(201, parent: 200, path: "/opt/bin/worker", markers: ["ID": "late"]))
    let end = Scene.ago(hours: 5)
    $0.memory.sessions[SessionID(harness: .claudeCode, value: "late")] = Memory.PastSession(
      project: Project(root: Scene.storefront), title: nil, markers: ["ID": ["late"]],
      lastSeenAt: end, endedAt: end)
    $0.canNotify = false
    $0.rest(minutes: 30)
    $0.canNotify = true
  }

  /// Another Session has left behind what runs in it, and somebody has just gone on with that one.
  @Test func `whatever has rested for long enough waits while a part of it is in doubt`() {
    var mac = Self.ready
    mac.unknownMarkers = ["ID": ["late"]]
    let judgement = mac.look()

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.ownerUnknown])
    mac.unknownMarkers = [:]
    #expect(mac.look().ending == [200, 201])
  }

  @Test func `it waits as well while nobody can tell who is connected with it`() {
    var mac = Self.ready
    mac.sockets = SocketTable(unreadable: [201])
    let judgement = mac.look()

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.connectionsUnknown])
  }

  /// Nothing is known about it but that the Session it was seen in may go on.
  @Test func `the time begins anew when only the Session it was seen in is in doubt`() {
    var mac = Mac.leftover.with {
      $0.processes = [
        .make(200, path: Mac.node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront)
      ]
      $0.memory.lineage[Mac.script.key] = Memory.Lineage(
        session: Scene.gone, project: Project(root: Scene.storefront))
    }
    mac.rest(minutes: 20)
    mac.unknownMarkers = ["ID": ["gone"]]
    mac.look()
    mac.unknownMarkers = [:]

    mac.look()
    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  @Test func `the time stands still while macOS does not say who keeps it awake`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.keepAwake = nil

    #expect(
      mac.rest(minutes: 45).obstacles(to: 200) == [
        .keepingAwakeUnknown, .quiet(for: .seconds(1200), of: .seconds(1800)),
      ])
    mac.keepAwake = []
    // Until now something may have kept it awake.
    mac.look(after: 60)
    #expect(mac.rest(minutes: 9).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  @Test func `the time stands still while nobody has read who is connected with whom`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.sockets = nil

    #expect(
      mac.rest(minutes: 45).obstacles(to: 200) == [
        .connectionsUnknown, .quiet(for: .seconds(1200), of: .seconds(1800)),
      ])
    mac.disconnect()
    mac.look(after: 60)
    #expect(mac.rest(minutes: 9).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }
}
