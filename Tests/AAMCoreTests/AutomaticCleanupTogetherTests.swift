import AAMCore
import Foundation
import Testing

/// Which candidates end together, and what becomes of an order.
struct AutomaticCleanupTogetherTests {
  typealias Mac = WatchedMac
  typealias Scene = VerdictScene

  static func left(_ pid: Int32, parent: Int32 = 1, _ script: String) -> ProcessRecord {
    .make(
      pid, parent: parent, path: Mac.node, arguments: ["node", script], cwd: Scene.storefront,
      markers: Scene.markerOfGone)
  }

  static let importer = left(200, "jobs/import.mjs")
  static let exporter = left(205, "jobs/export.mjs")

  /// Two leftovers of the same Session. Whether one waits for others makes no difference here.
  static var two: Mac {
    WatchedMac(importer, exporter).with { $0.rules.devServersAfter = .seconds(1800) }
  }

  // MARK: Those who are connected

  @Test func `those who are connected only with each other end together`() {
    var mac = Self.two.with {
      $0.processes = [Self.importer]
      $0.rest(minutes: 10)
      $0.processes.append(Self.exporter)
      $0.connect(200, to: 205)
    }

    // The one that began to rest later decides, although nobody is in the way of the other.
    let judgement = mac.rest(minutes: 29)
    #expect(judgement.order == nil)
    #expect(mac.rest(minutes: 2).ending == [200, 205])
  }

