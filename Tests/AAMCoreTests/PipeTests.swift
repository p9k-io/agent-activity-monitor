import AAMCore
import Testing

/// `server | tee server.log`: whoever writes ends with its next line when nobody reads any more.
/// Whoever reads just hears that there is nothing more to come.
struct PipeTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  private let writer: Int32 = 10
  private let reader: Int32 = 11
  private let other: Int32 = 20

  // MARK: Who holds the other end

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

  @Test func `whoever writes needs the one that reads, and not the other way round`() {
    let table = SocketTable.piping([(writer, reader)])

    #expect(table.writers(to: [reader]) == Peers(pids: [writer]))
    #expect(table.writers(to: [writer]).isEmpty)
    #expect(table.clients(of: [reader]).isEmpty)
  }

  @Test func `a pipe between processes that end together joins them with nobody`() {
    let table = SocketTable.piping([(writer, reader), (writer, writer)])

    #expect(table.peers(of: [writer, reader], countingPipes: true).isEmpty)
    #expect(table.writers(to: [writer, reader]).isEmpty)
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
    let table = SocketTable(pipes: [PipeEnd(pid: reader, pipe: 1, peer: 2, isWriting: false)])

    #expect(table.peers(of: [reader], countingPipes: true) == Peers(unknown: 1))
    #expect(table.writers(to: [reader]) == Peers(unknown: 1))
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

  @Test func `whoever reads keeps nobody from ending what writes`() {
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
}
