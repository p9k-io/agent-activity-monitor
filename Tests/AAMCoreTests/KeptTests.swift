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

  static func vite(
    _ pid: Int32, parent: Int32 = 200, startedAfter seconds: TimeInterval = 0
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: Rules.node,
      arguments: ["node", "/work/storefront/node_modules/.bin/vite"], cwd: Scene.storefront,
      footprint: 600 * megabyte, startedAfter: seconds, markers: Rules.ofGone)
  }

  static func esbuild(
    _ pid: Int32, parent: Int32, startedAfter seconds: TimeInterval = 0
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/work/storefront/node_modules/@esbuild/darwin-arm64/bin/esbuild",
      arguments: ["esbuild", "--service=0.25.0", "--ping"], cwd: Scene.storefront,
      footprint: 20 * megabyte, startedAfter: seconds, markers: Rules.ofGone)
  }

  /// npm was kept, and it has started its server anew since.
  static let restarted = Scene.leftBehind(npm, newServer(), newHelper).with {
    $0.kept = [npmKept]
  }
  static let npmKept = mark(npm, "npm")
  /// Half an hour after npm was kept, in seconds after `epoch`.
  static let anew = Scene.ago(hours: 0.5).timeIntervalSince(epoch)
  static let newHelper = esbuild(302, parent: 301, startedAfter: anew)

  static func newServer(below parent: Int32 = 200) -> ProcessRecord {
    vite(301, parent: parent, startedAfter: anew)
  }

  static func mark(_ process: ProcessRecord, _ name: String, hoursAgo: Double = 1) -> Kept {
    Kept(key: process.key, name: name, since: Scene.ago(hours: hoursAgo))
  }

  static func marks(on processes: ProcessRecord..., in scene: Scene) -> [Kept] {
    Kept.marks(on: processes, in: scene.reading.tree, since: Scene.now)
      .sorted { $0.key.pid < $1.key.pid }
  }

  // MARK: What is marked

  @Test func `a tool that an application has started is kept as a part of it`() {
    let tool = ProcessRecord.make(12, parent: 11, path: SystemPlacesTests.search)
    let all = [SystemPlacesTests.editor, SystemPlacesTests.editorHelper, tool]

    let marks = Kept.marks(
      on: [tool], in: ProcessTree(all), since: Scene.now, catalog: .learned(all))

    #expect(marks.map(\.name) == ["Example Editor"])
  }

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

  // MARK: What goes on after it

  /// The same as `restarted` once npm has ended alone: it crashed, or somebody ended it by force.
  static let alone = Scene.leftBehind(newServer(below: 1), newHelper)
  /// The server with its helper, as something that has joined npm.
  static let joined = [
    Kept(key: newServer().key, name: "vite", since: npmKept.since),
    Kept(key: newHelper.key, name: "esbuild", since: npmKept.since),
  ]
  /// So long after the server has started.
  static let soon = Scene.ago(hours: 0.5) + 5
  static let later = Scene.ago(hours: 0.5) + 60

  /// What joins at the last of several looks, one after the other.
  static func joining(_ looks: (marks: [Kept], scene: Scene, at: Date)...) -> [Kept] {
    var followers = KeptFollowers()
    var last: [Kept] = []
    for look in looks {
      last = followers.join(look.marks, in: look.scene.reading.tree, now: look.at)
    }
    return last.sorted { $0.key.pid < $1.key.pid }
  }

  @Test func `what something kept has started stays kept when that has ended`() {
    #expect(
      Self.joining(([Self.npmKept], Self.restarted, Self.soon), ([], Self.alone, Self.soon))
        == Self.joined)

    #expect(Self.alone.profiler.canGo.map(\.title) == ["vite"])
    let scene = Self.alone.with { $0.kept = Self.joined }
    #expect(scene.profiler.canGo.isEmpty)
    #expect(scene.verdict(of: 301)?.reason == "You chose to keep it.")
    // It is what is left of the one thing the person has kept, and they give it back as one.
    let list = CleanupList(
      of: scene.findings, canGo: [], profiles: scene.profiler.profiles(), kept: Self.joined,
      tree: scene.reading.tree, now: Scene.now)
    #expect(list.kept.map(\.name) == ["vite"])
    #expect(list.kept.map { Set($0.processes) } == [Set(Self.joined.map(\.key))])
  }

  @Test func `a tool that a kept application has started joins it as a part of it`() {
    let tool = ProcessRecord.make(12, parent: 11, path: SystemPlacesTests.search)
    let all = [SystemPlacesTests.editor, SystemPlacesTests.editorHelper, tool]
    let kept = Kept(
      key: SystemPlacesTests.editor.key, name: "Example Editor", since: tool.startedAt - 60)
    var followers = KeptFollowers()

    let joined = followers.join(
      [kept], in: ProcessTree(all), now: tool.startedAt + 60, catalog: .learned(all))

    #expect(joined.first { $0.key == tool.key }?.name == "Example Editor")
  }

  /// The app may be started again before npm ends, and has seen neither of them then.
  @Test func `what has run for a minute is written down before that`() {
    #expect(Self.joining(([Self.npmKept], Self.restarted, Self.later - 1)) == [])
    #expect(Self.joining(([Self.npmKept], Self.restarted, Self.later)) == Self.joined)
    // Once is enough.
    #expect(
      Self.joining(([Self.npmKept] + Self.joined, Self.restarted, Self.later)) == [])
  }

  /// A person has kept npm, and the rest stays because of that.
  @Test func `for as long as npm runs, everything reads as if nothing had joined it`() throws {
    let scene = Self.restarted.with { $0.kept = [Self.npmKept] + Self.joined }

    #expect(scene.verdict(of: 301)?.reason == "You chose to keep npm, which started it.")
    #expect(scene.verdict(of: 301)?.reason == Self.restarted.verdict(of: 301)?.reason)
    for pid: Int32 in [200, 301] {
      #expect(
        try #require(scene.proposal(ending: pid)).cautions
          == #require(Self.restarted.proposal(ending: pid)).cautions)
    }
    let list = CleanupList(
      of: scene.findings, canGo: [], profiles: scene.profiler.profiles(), kept: scene.kept,
      tree: scene.reading.tree, now: Scene.now)
    #expect(list.kept.map(\.name) == ["npm run dev"])
    #expect(list.kept.map(\.memory) == ["710 MB"])
    #expect(list.kept.map { Set($0.processes) } == [Set(scene.kept.map(\.key))])
  }

  /// npm has started it, and it has gone on in the background: whoever was between the two ended.
  @Test func `what does not hang below it any more joins it as well`() {
    let now = Scene.leftBehind(Self.npm, Self.newServer(below: 1), Self.newHelper)

    #expect(
      Self.joining(([Self.npmKept], Self.restarted, Self.soon), ([Self.npmKept], now, Self.soon))
        == Self.joined)
  }

  @Test func `what has ended with it has not joined it`() {
    let ended = ProcessRecord.make(
      302, parent: 301, path: Rules.node, startedAfter: Self.anew, zombie: true)
    let now = Scene.leftBehind(Self.newServer(below: 1), ended)

    #expect(
      Self.joining(([Self.npmKept], Self.restarted, Self.soon), ([], now, Self.soon)) == [
        Self.joined[0]
      ])
    // npm still runs, and nobody has collected the helper for a minute.
    let below = Scene.leftBehind(Self.npm, Self.newServer(), ended)
    #expect(Self.joining(([Self.npmKept], below, Self.later)) == [Self.joined[0]])
  }

  @Test func `one that has ended and was not collected yet has ended`() {
    let ended = ProcessRecord.make(200, path: Rules.node, zombie: true)
    let now = Scene.leftBehind(ended, Self.newServer(below: 1), Self.newHelper)

    #expect(
      Self.joining(([Self.npmKept], Self.restarted, Self.soon), ([Self.npmKept], now, Self.soon))
        == Self.joined)
    #expect(
      Self.joining(([Self.npmKept], Self.restarted, Self.soon), ([], now, Self.soon))
        == Self.joined)
  }

  /// A person has kept the server by itself later on, and gives back each of the two alone.
  @Test func `what is kept already keeps its own moment, and so does what runs in it`() {
    let server = Self.mark(Self.newServer(), "vite", hoursAgo: 0.25)
    let helper = Kept(key: Self.joined[1].key, name: "esbuild", since: server.since)

    #expect(
      Self.joining(([Self.npmKept, server], Self.restarted, Self.later)) == [helper])
    #expect(
      Self.joining(
        ([Self.npmKept, server], Self.restarted, Self.soon), ([server], Self.alone, Self.soon))
        == [])
    // Also when nobody had kept it yet at the look before.
    #expect(
      Self.joining(
        ([Self.npmKept], Self.restarted, Self.soon),
        ([server, helper], Self.alone, Self.soon)) == [])
  }

  /// It still runs, and nobody keeps it any more.
  @Test func `what was given back is not kept again because of what it had started`() {
    #expect(
      Self.joining(
        ([Self.npmKept], Self.restarted, Self.soon), ([], Self.restarted, Self.later),
        ([], Self.alone, Self.later)) == [])
  }

  @Test func `whoever has its number has nothing to do with it`() {
    let other = ProcessRecord.make(200, path: Rules.node, startedAfter: 60)
    let scene = Scene.leftBehind(other, Self.newServer(), Self.newHelper)

    #expect(Self.joining(([Self.npmKept], scene, Self.later)) == [])
    #expect(
      Self.joining(([Self.npmKept], scene, Self.soon), ([], Self.alone, Self.soon)) == [])
  }

  @Test func `an engine that something kept has started works for others`() {
    let service = ProcessRecord.make(
      210, parent: 200, path: Rules.opencode.executablePath, arguments: Rules.opencode.arguments)
    let scene = Scene.leftBehind(Self.npm, service).with {
      $0.engines = [Engine(root: service.key, harness: .openCode, comesBack: true)]
    }

    #expect(Self.joining(([Self.npmKept], scene, Self.later)) == [])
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
