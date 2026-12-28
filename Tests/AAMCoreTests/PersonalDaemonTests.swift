import AAMCore
import Foundation
import Testing

/// What launchd runs for the whole Mac can run under the account of a person. `launchctl` tells a
/// person nothing about it, so its file has to.
struct PersonalDaemonTests {
  typealias Scene = VerdictScene

  static let node = "/opt/bin/node"

  static func daemon(
    program: String? = node, script: String? = nil, restart: LaunchItem.Restart = .always,
    isPersonal: Bool = true
  ) -> LaunchItem {
    LaunchItem(
      label: "com.example.api", file: "/Library/LaunchDaemons/com.example.api.plist",
      program: program, script: script, restart: restart, isSystemWide: true,
      isPersonal: isPersonal)
  }

  static func state(_ item: LaunchItem, readAt: Date = Scene.now) -> LaunchState {
    LaunchState(readAt: readAt, items: [item.label: item])
  }

  // MARK: Which process it is

  static let server = "/work/storefront/scripts/dev.mjs"

  @Test(
    arguments: [
      ("the program", daemon(program: "/opt/lib/api"), "/opt/lib/api", ["api", "--port", "80"]),
      (
        "a link to the program", daemon(program: "/opt/bin/api"), "/opt/lib/1.2/api",
        ["/opt/bin/api", "--port", "80"]
      ),
      ("the script of an interpreter", daemon(script: server), "/opt/lib/node", ["node", server]),
      (
        "a script that names its interpreter itself", daemon(program: "/work/bin/run"), "/bin/bash",
        ["/bin/bash", "/work/bin/run", "now"]
      ),
    ] as [(String, LaunchItem, String, [String])])
  func `its command line tells which process it is`(
    situation: String, item: LaunchItem, path: String, arguments: [String]
  ) {
    let process = ProcessRecord.make(200, path: path, arguments: arguments)

    #expect(Self.state(item).label(of: process) == "com.example.api")
    #expect(Self.state(item).item(of: process) == item)
  }

  @Test(
    arguments: [
      ("another program", daemon(program: "/opt/lib/api"), .make(200, path: "/opt/lib/apis")),
      (
        "another script", daemon(script: server),
        .make(200, path: node, arguments: [node, "/work/storefront/scripts/build.mjs"])
      ),
      (
        "one that somebody else has started", daemon(program: "/opt/lib/api"),
        .make(200, parent: 90, path: "/opt/lib/api")
      ),
      (
        "one that started since launchd was asked", daemon(program: "/opt/lib/api"),
        .make(200, path: "/opt/lib/api", startedAfter: 501 * 3600)
      ),
      (
        "one of an item that runs as root", daemon(program: "/opt/lib/api", isPersonal: false),
        .make(200, path: "/opt/lib/api")
      ),
      ("one whose file names no program", daemon(program: nil), .make(200, path: "/opt/lib/api")),
    ] as [(String, LaunchItem, ProcessRecord)])
  func `nothing else is taken for it`(
    situation: String, item: LaunchItem, process: ProcessRecord
  ) {
    #expect(Self.state(item).label(of: process) == nil)
  }

  @Test func `what launchctl tells comes first`() {
    let item = Self.daemon(program: "/opt/lib/api")
    let state = LaunchState(
      readAt: Scene.now, labelByPID: [200: "com.example.sync"], items: [item.label: item])

    #expect(state.label(of: .make(200, path: "/opt/lib/api")) == "com.example.sync")
  }

  // MARK: What becomes of it

  /// A server in a Project that nobody has used for hours, as launchd would start it.
  static let idle = Scene.session(
    .idle, active: 5,
    .make(200, path: node, arguments: [node, "scripts/dev.mjs"], cwd: Scene.storefront))

  @Test func `it is no Idle dev server, and its Verdict says how to be rid of it`() throws {
    let scene = Self.idle.with { $0.launch = Self.state(Self.daemon(script: Self.server)) }
    let profile = try #require(scene.profile(of: 200))

    #expect(Self.idle.findings.map(\.kind) == [.idleDevServer])
    #expect(scene.findings.isEmpty)
    #expect(profile.verdict.kind == .comesBack)
    #expect(profile.verdict.reason == "A background item starts it again: com.example.api.")
    #expect(
      profile.verdict.command == "sudo launchctl bootout system/'com.example.api'; "
        + "sudo launchctl disable system/'com.example.api'")
    #expect(profile.launchItem?.label == "com.example.api")
  }

  // MARK: When nobody can tell which process it is

  /// It runs a script that turns into another program.
  static let hidden = state(daemon(program: "/work/bin/start"))

  @Test(arguments: StaleBackgroundItemsTests.candidates)
  func `what may be it is not found, and what a Session has started is`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    func found(_ markers: [String: String], terminal: Bool = false) -> [StaleFinding.Kind] {
      StaleBackgroundItemsTests.scene((kind, path, arguments, markers), terminal: terminal)
        .with { $0.launch = Self.hidden }.findings.map(\.kind)
    }

    #expect(found([:]) == [])
    #expect(found(["ID": "gone"]) == [kind == .idleHelper ? .ownerlessLeftover : kind])
    // launchd gives nothing a terminal.
    if kind == .idleHelper { #expect(found([:], terminal: true) == [kind]) }
  }

  @Test func `nor is what that has started`() {
    let agent = ProcessRecord.make(50, path: "/opt/bin/agent", cwd: Scene.storefront)
    let server = ProcessRecord.make(
      200, parent: 50, path: Self.node, arguments: ["node", "scripts/dev.mjs"],
      cwd: Scene.storefront)
    let scene = Scene.session(.idle, active: 5, agent, server)

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200]])
    #expect(scene.with { $0.launch = Self.hidden }.findings.isEmpty)
  }

  @Test func `as soon as one process is known to be it, the others are not in doubt`() {
    let known = ProcessRecord.make(210, path: "/bin/bash", arguments: ["bash", "/work/bin/start"])
    let scene = Self.idle.with {
      $0.processes.append(known)
      $0.launch = Self.hidden
    }

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200]])
  }

  @Test func `launchd has nothing more to say about it, so nobody asks again`() {
    let scene = Self.idle.with { $0.launch = Self.hidden }

    #expect(
      !StalenessRules(ownUser: 501).judge(
        scene.reading, memory: scene.knownMemory, launch: scene.launch, now: Scene.now
      ).needsYoungerLaunchState)
  }
}
