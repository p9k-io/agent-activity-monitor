import AAMCore
import Foundation
import Testing

/// What is so little that the Idle time does not know it: a request to a server, a look for a file.
/// It shows in how often a process calls the system, and a rule must not take it for rest, nor the
/// noise of a program for work.
struct SmallWorkTests {
  typealias Mac = WatchedMac
  typealias Scene = VerdictScene

  /// A leftover that a rule takes after half an hour, and how often it calls the system in each
  /// look.
  struct Noise: Sendable, CustomTestStringConvertible {
    /// The time from one look to the next, which is a window when it is ten seconds or longer.
    let seconds: TimeInterval
    let calls: Int
    var testDescription: String { "\(calls) calls in \(Int(seconds)) s" }

    init(_ calls: Int, in seconds: TimeInterval) {
      self.calls = calls
      self.seconds = seconds
    }
  }

  /// Half an hour in which it does that and nothing else.
  static func rests(_ mac: Mac, with noise: Noise) -> Mac.Judgement {
    var mac = mac
    return mac.rest(minutes: 30, every: noise.seconds) { $0.use(200, calls: noise.calls) }
  }

  // MARK: Whoever listens nowhere

  static func leftover(_ path: String, _ arguments: String...) -> Mac {
    WatchedMac(
      .make(
        200, path: path, arguments: arguments, cwd: Scene.storefront, markers: Scene.markerOfGone))
  }

  static let bun = leftover("/opt/bin/bun", "bun", "jobs/import.ts")

  @Test func `a program with nothing to do calls nobody, so a single call is work`() {
    #expect(Self.rests(.leftover, with: Noise(0, in: 10)).ending == [200])
    #expect(Self.rests(.leftover, with: Noise(1, in: 10)).obstacles(to: 200) == [.neverStill])
  }

  /// Bun wakes up every half a minute whatever it runs, and nobody can tell that from use.
  @Test(arguments: [Noise(4, in: 10), Noise(4, in: 29), Noise(8, in: 30), Noise(8, in: 59)])
  func `what Bun does by itself is no work`(noise: Noise) {
    #expect(Self.rests(Self.bun, with: noise).ending == [200])
  }

  @Test(arguments: [Noise(5, in: 10), Noise(5, in: 29), Noise(9, in: 30), Noise(9, in: 59)])
  func `anything on top of that is`(noise: Noise) {
    #expect(Self.rests(Self.bun, with: noise).obstacles(to: 200) == [.neverStill])
  }

  /// The program that runs decides, and not what the script is called.
  @Test func `only Bun is allowed to do that`() {
    let tool = Self.leftover("/opt/bin/bun", "bun", "/work/node_modules/.bin/tailwindcss")
    let namesake = Self.leftover("/opt/bin/node", "node", "tools/bun.mjs")

    #expect(Self.rests(tool, with: Noise(4, in: 10)).ending == [200])
    #expect(Self.rests(namesake, with: Noise(4, in: 10)).order == nil)
  }

  /// Two of them may do twice as much, and none of them what the other one leaves.
  @Test(arguments: [(first: 4, second: 4), (first: 5, second: 0)])
  func `each may do that much by itself`(calls: (first: Int, second: Int)) {
    var mac = Self.bun
    mac.processes.append(
      .make(201, parent: 200, path: "/opt/bin/bun", arguments: ["bun", "jobs/worker.ts"]))
    let judgement = mac.rest(minutes: 30, every: 10) {
      $0.use(200, calls: calls.first)
      $0.use(201, calls: calls.second)
    }

    #expect(judgement.ending == (calls.first == 4 ? [200, 201] : []))
  }

  // MARK: Whoever listens

  static func listening(_ pids: Int32...) -> SocketTable {
    SocketTable(
      listeners: pids.map { Listener(pid: $0, port: UInt16(3000 + $0), reach: .thisMac) })
  }

  static var server: Mac {
    Mac.leftover.with {
      $0.sockets = listening(200)
      $0.rules.devServersAfter = .seconds(1800)
    }
  }

  /// Python does the same all the time while it waits.
  @Test(arguments: [
    Noise(0, in: 10), Noise(4, in: 10), Noise(20, in: 10), Noise(30, in: 10), Noise(60, in: 20),
  ])
  func `a server that does the same all the time while it waits is at rest`(noise: Noise) {
    #expect(Self.rests(Self.server, with: noise).ending == [200])
  }

