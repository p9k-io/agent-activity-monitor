import AAMCore
import Foundation
import Testing

/// What a person keeps with one click: what is marked, and what stays because of that.
struct KeptTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let megabyte: UInt64 = 1 << 20

  /// `npm run dev` with its server is two findings: npm itself, and the server with its helper. npm
  /// exits as soon as the server does.
  static let npm = ProcessRecord.make(
    200, path: Rules.node, arguments: ["npm run dev"], cwd: Scene.storefront,
    footprint: 90 * megabyte, markers: Rules.ofGone)
  static let server = vite(201)
  static let helper = esbuild(202, parent: 201)
  static let left = Scene.leftBehind(npm, server, helper)

  static func vite(_ pid: Int32) -> ProcessRecord {
    .make(
      pid, parent: 200, path: Rules.node,
      arguments: ["node", "/work/storefront/node_modules/.bin/vite"], cwd: Scene.storefront,
      footprint: 600 * megabyte, markers: Rules.ofGone)
  }

  static func esbuild(_ pid: Int32, parent: Int32) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/work/storefront/node_modules/@esbuild/darwin-arm64/bin/esbuild",
      arguments: ["esbuild", "--service=0.25.0", "--ping"], cwd: Scene.storefront,
      footprint: 20 * megabyte, markers: Rules.ofGone)
  }

  /// npm was kept, and it has started its server anew since.
  static let restarted = Scene.leftBehind(npm, vite(301), esbuild(302, parent: 301)).with {
    $0.kept = [mark(npm, "npm")]
  }

  static func mark(_ process: ProcessRecord, _ name: String, hoursAgo: Double = 1) -> Kept {
    Kept(key: process.key, name: name, since: Scene.ago(hours: hoursAgo))
  }

  static func marks(on processes: ProcessRecord..., in scene: Scene) -> [Kept] {
    Kept.marks(on: processes, in: scene.reading.tree, since: Scene.now)
      .sorted { $0.key.pid < $1.key.pid }
  }

  // MARK: What is marked

  @Test func `whoever keeps something keeps what runs in it as well, from the same moment`() {
    #expect(Self.left.findings.map(\.processes.count).sorted() == [1, 2])

    #expect(
      Self.marks(on: Self.npm, in: Self.left) == [
        Kept(key: Self.npm.key, name: "npm", since: Scene.now),
        Kept(key: Self.server.key, name: "vite", since: Scene.now),
        Kept(key: Self.helper.key, name: "esbuild", since: Scene.now),
      ])
  }

  /// Whoever keeps the server has said nothing about npm, and what they keep is marked once.
  @Test func `what has started it is not marked`() {
    #expect(
      Self.marks(on: Self.server, Self.helper, in: Self.left).map(\.key.pid) == [201, 202])
  }

  @Test func `an engine that was started in it works for others and is not marked`() {
    let service = ProcessRecord.make(
      210, parent: 200, path: Rules.opencode.executablePath, arguments: Rules.opencode.arguments)
    let tool = ProcessRecord.make(211, parent: 210, path: "/opt/bin/worker")
    let scene = Scene.leftBehind(Self.npm, service, tool).with {
      $0.engines = [Engine(root: service.key, harness: .openCode, comesBack: true)]
    }

    #expect(Self.marks(on: Self.npm, in: scene).map(\.key.pid) == [200])
  }

  @Test func `what has ended already is not marked`() {
    let scene = Scene.leftBehind(
      Self.npm, .make(201, parent: 200, path: "/opt/bin/worker", zombie: true))

    #expect(Self.marks(on: Self.npm, in: scene).map(\.key.pid) == [200])
  }

  // MARK: What stays because of that

  @Test(arguments: [left.with { $0.kept = [mark(npm, "npm")] }, restarted])
  func `what something kept has started is offered neither by Clean Up All nor by a reminder`(
    scene: Scene
  ) {
    let canGo = scene.profiler.canGo

    #expect(scene.findings.count == 2)
    #expect(canGo.map(\.title) == [])
    #expect(CleanupReminder().text(for: canGo) == nil)
    // All of it could go otherwise.
    #expect(scene.with { $0.kept = [] }.profiler.canGo.count == 2)
  }

  @Test func `when that has ended, what it had started since can go`() {
    let scene = Scene.leftBehind(Self.server, Self.helper).with {
      $0.kept = [Self.mark(Self.npm, "npm")]
    }

    #expect(scene.profiler.canGo.map(\.title) == ["vite"])
  }

  // MARK: What its dialog says

  @Test func `whoever ends what something kept has started hears of that`() throws {
    let dialog = try #require(Self.restarted.proposal(ending: 301))

    #expect(dialog.signalled == [301, 302])
    #expect(
      dialog.cautions == [
        Caution(
          key: "keptAbove:npm", text: "You chose to keep npm. It started this and may end with it.")
      ])
  }

  /// What runs in it is a part of that, so nobody has to hear of it once more.
  @Test func `whoever ends what they have kept hears only of that`() throws {
    #expect(
      try #require(Self.restarted.proposal(ending: 200)).cautions == [
        Caution(key: "kept:npm", text: "You chose to keep npm.")
      ])
    // What an open Session has started in there is not Stale, so that is another matter.
    let worker = ProcessRecord.make(
      303, parent: 200, path: "/opt/bin/worker", markers: ["ID": "a"])
    let scene = Scene.session(.working, Self.npm, Self.vite(301), worker).with {
      ($0.memory, $0.kept) = (Self.restarted.memory, Self.restarted.kept)
    }
    #expect(
      try #require(scene.proposal(ending: 200)).keys.suffix(2) == ["kept:npm", "alsoEnds:worker"])
  }

  @Test func `each of those above it is told once, the nearest first`() throws {
    let shell = ProcessRecord.make(
      190, path: "/bin/zsh", arguments: ["zsh", "start.sh"], cwd: Scene.storefront,
      markers: Rules.ofGone)
    let npm = ProcessRecord.make(
      200, parent: 190, path: Rules.node, arguments: ["npm run dev"], cwd: Scene.storefront,
      markers: Rules.ofGone)
    let scene = Scene.leftBehind(shell, npm, Self.server, Self.helper).with {
      $0.kept = [Self.mark(shell, "zsh"), Self.mark(npm, "npm")]
    }

    #expect(
      try #require(scene.proposal(ending: 201)).cautions.map(\.text) == [
        "You chose to keep npm. It started this and may end with it.",
        "You chose to keep zsh. It started this and may end with it.",
      ])
    // What ends itself is not left to what may happen.
    #expect(
      try #require(scene.proposal(ending: 200)).cautions.map(\.text) == [
        "You chose to keep npm.",
        "You chose to keep zsh. It started this and may end with it.",
      ])
  }
}
