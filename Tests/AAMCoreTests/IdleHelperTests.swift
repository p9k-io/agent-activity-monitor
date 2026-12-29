import AAMCore
import Foundation
import Testing

/// What waits for the next command of a developer and can go until then.
struct IdleHelperTests {
  typealias Scene = VerdictScene

  static let java = "/opt/jdk/bin/java"
  static let gradleDaemon = ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2"]
  static let gradle = ProcessRecord.make(200, path: java, arguments: gradleDaemon, rss: 700)
  static let worker = ProcessRecord.make(
    201, parent: 200, path: java,
    arguments: ["java", "org.gradle.process.internal.worker.GradleWorkerMain"], rss: 200)
  static let adb = ProcessRecord.make(
    210, path: "/opt/bin/adb", arguments: ["adb", "-L", "tcp:5037", "fork-server", "server"])

  static func idle(minutes: Double) -> IdleTime {
    .idle(since: Scene.ago(minutes: minutes), exactly: true)
  }

  func helpers(_ scene: Scene) -> [StaleFinding] {
    scene.findings.filter { $0.kind == .idleHelper }
  }

  @Test func `a build server that did nothing for ten minutes is found with what it started`()
    throws
  {
    let scene = Scene(
      processes: [Self.gradle, Self.worker],
      idle: [200: Self.idle(minutes: 25), 201: Self.idle(minutes: 10)])

    let finding = try #require(scene.findings.first)

    #expect(scene.findings.count == 1)
    #expect(finding.kind == .idleHelper)
    #expect(
      finding.reason
        == .helperIdle(
          since: Scene.ago(minutes: 10), startsAgain: "the next build starts it again"))
    #expect(finding.title == "Gradle daemon")
    #expect(finding.project == nil)
    #expect(finding.session == nil)
    #expect(finding.processes.map(\.pid) == [200, 201])
    #expect(finding.memoryBytes == 900)
    #expect(finding.canCleanUp)
  }

  /// How long the build server and its worker have done nothing.
  static let atWork: [(IdleTime, IdleTime)] = [
    (idle(minutes: 9), idle(minutes: 60)),
    (idle(minutes: 9.99), idle(minutes: 60)),
    (idle(minutes: 60), idle(minutes: 9)),
    (idle(minutes: 60), .busy(since: nil)),
    (.busy(since: nil), idle(minutes: 60)),
    (.notWatched, idle(minutes: 60)),
    (idle(minutes: 60), .notWatched),
  ]

  @Test(arguments: atWork)
  func `one that works, or that nobody has watched for ten minutes, is not`(
    itself: IdleTime, worker: IdleTime
  ) {
    let scene = Scene(
      processes: [Self.gradle, Self.worker], idle: [200: itself, 201: worker])

    #expect(scene.findings.isEmpty)
  }

  @Test func `what has ended in it and nobody has collected makes no difference`() {
    let zombie = ProcessRecord.make(202, parent: 200, path: "java", zombie: true)
    let scene = Scene(processes: [Self.gradle, zombie], idle: [202: .notWatched])

    #expect(helpers(scene).map(\.title) == ["Gradle daemon"])
  }

  static let known: [(String, [String], String)] = [
    (
      "/opt/dotnet/dotnet", ["dotnet", "/sdk/MSBuild.dll", "/nologo", "/nodemode:1"], "MSBuild node"
    ),
    ("/opt/dotnet/dotnet", ["dotnet", "/sdk/VBCSCompiler.dll", "-pipename:x"], "VBCSCompiler"),
    (java, gradleDaemon, "Gradle daemon"),
    (
      java,
      [
        "java", "-Dmvnd.home=/opt/mvnd", "org.codehaus.plexus.classworlds.launcher.Launcher",
      ], "Maven daemon"
    ),
    (java, ["java", "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"], "Kotlin daemon"),
    ("/opt/bazel/bin/java", ["bazel(storefront)", "-server", "-jar", "A.jar"], "Bazel server"),
    ("/opt/bin/turbo", ["turbo", "--skip-infer", "daemon"], "turbo daemon"),
    (
      "/opt/bin/node", ["node", "/work/node_modules/nx/dist/src/daemon/server/start.js"],
      "nx daemon"
    ),
    ("/opt/bin/adb", ["adb", "-L", "tcp:5037", "fork-server", "server"], "adb server"),
    ("/opt/bin/node", ["node", "/work/node_modules/eslint_d/bin/eslint_d.js"], "eslint_d"),
    ("/opt/bin/git", ["git", "fsmonitor--daemon", "run"], "git file watcher"),
  ]

  @Test(arguments: known)
  func `it is found by its name`(path: String, arguments: [String], name: String) {
    let scene = Scene(processes: [.make(200, path: path, arguments: arguments)])

    #expect(helpers(scene).map(\.title) == [name])
  }

  @Test func `every helper that may go is among those above`() {
    #expect(Set(Self.known.map(\.2)) == ProgramCatalog.idleHelpers)
  }

  @Test(arguments: [
    // It is started again as well, but nobody has written down that nothing is lost.
    ("/opt/bin/watchman", ["watchman", "--foreground"]),
    ("/opt/bin/postgres", ["postgres", "-D", "/work/data"]),
    ("/opt/bin/turbo", ["turbo", "run", "build"]),
    ("/opt/bin/gopls", ["gopls"]),
  ])
  func `no other program is found for being idle`(path: String, arguments: [String]) {
    #expect(Scene(processes: [.make(200, path: path, arguments: arguments)]).findings.isEmpty)
  }

  @Test func `one that somebody still holds on to is left out`() {
    let shell = ProcessRecord.make(90, path: "/bin/zsh", terminal: true)
    let started = ProcessRecord.make(
      200, parent: 90, path: Self.java, arguments: Self.gradleDaemon)

    #expect(Scene(processes: [shell, started]).findings.isEmpty)
  }

  @Test func `one that a live Session has started is left out`() {
    let ofSession = ProcessRecord.make(
      200, path: Self.java, arguments: Self.gradleDaemon, markers: ["ID": "a"])

    #expect(Scene.session(.idle, active: 5, ofSession).findings.isEmpty)
  }

  @Test func `one with something in it that a live Session has started is left out`() {
    let ofSession = ProcessRecord.make(
      201, parent: 200, path: "/opt/bin/worker", markers: ["ID": "a"])

    #expect(Scene.session(.idle, active: 5, Self.gradle, ofSession).findings.isEmpty)
  }

  @Test func `one that an engine runs is left out`() {
    let engine = ProcessRecord.make(150, path: "/opt/bin/opencode")
    let served = ProcessRecord.make(
      200, parent: 150, path: Self.java, arguments: Self.gradleDaemon)
    // The engine is what a daemon would be, if it were one of these programs.
    let itself = ProcessRecord.make(160, path: Self.java, arguments: Self.gradleDaemon)
    let scene = Scene(
      processes: [engine, served, itself],
      engines: [
        Engine(root: engine.key, harness: .openCode, comesBack: true),
        Engine(root: itself.key, harness: .openCode, comesBack: true),
      ])

    #expect(scene.findings.isEmpty)
  }

  @Test func `one that may be of a Session nobody can place is left out`() {
    let stranger = ProcessRecord.make(
      200, path: Self.java, arguments: Self.gradleDaemon, cwd: Scene.storefront,
      markers: ["ID": "x"])

    let scene = Scene(processes: [stranger], unknownMarkers: ["ID": ["x"]])

    #expect(scene.findings.isEmpty)
  }

  @Test func `one that a Session left behind is found once, with what else that left`() {
    let left = ProcessRecord.make(
      200, path: Self.java, arguments: Self.gradleDaemon, cwd: Scene.storefront,
      markers: ["ID": "gone"])

    let findings = Scene.leftBehind(left, Self.adb).findings

    #expect(findings.map(\.kind) == [.ownerlessLeftover, .idleHelper])
    #expect(findings.map { $0.processes.map(\.pid) } == [[200], [210]])
  }

  @Test func `one that runs in the folder of a Project says which Project it is`() {
    let there = ProcessRecord.make(
      200, path: Self.java, arguments: Self.gradleDaemon, cwd: Scene.storefront)

    let findings = Scene.session(.working, there).findings

    #expect(findings.map(\.kind) == [.idleHelper])
    #expect(findings.map(\.project) == [Project(root: Scene.storefront)])
  }
}