  /// A window of the app looks every three seconds, and the first of four looks finds the noise of
  /// all of them.
  @Test func `how often somebody looks makes no difference`() {
    var mac = Self.server
    var looks = 0
    let judgement = mac.rest(minutes: 30, every: 3) {
      if looks.isMultiple(of: 4) { $0.use(200, calls: 24) }
      looks += 1
    }

    #expect(judgement.ending == [200])
  }

  /// It was never seen doing less, so nothing else can tell that it is at work.
  @Test(arguments: [Noise(31, in: 10), Noise(61, in: 20)])
  func `one that does more than any does at rest is not`(noise: Noise) {
    #expect(Self.rests(Self.server, with: noise).obstacles(to: 200) == [.neverStill])
  }

  struct Request: Sendable, CustomTestStringConvertible {
    /// What the server does in ten seconds while it waits.
    let noise: Int
    /// What it does on top of that once.
    let calls: Int
    /// How long the look takes to come that finds that.
    let seconds: TimeInterval
    var testDescription: String { "\(calls) on top of \(noise), found after \(Int(seconds)) s" }

    init(_ calls: Int, onTopOf noise: Int, after seconds: TimeInterval = 10) {
      self.calls = calls
      self.noise = noise
      self.seconds = seconds
    }

    /// Whether the server had to begin anew because of it, 20 minutes after somebody began to look.
    var isWork: Bool {
      let rest = { (mac: inout Mac) in mac.use(200, calls: noise) }
      var mac = SmallWorkTests.server
      mac.rest(minutes: 20, every: 10, while: rest)
      mac.use(200, calls: noise * Int(seconds) / 10 + calls)
      mac.look(after: seconds)
      let isEarly = mac.rest(minutes: 29.5, every: 10, while: rest).order != nil
      return !isEarly && mac.rest(minutes: 0.5, every: 10, while: rest).ending == [200]
    }
  }

  /// A thrifty server gets by with six for a request, and any other needs a dozen.
  @Test(arguments: [
    Request(6, onTopOf: 0), Request(6, onTopOf: 4), Request(6, onTopOf: 20),
    Request(6, onTopOf: 4, after: 29), Request(11, onTopOf: 4, after: 30),
    Request(11, onTopOf: 20, after: 50),
  ])
  func `a single request to a server is work`(request: Request) {
    #expect(request.isWork)
  }

  /// Most do some more every half a minute, and a look that comes late finds more of the noise.
  @Test(arguments: [
    Request(5, onTopOf: 0), Request(5, onTopOf: 4), Request(5, onTopOf: 20),
    Request(5, onTopOf: 4, after: 29), Request(10, onTopOf: 4, after: 30),
    Request(10, onTopOf: 20, after: 50), Request(0, onTopOf: 20, after: 60),
  ])
  func `a little more than usual is not`(request: Request) {
    #expect(!request.isWork)
  }

  private static func pythonServer(_ pid: Int32) -> ProcessRecord {
    .make(
      pid, parent: 200, path: "/opt/bin/python3",
      arguments: ["python3", "/work/storefront/tools/orders.py"])
  }

  @Test func `even at rest a listener known only as Python keeps the whole finding`() {
    var mac = Self.server.with {
      $0.processes.append(.make(201, parent: 200, path: "/opt/bin/python3"))
      $0.processes.append(.make(202, parent: 200, path: "/opt/bin/python3"))
      $0.sockets = Self.listening(200, 201, 202)
    }
    let judgement = mac.rest(minutes: 31, every: 10) {
      for pid: Int32 in [200, 201, 202] { $0.use(pid, calls: 20) }
    }
    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
  }

  /// Both rest, although together they do more than one is allowed to.
  @Test func `the noise of several servers is not added up`() {
    var mac = Self.server.with {
      $0.processes.append(Self.pythonServer(201))
      $0.processes.append(Self.pythonServer(202))
      $0.sockets = Self.listening(200, 201, 202)
    }
    let judgement = mac.rest(minutes: 30, every: 10) {
      for pid: Int32 in [200, 201, 202] { $0.use(pid, calls: 20) }
    }

    #expect(judgement.ending == [200, 201, 202])
  }