  /// The shell that has put the pipe between them is gone.
  @Test(arguments: [true, false])
  func `those who are joined by a pipe end together`(isWriter: Bool) {
    var mac = Self.two.with {
      $0.processes = [Self.importer]
      $0.rest(minutes: 10)
      $0.processes.append(Self.exporter)
      $0.sockets = .piping([isWriter ? (from: 200, to: 205) : (from: 205, to: 200)])
    }

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 2).ending == [200, 205])
  }

  /// The port is the server's, and the connection is in the hands of whoever answers for it.
  @Test func `whoever has come to a server waits for that, also when somebody else answers`() {
    var mac = Self.two.with {
      $0.processes.append(Self.left(206, "jobs/answer.mjs"))
      $0.sockets = SocketTable(
        listeners: [Listener(pid: 205, port: 3000, reach: .thisMac)],
        connections: [
          Connection(pid: 200, localPort: 50_000, remotePort: 3000, peerIsThisMac: true),
          Connection(pid: 206, localPort: 3000, remotePort: 50_000, peerIsThisMac: true),
        ])
    }
    mac.rest(minutes: 20)
    mac.use(205, calls: 100)
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205, 206])
  }

  @Test func `those who have nothing to do with each other do not wait`() {
    var mac = Self.two.with {
      $0.processes = [Self.importer]
      $0.rest(minutes: 10)
      $0.processes.append(Self.exporter)
    }

    #expect(mac.rest(minutes: 20).ending == [200])
  }

  @Test func `whoever is connected with one that works waits as long as that`() {
    var mac = Self.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 20)
    mac.work(205)
    let judgement = mac.look()
    // They stop talking right after that, and the next look finds it over.
    mac.disconnect()
    mac.look(after: 60)

    #expect(
      judgement.obstacles(to: 200) == [
        .connected("export.mjs is connected to it", isWorking: true)
      ])
    #expect(judgement.obstacles(to: 205) == [.quiet(for: .zero, of: .seconds(1800))])
    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  @Test func `whoever is connected with something a person keeps stays as well`() {
    var mac = Self.two.with {
      $0.connect(200, to: 205)
      $0.kept = [Self.exporter.key]
    }
    let judgement = mac.rest(minutes: 45)
    #expect(
      judgement.obstacles(to: 200) == [
        .connected("export.mjs is connected to it", isWorking: false)
      ])
    #expect(judgement.obstacles(to: 205) == [.kept])
    mac.disconnect()
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// When they were connected both looked as if they could go. They may have talked until right
  /// before the look that finds it over.
  @Test func `whoever was connected with something stays when a person keeps that later`() {
    var mac = Self.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 20)
    mac.disconnect()
    mac.look(after: 60)
    mac.rest(minutes: 5)
    mac.kept = [Self.exporter.key]

    #expect(
      mac.rest(minutes: 6).obstacles(to: 200) == [.quiet(for: .seconds(660), of: .seconds(1800))])
    #expect(mac.rest(minutes: 18).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// A client that has done its work and ended is what most requests look like.
  @Test func `whoever was connected with something that has ended since was in use until then`() {
    var mac = Self.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 20)
    mac.disconnect()
    mac.end(200)
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [205])
  }

  /// It has worked and hung up between two looks. Whatever it did may have been with the other one.
  @Test(arguments: [true, false])
  func `the last thing a client does before it hangs up is use of the server`(starts: Bool) {
    var mac = Self.two.with {
      $0.connect(200, to: 205)
      $0.rules.devServersAfter = .seconds(3600)
    }
    mac.rest(minutes: 50)
    if starts {
      mac.processes.append(.make(201, parent: 200, path: "/opt/bin/worker"))
    } else {
      mac.use(200, calls: 40)
    }
    mac.sockets = SocketTable(listeners: [Listener(pid: 205, port: 3000, reach: .thisMac)])
    mac.look()

    #expect(mac.rest(minutes: 59).ending == (starts ? [200, 201] : [200]))
    mac.end(200)
    mac.end(201)
    #expect(mac.rest(minutes: 59 - 30).order == nil)
    #expect(mac.rest(minutes: 1).ending == [205])
  }

  /// It works and hangs up while macOS does not say what anybody does. Nobody can tell then until
  /// a later look, and by that they have nothing to do with each other.
  @Test func `that is use of the server however late it comes out`() {
    var mac = Self.two.with {
      $0.connect(200, to: 205)
      $0.rules.devServersAfter = .seconds(3600)
    }
    mac.rest(minutes: 50)
    mac.keepAwake = nil
    mac.look()
    mac.use(200, calls: 40)
    mac.sockets = SocketTable(listeners: [Listener(pid: 205, port: 3000, reach: .thisMac)])
    mac.look()
    mac.keepAwake = []
    mac.look()

    #expect(mac.rest(minutes: 30).ending == [200])
    mac.end(200)
    #expect(mac.rest(minutes: 28).order == nil)
    #expect(mac.rest(minutes: 2).ending == [205])
  }

  /// Somebody has closed it, and nobody can tell what they have said to each other before.
  @Test func `the time of both begins anew when a connection between them is over`() {
    var mac = Self.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 29)
    mac.disconnect()
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  /// While a dev server works no rule watches it, so nobody else would tell when that was.
  @Test func `the last thing a dev server does before it hangs up is use of the others as well`() {
    var mac = WatchedMac(Self.importer, Self.left(210, "scripts/dev.mjs")).with {
      $0.connect(210, to: 200)
      $0.rules.leftoversAfter = .seconds(3600)
      $0.rules.devServersAfter = .seconds(1800)
    }
    mac.rest(minutes: 40)
    mac.work(210)
    mac.disconnect()
    mac.look()

    // It is watched again from the next look on.
    #expect(mac.rest(minutes: 31).ending == [210])
    mac.end(210)
    #expect(mac.rest(minutes: 28).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// Otherwise a server would seem unused for hours although its only client has just worked.
  @Test func `a server has rested for no longer than what is connected with it`() {
    var mac = Self.two.with {
      $0.connect(200, to: 205)
      $0.rules.devServersAfter = .seconds(3600)
    }
    mac.rest(minutes: 50)
    mac.work(200)
    mac.look()

    #expect(
      mac.rest(minutes: 40).obstacles(to: 205) == [
        .quiet(for: .seconds(2400), of: .seconds(3600))
      ])
    #expect(mac.rest(minutes: 19).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  /// The first or the last of four in a row.
  @Test(arguments: [200, 207])
  func `one that works keeps everybody who is connected through others`(worker: Int32) {
    var mac = Self.two.with {
      $0.processes += [Self.left(206, "jobs/report.mjs"), Self.left(207, "jobs/mail.mjs")]
      $0.connect(200, to: 205)
      $0.connect(205, to: 206)
      $0.connect(206, to: 207)
    }
    mac.rest(minutes: 20)
    mac.work(worker)

    #expect(
      mac.look().obstacles(to: worker == 200 ? 207 : 200) == [
        .quiet(for: .zero, of: .seconds(1800))
      ])
    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205, 206, 207])
  }

  // MARK: Keeping something

  @Test func `one kept process keeps everything that was found with it`() {
    var mac = Mac.leftover.with {
      $0.processes = [Self.importer, Self.left(201, "jobs/import.mjs")]
      $0.kept = Set($0.processes.map(\.key))
    }
    mac.rest(minutes: 10)
    // The first one ends, and another one joins them.
    mac.end(200)
    mac.processes.append(Self.left(202, "jobs/import.mjs"))

    let judgement = mac.rest(minutes: 45)
    #expect(judgement.obstacles(to: 201) == [.kept])
    #expect(judgement.obstacles(to: 202) == [.kept])
    // It is not kept any more.
    mac.kept = []
    #expect(mac.look().ending == [201, 202])
  }

  @Test func `whatever runs in something kept is kept as well`() {
    let shell = ProcessRecord.make(
      200, path: "/bin/zsh", arguments: ["zsh", "start.sh"], cwd: Scene.storefront,
      markers: Scene.markerOfGone)
    var mac = WatchedMac(shell, Self.left(210, parent: 200, "scripts/dev.mjs")).with {
      $0.kept = [shell.key]
      $0.rules.devServersAfter = .seconds(1800)
    }

    #expect(mac.rest(minutes: 45).obstacles(to: 210) == [.kept])
  }

  // MARK: Dev servers in a leftover

  /// A shell that a Session has left behind, with a dev server in it.
  static var shellWithServer: Mac {
    WatchedMac(
      .make(
        200, path: "/bin/zsh", arguments: ["zsh", "start.sh"], cwd: Scene.storefront,
        markers: Scene.markerOfGone), left(210, parent: 200, "scripts/dev.mjs"))
  }

  static let belowScript = AutomaticCleanup.Obstacle.starter(
    name: "storefront/start.sh", isShell: true)

  @Test func `a leftover with a dev server in it waits as long as that`() {
    var mac = Self.shellWithServer.with { $0.rules.devServersAfter = .seconds(3600) }

    #expect(
      mac.rest(minutes: 59).obstacles(to: 200) == [
        .quiet(for: .seconds(59 * 60), of: .seconds(3600))
      ])
    #expect(mac.rest(minutes: 1).ending == [200, 210])
  }

  /// Both rules have found it, and what is above it goes at the same time.
  @Test func `a dev server ends together with the leftover it runs in`() {
    var mac = Self.shellWithServer.with { $0.rules.devServersAfter = .seconds(3600) }
    let order = mac.rest(minutes: 60).order

    #expect(order?.targets.map(\.pid) == [200, 210])
    #expect(
      order?.findings.mapValues { $0.map(\.title) } == [
        .leftovers: ["storefront/start.sh"], .idleDevServers: ["dev.mjs"],
      ])
  }

  /// The script goes on with its next command as soon as the server ends.
  @Test func `a dev server does not end before the leftover it runs in`() {
    var mac = Self.shellWithServer.with { $0.rules.devServersAfter = .seconds(3600) }
    mac.rest(minutes: 40)
    mac.use(200, calls: 100)

    #expect(
      mac.rest(minutes: 40).obstacles(to: 210) == [Self.belowScript])
    #expect(mac.rest(minutes: 20).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 210])
  }

  @Test(arguments: [true, false])
  func `a dev server stays with a leftover that no rule ends`(isTerminal: Bool) {
    var mac = Self.shellWithServer.with { $0.rules.devServersAfter = .seconds(1800) }
    if isTerminal {
      mac.processes[0] = .make(
        200, path: "/bin/zsh", arguments: ["zsh", "start.sh"], cwd: Scene.storefront,
        terminal: true, markers: Scene.markerOfGone)
    } else {
      mac.rules.enabled = [.idleDevServers]
    }

    #expect(
      mac.rest(minutes: 45).obstacles(to: 210) == [Self.belowScript])
  }

  @Test func `nobody has agreed to end a dev server while the rule for those is off`() {
    var mac = Self.shellWithServer.with {
      $0.rules = CleanupRules(enabled: [.leftovers], devServersAfter: .seconds(1800))
    }

    #expect(mac.rest(minutes: 45).obstacles(to: 200) == [.devServer(name: "dev.mjs")])
  }

  // MARK: After an order

  @Test func `what goes on after it was asked to exit is not asked again`() throws {
    var mac = Self.two
    let order = try #require(mac.rest(minutes: 30).order)
    mac.end(200)
    mac.cleanup.didCarryOut(order, left: [Self.exporter.key])

    let judgement = mac.rest(minutes: 45)
    #expect(judgement.obstacles(to: 205) == [.didNotExit])
    // Another process with the same number has never been asked.
    mac.end(205)
    mac.look()
    mac.processes.append(Self.left(205, "jobs/export.mjs").restarted)
    #expect(mac.rest(minutes: 31).ending == [205])
  }

  /// The system could not list the processes for once.
  @Test func `a look that finds nothing does not forget what goes on after it was asked`() throws {
    var mac = Self.two
    let order = try #require(mac.rest(minutes: 30).order)
    mac.end(200)
    mac.cleanup.didCarryOut(order, left: [Self.exporter.key])
    let processes = mac.processes
    mac.processes = []
    mac.look()
    mac.processes = processes

    #expect(mac.rest(minutes: 45).obstacles(to: 205) == [.didNotExit])
  }

  @Test func `there is a minute between two orders`() {
    var mac = Self.two.with {
      $0.processes = [Self.importer]
      $0.rest(minutes: 0.5, every: 10)
      $0.processes.append(Self.exporter)
    }
    #expect(mac.rest(minutes: 30, every: 10).ending == [200])
    mac.end(200)

    // The other one has rested for long enough half a minute later.
    let judgements = (1...6).map { _ in mac.look() }
    #expect(judgements.map(\.ending) == [[], [], [], [], [], [205]])
    #expect(judgements[3].held.isEmpty)
  }

  @Test(arguments: [50, 51])
  func `more than fifty processes at once are left to a person`(count: Int) {
    let all = (0..<count).map { Self.left(1000 + Int32($0), "jobs/import.mjs") }
    var mac = Mac.leftover.with { $0.processes = all }

    let judgement = mac.rest(minutes: 30, every: 60)
    #expect(judgement.ending.count == (count > 50 ? 0 : 50))
    #expect(judgement.obstacles(to: 1000) == (count > 50 ? [.tooMany(51)] : nil))
  }

  @Test func `both rules can take something at once`() {
    var mac = WatchedMac(Self.importer, Self.left(210, "scripts/dev.mjs")).with {
      $0.rules.devServersAfter = .seconds(1800)
    }
    let order = mac.rest(minutes: 30).order

    #expect(order?.targets.map(\.pid) == [200, 210])
    #expect(
      order?.findings.mapValues { $0.map(\.title) } == [
        .leftovers: ["import.mjs"], .idleDevServers: ["dev.mjs"],
      ])
  }
}

extension ProcessRecord {
  /// Another process that was given the same number a day later.
  var restarted: ProcessRecord {
    .make(
      pid, parent: parentPID, path: executablePath, arguments: arguments, cwd: workingDirectory,
      startedAfter: 86_400, markers: markers)
  }
}
