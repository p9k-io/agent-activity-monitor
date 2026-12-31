import AAMCore
import Testing

/// `server | tee server.log`: whoever writes ends with its next line when nobody reads any more.
/// Whoever reads hears that there is nothing more to come, and many a program ends then as well.
struct PipeTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  private let writer: Int32 = 10
  private let reader: Int32 = 11
  private let other: Int32 = 20

  // MARK: Who holds the other end

  @Test func `shared socket and pipe handles are resolved independently at every look`() {
    let pipe = PipeEnd(pid: reader, pipe: 1, peer: 2, isWriting: false, isInput: true)
    let socket = SocketLink(pid: reader, socket: 1, peer: 2, isAccepted: true)
    for holders: [Int32] in [[writer, other], [other], []] {
      let table = SocketTable(
        links: [socket, SocketLink(pid: writer, socket: 2, peer: 1, isAccepted: false)],
        pipes: [pipe] + holders.map { PipeEnd(pid: $0, pipe: 2, peer: 1, isWriting: true) })
      #expect(table.clients(of: [reader]) == Peers(pids: [writer]))
      #expect(
        table.inputWriters(to: [reader])
          == Peers(pids: Set(holders), unknown: holders.isEmpty ? 1 : 0))
    }
  }

  @Test func `whoever holds the other end of a pipe is a peer, in either direction`() {
    let table = SocketTable.piping([(writer, reader)])

    #expect(table.peers(of: [writer], countingPipes: true) == Peers(pids: [reader]))
    #expect(table.peers(of: [reader], countingPipes: true) == Peers(pids: [writer]))
    #expect(table.peers(of: [other], countingPipes: true).isEmpty)
  }

  @Test func `pipes count only when somebody asks for them, and next to sockets`() {
    let table = SocketTable(
      connections: SocketTable.callingOut(writer).connections,
      pipes: SocketTable.piping([(writer, reader)]).pipes)

    #expect(table.peers(of: [writer]) == Peers(outsideThisMac: 1))
    #expect(
      table.peers(of: [writer], countingPipes: true) == Peers(pids: [reader], outsideThisMac: 1))
  }

  @Test func `whoever writes is told from whoever reads, and neither has connected to the other`() {
    let table = SocketTable.piping([(writer, reader)])

    #expect(table.writers(to: [reader]) == Peers(pids: [writer]))
    #expect(table.writers(to: [writer]).isEmpty)
    #expect(table.readers(of: [writer]) == Peers(pids: [reader]))
    #expect(table.readers(of: [reader]).isEmpty)
    #expect(table.clients(of: [reader, writer]).isEmpty)
  }

  @Test func `what a program reads as its input is told from whatever else it reads`() {
    let table = SocketTable.piping([(writer, reader), (writer, other)], asInputOf: [reader])

    #expect(table.inputWriters(to: [reader]) == Peers(pids: [writer]))
    #expect(table.inputWriters(to: [other]).isEmpty)
    #expect(table.inputWriters(to: [writer]).isEmpty)
    #expect(table.writers(to: [reader]) == Peers(pids: [writer]))
  }

  @Test func `a pipe between processes that end together joins them with nobody`() {
    let table = SocketTable.piping([(writer, reader), (writer, writer)])

    #expect(table.peers(of: [writer, reader], countingPipes: true).isEmpty)
    #expect(table.writers(to: [writer, reader]).isEmpty)
    #expect(table.readers(of: [writer, reader]).isEmpty)
    #expect(table.peers(of: [writer], countingPipes: true) == Peers(pids: [reader]))
  }

  @Test func `everybody who holds the other end counts, and once for all pipes`() {
    // What a shell starts holds the same end as the shell does.
    let both = PipeEnd(pid: other, pipe: 2, peer: 1, isWriting: true)
    let table = SocketTable(
      pipes: SocketTable.piping([(writer, reader), (writer, reader)]).pipes + [both])

    #expect(table.peers(of: [reader], countingPipes: true) == Peers(pids: [writer, other]))
    #expect(table.writers(to: [reader]) == Peers(pids: [writer, other]))
  }

  @Test func `an end that nobody finds is held by somebody all the same`() {
    // It belongs to another user, whose processes nobody can read.
    let table = SocketTable(pipes: [
      PipeEnd(pid: reader, pipe: 1, peer: 2, isWriting: false),
      PipeEnd(pid: writer, pipe: 4, peer: 3, isWriting: true),
    ])

    #expect(table.peers(of: [reader], countingPipes: true) == Peers(unknown: 1))
    #expect(table.writers(to: [reader]) == Peers(unknown: 1))
    #expect(table.readers(of: [writer]) == Peers(unknown: 1))
  }

  // MARK: What that speaks against

  /// `node scripts/dev.mjs | tee dev.log` after the shell that has started both is gone.
  static let pipeline = Scene.leftBehind(Rules.leftServer, tee)
    .with { $0.sockets = .piping([(200, 210)]) }
  static let tee = VerdictOfFindingsTests.left(210, "/usr/bin/tee", ["tee", "dev.log"])

  @Test func `both sides of a pipe can go when nobody needs either`() {
    #expect(VerdictOfFindingsTests().canGo(Self.pipeline) == [200, 210])
  }

  @Test func `a pipe inside of what ends is no reason to keep it`() {
    // What it says itself goes to a program it has started for that.
    let scene = Scene.leftBehind(
      Rules.leftServer, .make(201, parent: 200, path: "/usr/bin/tee", cwd: Scene.storefront)
    ).with { $0.sockets = .piping([(201, 200), (200, 201), (201, 201)]) }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200, 201])
    // The same as long as nothing is Stale.
    let resting = scene.with { $0.idle[200] = .idle(since: Scene.ago(hours: 1), exactly: true) }
    #expect([200, 201].map { resting.verdict(of: $0)?.kind } == [.yourCall, .yourCall])
  }

  @Test func `whoever reads what a server in use writes cannot go, because that ends with it`() {
    let scene = Self.pipeline.with { $0.idle[200] = .busy(since: nil) }

    #expect(VerdictOfFindingsTests().canGo(scene).isEmpty)
    #expect(
      scene.verdict(of: 210)?.reason
        == "Its Session ended 5h 2m ago, but dev.mjs is connected to it.")
    #expect(
      scene.proposal(ending: 210)?.cautions.map(\.text).contains("dev.mjs is connected to it.")
        == true)
  }

  @Test func `a filter that still works keeps nobody from ending what writes`() {
    let scene = Self.pipeline.with { $0.idle[210] = .busy(since: nil) }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
  }

  /// `sudo tcpdump | tee dump.log`, where nobody can read what writes.
  @Test func `the one that writes may be somebody else's`() {
    let scene = Scene.leftBehind(Self.tee).with {
      $0.sockets = SocketTable(pipes: [PipeEnd(pid: 210, pipe: 1, peer: 2, isWriting: false)])
    }

    #expect(
      scene.verdict(of: 210)?.reason
        == "Its Session ended 5h 2m ago, but something on this Mac is connected to it.")
  }

  @Test func `somebody else's program that has started the reader can do without it, too`() {
    let scene = Scene.leftBehind(
      .make(200, path: "/usr/bin/sudo", cwd: Scene.storefront, user: 0),
      VerdictOfFindingsTests.left(210, parent: 200, "/opt/bin/worker")
    ).with {
      $0.sockets = SocketTable(pipes: [PipeEnd(pid: 210, pipe: 1, peer: 2, isWriting: false)])
    }

    #expect(VerdictOfFindingsTests().canGo(scene) == [210])
  }

  @Test func `whoever has started the reader can do without it`() {
    // Many a Harness holds the other end of all that its tools read and write.
    let scene = Scene.session(
      .idle, active: 3,
      .make(
        200, parent: 100, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"],
        cwd: Scene.storefront),
      .make(201, parent: 200, path: "/opt/bin/worker", cwd: Scene.storefront)
    ).with { $0.sockets = .piping([(100, 200), (100, 201), (200, 100)]) }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200, 201])
  }

  // MARK: Whoever reads

  /// `tail -f /dev/null | esbuild in.js --watch`. It ends as soon as its input does, so that is
  /// there for nothing but to keep it running.
  static let fed = Scene.leftBehind(tail, esbuild).with { $0.sockets = .piping([(200, 210)]) }
  static let tail = VerdictOfFindingsTests.left(200, "/usr/bin/tail", ["tail", "-f", "/dev/null"])
  static let esbuild = VerdictOfFindingsTests.left(
    210, Rules.node, ["node", "/work/storefront/node_modules/.bin/esbuild", "in.js", "--watch"])

  @Test func `what keeps the input of a working program open cannot go`() throws {
    let scene = Self.fed.with { $0.idle[210] = Rules.seen(minutes: 3) }

    #expect(VerdictOfFindingsTests().canGo(scene).isEmpty)
    #expect(
      scene.verdict(of: 200)?.reason
        == "Its Session ended 5h 2m ago, but esbuild is connected to it.")
    let tail = try #require(scene.findings.first { $0.title == "tail" })
    for subject in [CleanupSubject.findings([FindingReference(tail)]), .processes(tail.processes)] {
      #expect(
        try #require(scene.proposal(for: subject)).cautions == [
          Caution(key: "client:esbuild", text: "esbuild is connected to it.")
        ])
    }
  }

  @Test func `both can go when the one that reads rests as well`() {
    #expect(VerdictOfFindingsTests().canGo(Self.fed) == [200, 210])
  }

  @Test func `what is not Stale is in use as long as somebody reads what it writes`() {
    let verdict = Scene(
      processes: [.make(200, path: "/usr/bin/tail"), .make(210, path: "/opt/bin/worker")],
      sockets: .piping([(200, 210)])
    ).verdict(of: 200)

    #expect(verdict?.kind == .inUse)
    #expect(verdict?.reason == "worker is connected to it.")
  }

  /// `server | sudo tee /var/log/server.log`, where nobody can read what reads.
  @Test func `the one that reads may be somebody else's`() {
    let scene = Scene.leftBehind(Rules.leftServer).with { $0.sockets = Self.readByOthers }

    #expect(
      scene.verdict(of: 200)?.reason
        == "No work for 3h 2m, but something on this Mac is connected to it.")
  }

  static let readByOthers = SocketTable(
    pipes: [PipeEnd(pid: 200, pipe: 1, peer: 2, isWriting: true)])

  // MARK: Whoever reads and can do without it

  /// A server that was left behind, and whoever runs by this command line and reads what it writes.
  /// Nothing tells whose that is: macOS does not show what its own programs were started with.
  static func read(by command: [String], _ more: ProcessRecord...) -> Scene {
    Scene.leftBehind(
      Rules.leftServer, .make(210, path: "/opt/bin/" + command[0], arguments: command)
    ).with {
      $0.processes += more
      $0.sockets = .piping([(200, 210)])
    }
  }

  static let filters: [[String]] =
    [
      "tee", "cat", "grep", "egrep", "fgrep", "sed", "awk", "head", "tail", "less", "more", "jq",
      "sort", "cut", "tr", "uniq", "wc", "column", "fold", "rg",
      // Homebrew puts a letter in front of those that macOS has as well.
      "gtee", "gcat", "ggrep", "gsed", "gawk", "ghead", "gtail", "gsort", "gcut", "gtr",
    ].map { [$0] } + [
      ["perl", "/opt/bin/ts", "%H:%M:%S"],
      ["node", "/opt/bin/pino-pretty"],
      ["node", "/work/storefront/node_modules/.bin/pino-pretty", "--colorize"],
      ["node", "/work/storefront/node_modules/.bin/../pino-pretty/bin.js"],
      ["node", "/opt/lib/node_modules/bunyan/bin/bunyan"],
      ["node", "/work/storefront/node_modules/.bin/bunyan"],
    ]

  /// `vite | tee dev.log`, the way agents start a server.
  @Test(arguments: filters)
  func `a filter has nothing to do once nobody writes, so it holds nobody`(
    command: [String]
  ) throws {
    let scene = Self.read(by: command)

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
    #expect(try #require(scene.proposal(ending: 200)).cautions.isEmpty)
  }

  @Test(arguments: [
    ["node", "alert.mjs"], ["node", "/work/storefront/node_modules/.bin/esbuild"], ["bash"],
    ["node", "/work/storefront/tee.mjs"], ["python3", "jobs/cat.py"],
  ])
  func `any other program may need what it reads`(command: [String]) {
    #expect(VerdictOfFindingsTests().canGo(Self.read(by: command)).isEmpty)
  }

  @Test func `whoever reads from a filter reads what was written into that`() {
    let alert = ProcessRecord.make(220, path: Rules.node, arguments: ["node", "alert.mjs"])
    let scene = Self.read(by: ["tee", "dev.log"], .make(211, path: "/usr/bin/grep"), alert)

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
    // Two filters that write to each other are no reason to look for ever.
    for sockets in [
      SocketTable.piping([(200, 210), (210, 220)]),
      SocketTable.piping([(200, 210), (210, 211), (211, 210), (211, 220)]),
    ] {
      #expect(
        scene.with { $0.sockets = sockets }.verdict(of: 200)?.reason
          == "No work for 3h 2m, but alert.mjs is connected to it.")
    }
  }

  /// `server | npx pino-pretty`. All that a package runner or a shell has started gets the pipe it
  /// was started with itself.
  @Test func `whoever only runs the one that reads needs nothing`() {
    func scene(_ command: [String], reading: [Int32] = [210, 211, 212]) -> Scene {
      Scene.leftBehind(
        Rules.leftServer, .make(210, path: Rules.node, arguments: ["npm exec " + command[1]]),
        .make(211, parent: 210, path: "/bin/sh", arguments: ["sh", "-c", command[1]]),
        .make(212, parent: 211, path: Rules.node, arguments: command)
      ).with { $0.sockets = .piping(reading.map { (200, $0) }) }
    }
    let alert = ["node", "alert.mjs"]

    #expect(VerdictOfFindingsTests().canGo(scene(["node", "/opt/bin/pino-pretty"])) == [200])
    #expect(
      scene(alert).verdict(of: 200)?.reason
        == "No work for 3h 2m, but alert.mjs is connected to it.")
    // What a shell does when nothing that it has started reads there nobody can tell.
    #expect(
      scene(alert, reading: [211]).verdict(of: 200)?.reason
        == "No work for 3h 2m, but sh is connected to it.")
    // Any other program may read there itself, whatever it has started.
    let worker = Self.read(by: ["worker"], .make(211, parent: 210, path: "/usr/bin/tee"))
      .with { $0.sockets = .piping([(200, 210), (200, 211)]) }
    #expect(
      worker.verdict(of: 200)?.reason == "No work for 3h 2m, but worker is connected to it.")
  }

  @Test func `whoever has started the one that writes can do without it`() {
    let runner = ProcessRecord.make(60, path: "/opt/bin/runner")
    let started = VerdictOfFindingsTests.left(200, parent: 60, Rules.node, Rules.dev)
    let scene = Scene.leftBehind(runner, started).with { $0.sockets = .piping([(200, 60)]) }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
    let detached = scene.with { $0.processes[1] = Rules.leftServer }
    #expect(
      detached.verdict(of: 200)?.reason == "No work for 3h 2m, but runner is connected to it.")
  }

  /// It reads what `server | tee server.log` prints, and one of the two still hangs below it.
  @Test(arguments: [200, 210])
  func `and so can whoever has started any part of a pipeline`(part: Int32) {
    let scene = Scene.leftBehind(
      .make(60, path: "/opt/bin/runner"),
      VerdictOfFindingsTests.left(200, parent: part == 200 ? 60 : 1, Rules.node, Rules.dev),
      .make(210, parent: part == 210 ? 60 : 1, path: "/usr/bin/tee")
    ).with { $0.sockets = .piping([(200, 210), (210, 60)]) }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
  }

  @Test func `somebody else's program that has started the one that writes can do so, too`() {
    let scene = Scene.leftBehind(
      .make(60, path: "/usr/bin/sudo", cwd: Scene.storefront, user: 0),
      VerdictOfFindingsTests.left(200, parent: 60, "/opt/bin/worker")
    ).with { $0.sockets = Self.readByOthers }

    #expect(VerdictOfFindingsTests().canGo(scene) == [200])
  }

  /// A Harness reads what its tools print. The shell in between has ended, so nothing tells any
  /// more that it has started this one.
  @Test func `a server that an agent has started in the background can go`() {
    let server = ProcessRecord.make(
      200, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront, markers: ["ID": "a"])
    let inWindow = Scene.session(.idle, active: 5, server)
      .with { $0.sockets = .piping([(200, 100)]) }
    // Nothing but its Session tells what a window is that somebody runs from its sources.
    let inOwnBuild = inWindow.with {
      $0.processes[2] = .make(
        100, parent: 90, path: "/opt/bin/bun", arguments: ["bun", "/work/harness/src/index.ts"],
        cwd: Scene.storefront, terminal: true)
    }
    let inService = ProposalOfSessionTests.connected(running: false).with {
      $0.processes.append(
        .make(
          300, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront, markers: ["ID": "a"]))
      $0.sockets = .piping([(300, 200)])
    }

    #expect(VerdictOfFindingsTests().canGo(inWindow) == [200])
    #expect(VerdictOfFindingsTests().canGo(inOwnBuild) == [200])
    #expect(VerdictOfFindingsTests().canGo(inService) == [300])
  }

  @Test(arguments: [
    ["claude", "daemon"], ["codex", "app-server"], ["opencode", "serve"], ["opencode-pty"],
    ["node", "/opt/lib/node_modules/@anthropic-ai/claude-code/cli.js"],
  ])
  func `and so it can when another process of the Harness reads what it prints`(command: [String]) {
    #expect(VerdictOfFindingsTests().canGo(Self.read(by: command)) == [200])
  }

  /// `node feed.mjs | claude -p --input-format stream-json`. That is no tool of the Harness: it
  /// ends as soon as its input does.
  @Test(arguments: [
    ["claude", "-p", "--input-format", "stream-json"], ["codex", "exec", "-"], ["opencode", "run"],
  ])
  func `what a Harness reads as its input cannot go`(command: [String]) throws {
    let scene = Self.read(by: command)
      .with { $0.sockets = .piping([(200, 210)], asInputOf: [210]) }

    #expect(VerdictOfFindingsTests().canGo(scene).isEmpty)
    #expect(try #require(scene.proposal(ending: 200)).keys.contains { $0.hasPrefix("client:") })
  }

  @Test func `nor can it when a filter hands on what it writes`() {
    let scene = Self.read(
      by: ["jq", "-c", "."],
      .make(220, path: "/opt/bin/claude", arguments: ["claude", "-p"])
    ).with { $0.sockets = .piping([(200, 210), (210, 220)], asInputOf: [210, 220]) }

    #expect(
      scene.verdict(of: 200)?.reason
        == "No work for 3h 2m, but Claude Code is connected to it.")
  }
}