  /// One does a little less for once, just when somebody asks the other one.
  @Test func `the noise of one does not hide a request to another`() {
    var mac = Self.server.with {
      $0.processes.append(Self.pythonServer(201))
      $0.sockets = Self.listening(200, 201)
    }
    let rest = { (mac: inout Mac) in mac.use(201, calls: 20) }
    mac.rest(minutes: 20, every: 10, while: rest)
    mac.use(200, calls: 6)
    mac.use(201, calls: 15)
    mac.look()

    #expect(mac.rest(minutes: 29.5, every: 10, while: rest).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10, while: rest).ending == [200, 201])
  }

  /// The one that waits may do a little. What it has started may not.
  @Test func `a script beside a server may do no more than any other script`() {
    var mac = Self.server.with {
      $0.processes.append(.make(201, parent: 200, path: "/opt/bin/worker"))
    }

    #expect(
      mac.rest(minutes: 31, every: 10) { $0.use(201, calls: 1) }.obstacles(to: 200)
        == [.neverStill])
  }

  // MARK: How quiet a server can be

  /// As long as nobody has seen it at rest, nobody can tell use from noise.
  @Test func `a quieter window shows what was work before`() {
    var mac = Self.server
    mac.rest(minutes: 25, every: 10) { $0.use(200, calls: 20) }

    // Whoever asked it all the time has stopped.
    #expect(mac.rest(minutes: 29.5, every: 10).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10).ending == [200])
  }

  @Test func `what was hardly more than in a quieter window was no work`() {
    var mac = Self.server
    mac.rest(minutes: 25, every: 10) { $0.use(200, calls: 5) }

    #expect(mac.rest(minutes: 4.5, every: 10).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10).ending == [200])
  }

  /// Every ten seconds it does as much as the other one all the time.
  @Test func `how quiet one can be says nothing about another`() {
    var mac = Self.server.with {
      $0.processes.append(Self.pythonServer(201))
      $0.sockets = Self.listening(200, 201)
    }
    mac.rest(minutes: 25, every: 10) {
      $0.use(200, calls: 5)
      $0.use(201, calls: 20)
    }

    #expect(mac.rest(minutes: 5, every: 10) { $0.use(201, calls: 20) }.ending == [200, 201])
  }

  /// Only the last of them counts, and the ones before are not asked again.
  @Test func `the time runs from the last request that a quieter window shows`() {
    var mac = Self.server
    mac.rest(minutes: 10, every: 10) { $0.use(200, calls: 25) }
    mac.rest(minutes: 10, every: 10) { $0.use(200, calls: 14) }
    // Now it is clear that all of that was work.
    mac.look()

    #expect(mac.rest(minutes: 29.5, every: 10).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10).ending == [200])
  }

  // MARK: What nobody could tell

  /// Nobody knows what the noise of that time was, so it is not taken for one.
  @Test func `a request is found out although nobody could tell anything meanwhile`() {
    let rest = { (mac: inout Mac) in mac.use(200, calls: 4) }
    var mac = Self.server
    mac.rest(minutes: 20, every: 10, while: rest)
    mac.sockets = nil
    mac.rest(minutes: 3, every: 60)
    mac.use(200, calls: 24)
    mac.sockets = Self.listening(200)
    mac.look()

    #expect(mac.rest(minutes: 29.5, every: 10, while: rest).order == nil)
    #expect(mac.rest(minutes: 0.5, every: 10, while: rest).ending == [200])
  }

  /// Files that are mapped into memory are read without a call.
  @Test func `work that only its Idle time knows begins the time anew`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.isSeenWorking(200)
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// It takes some seconds until that shows in the Idle time.
  @Test func `nothing ends before it is known what it did last`() {
    var mac = Mac.leftover
    mac.rest(minutes: 29)
    mac.isIdleTimeKnown = false

    #expect(mac.rest(minutes: 1).order == nil)
    mac.isIdleTimeKnown = true
    #expect(mac.look().ending == [200])
  }

  // MARK: Those that are never still

  /// It looks for a file that somebody may put there.
  @Test func `whoever looks for something every few seconds is left to a person`() {
    var mac = Mac.leftover

    #expect(
      mac.rest(minutes: 11, every: 10) { $0.use(200, calls: 6) }.obstacles(to: 200)
        == [.neverStill])
  }

  /// Hardly any other look finds something, and still it will never rest for half an hour.
  @Test func `whoever looks for something once a minute is told as that within five minutes`() {
    var mac = Mac.leftover
    var looks = 0
    let once = { (mac: inout Mac) in
      looks += 1
      if looks.isMultiple(of: 6) { mac.use(200, calls: 2) }
    }

    #expect(
      mac.rest(minutes: 5, every: 10, while: once).obstacles(to: 200)?.contains(.neverStill)
        == true)
    #expect(mac.rest(minutes: 60, every: 10, while: once).obstacles(to: 200) == [.neverStill])
  }

  @Test func `whoever did a little three times and rests since then goes on to be told how long`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    for _ in 0..<3 {
      mac.use(200, calls: 6)
      mac.look(after: 60)
    }

    #expect(mac.rest(minutes: 2).obstacles(to: 200) == [.neverStill])
    #expect(
      mac.rest(minutes: 1).obstacles(to: 200) == [.quiet(for: .seconds(180), of: .seconds(1800))])
    #expect(mac.rest(minutes: 26).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// It may do that again at any moment.
  @Test func `whoever did a little at every look has not stopped before a minute is over`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    for _ in 0..<3 {
      mac.use(200, calls: 6)
      mac.look()
    }

    #expect(mac.rest(minutes: 1, every: 10).obstacles(to: 200) == [.neverStill])
    #expect(mac.look().obstacles(to: 200) == [.quiet(for: .seconds(70), of: .seconds(1800))])
  }

  /// It did a little twice, and nothing since the last look, which was a minute ago.
  static var twice: Mac {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    for _ in 0..<2 {
      mac.use(200, calls: 6)
      mac.look(after: 60)
    }
    return mac
  }

  @Test func `twice is not again and again`() {
    var mac = Self.twice

    #expect(
      mac.rest(minutes: 1).obstacles(to: 200) == [.quiet(for: .seconds(60), of: .seconds(1800))])
  }

  /// A window of the app looks every three seconds, and each look finds the same once more.
  @Test func `what four looks find in one window is one thing`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.use(200, calls: 6)
    for _ in 0..<4 { mac.look(after: 3) }

    #expect(
      mac.rest(minutes: 1).obstacles(to: 200) == [.quiet(for: .seconds(60), of: .seconds(1800))])
  }

  /// What is not small work, and is over when somebody looks again.
  static let interruptions: [AutomaticCleanupQuietTests.Event] = [
    .init("it works") { $0.work(200) },
    .init("it has worked between two looks") { $0.isSeenWorking(200, until: 30) },
    .init("it keeps the Mac awake for a while") {
      $0.keepAwake = [200]
    } ends: {
      $0.keepAwake = []
    },
    .init("something in it comes") { $0.processes.append(AutomaticCleanupQuietTests.child) },
  ]

  /// What it does after that is something else.
  @Test(arguments: interruptions)
  func `what came before real work or use says nothing about what comes after it`(
    interruption: AutomaticCleanupQuietTests.Event
  ) {
    var mac = Self.twice
    interruption.begins(&mac)
    mac.look(after: 60)
    interruption.ends(&mac)
    mac.look(after: 60)
    mac.use(200, calls: 6)
    mac.look(after: 60)

    #expect(
      mac.rest(minutes: 1).obstacles(to: 200) == [.quiet(for: .seconds(60), of: .seconds(1800))])
  }

  /// It works whenever a rule would take it soon, so nobody can promise a time.
  @Test func `the reason stays for as long as somebody does a little again`() {
    var mac = Mac.leftover
    var looks = 0
    let judgement = mac.rest(minutes: 175) {
      looks += 1
      if looks.isMultiple(of: 25) { $0.use(200, calls: 1) }
    }

    #expect(judgement.obstacles(to: 200) == [.neverStill])
  }

  /// "Quiet for 0 min" would be a promise nobody keeps.
  @Test func `whoever is connected with one that is never still is told about that one`() {
    var mac = WatchedMac(
      AutomaticCleanupTogetherTests.importer, AutomaticCleanupTogetherTests.exporter
    ).with {
      $0.connect(205, to: 200)
      $0.rules.devServersAfter = .seconds(1800)
    }
    let judgement = mac.rest(minutes: 20, every: 10) { $0.use(205, calls: 6) }

    #expect(judgement.obstacles(to: 205) == [.neverStill])
    #expect(
      judgement.obstacles(to: 200) == [.connected("export.mjs is connected to it", isWorking: true)]
    )
  }
}
