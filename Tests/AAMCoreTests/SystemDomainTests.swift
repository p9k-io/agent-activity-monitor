import AAMCore
import Foundation
import Testing

/// What launchd runs for the whole Mac can run under the account of a person, or run something
/// there. It is there on purpose as well.
struct SystemDomainTests {
  typealias Scene = VerdictScene

  static let label = "com.example.api"

  static func daemon(
    _ label: String = label, program: String? = "/bin/zsh", restart: LaunchItem.Restart = .always
  ) -> LaunchItem {
    LaunchItem(
      label: label, file: "/Library/LaunchDaemons/\(label).plist", program: program,
      restart: restart, isSystemWide: true)
  }

  /// launchd runs these daemons for the whole Mac, and one that does not run right now.
  static func running(_ daemons: [Int32: LaunchItem]) -> LaunchState {
    let nightly = daemon("com.example.backup", program: "/opt/bin/backup", restart: .never)
    return LaunchState(
      readAt: Scene.now,
      system: .init(
        labelByPID: daemons.mapValues(\.label),
        items: Dictionary(
          (daemons.values + [nightly]).map { ($0.label, $0) }, uniquingKeysWith: { $1 })),
      hasDaemonOfPerson: true)
  }

  // MARK: Which process it is

  @Test func `launchd tells which process it is, for the person and for the whole Mac`() {
    let agent = LaunchItem(
      label: Self.label, file: "/Users/me/Library/LaunchAgents/api.plist", program: "/bin/zsh")
    let daemon = Self.daemon()
    // The same label stands for something else in each of the two.
    let state = LaunchState(
      readAt: Scene.now,
      person: .init(
        labelByPID: [200: Self.label, 220: "com.example.sync"], items: [Self.label: agent]),
      system: .init(
        labelByPID: [210: Self.label, 230: "com.example.unknown"], items: [Self.label: daemon]))

    #expect(state.item(of: .make(200, path: "/bin/zsh")) == agent)
    #expect(state.item(of: .make(210, path: "/bin/zsh")) == daemon)
    #expect(
      [200, 210, 220, 230, 240].map { state.label(of: .make($0, path: "/bin/zsh")) }
        == [Self.label, Self.label, "com.example.sync", "com.example.unknown", nil])
    #expect(state.item(of: .make(220, path: "/bin/zsh")) == nil)
    #expect(state.item(of: .make(230, path: "/bin/zsh")) == nil)
    // Another process had its number when launchd was asked.
    #expect(state.label(of: .make(210, path: "/bin/zsh", startedAfter: 501 * 3600)) == nil)
  }

  // MARK: What becomes of it

  /// A server in a Project that nobody has used for hours, as a shell that launchd runs turns into
  /// it. Its command line says nothing about launchd any more.
  static let server = ProcessRecord.make(
    200, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront)
  static let idle = Scene.session(.idle, active: 5, server)

  @Test func `a daemon is no Idle dev server, and its Verdict says how to be rid of it`() throws {
    let scene = Self.idle.with { $0.launch = Self.running([200: Self.daemon()]) }
    let profile = try #require(scene.profile(of: 200))

    #expect(Self.idle.findings.map(\.kind) == [.idleDevServer])
    #expect(scene.findings.isEmpty)
    #expect(profile.verdict.kind == .comesBack)
    #expect(profile.verdict.reason == "A background item starts it again: com.example.api.")
    #expect(
      profile.verdict.command == "sudo launchctl bootout system/'com.example.api'; "
        + "sudo launchctl disable system/'com.example.api'")
    #expect(profile.launchItem == Self.daemon())
  }

  @Test(arguments: StaleBackgroundItemsTests.candidates)
  func `nothing that a daemon is or has started is found`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let candidate = (kind, path: path, arguments, markers: markers)
    /// It runs as root and starts its work under the account of the person.
    let root = ProcessRecord.make(50, path: "/usr/bin/sudo", user: 0)

    #expect(
      StaleBackgroundItemsTests.scene(candidate)
        .with { $0.launch = Self.running([200: Self.daemon()]) }.findings.isEmpty)
    #expect(
      StaleBackgroundItemsTests.scene(candidate, below: root)
        .with { $0.launch = Self.running([50: Self.daemon()]) }.findings.isEmpty)
  }

  @Test func `nor is what it has started behind a terminal, whether launchd says so or not`() {
    let scene = StaleBackgroundItemsTests.serverBehindTerminal()

    #expect(scene.with { $0.launch = Self.running([50: Self.daemon()]) }.findings.isEmpty)
    #expect(scene.with { $0.launch = Self.silent(hasDaemon: true) }.findings.isEmpty)
  }

  @Test func `what a person has started over the network is there because of that person`() {
    let mac = [
      ProcessRecord.make(50, path: "/usr/libexec/sshd-session", user: 0),
      .make(51, parent: 50, path: "/usr/libexec/sshd-session"),
      .make(90, parent: 51, path: "/bin/zsh", terminal: true),
      .make(100, parent: 90, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true),
      .make(
        200, parent: 100, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"],
        cwd: Scene.storefront),
    ]
    let scene = Self.idle.with {
      $0.processes = mac
      $0.launch = Self.running([50: Self.daemon("com.openssh.sshd.EXAMPLE")])
    }

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200]])
  }

  // MARK: What is no daemon

  @Test func `whoever runs the same program as a daemon is not taken for it`() {
    let scene = Scene.leftBehind(
      .make(
        300, path: "/bin/zsh", arguments: ["/bin/zsh", "-c", "npm run watch"],
        markers: Scene.markerOfGone)
    ).with { $0.launch = Self.running([200: Self.daemon()]) }

    #expect(scene.verdict(of: 300)?.kind == .canGo)
    #expect(scene.verdict(of: 300)?.command == nil)
  }

  @Test func `of two daemons with the same program each has its own command`() {
    let scene = Scene(processes: [
      .make(400, path: "/opt/bin/worker", arguments: ["/opt/bin/worker", "--queue", "a"]),
      .make(401, path: "/opt/bin/worker", arguments: ["/opt/bin/worker", "--queue", "b"]),
    ]).with {
      $0.launch = Self.running([
        400: Self.daemon("com.example.queue-a", program: "/opt/bin/worker"),
        401: Self.daemon("com.example.queue-b", program: "/opt/bin/worker"),
      ])
    }

    #expect(scene.verdict(of: 400)?.command?.contains("queue-a") == true)
    #expect(scene.verdict(of: 401)?.command?.contains("queue-b") == true)
  }

  /// A helper that nobody known has started, and the server of a Session in a terminal.
  static let waiting = Scene.session(
    .idle, active: 5,
    .make(
      200, parent: 100, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"],
      cwd: Scene.storefront, markers: ["ID": "a"]),
    .make(500, path: "/opt/bin/adb", arguments: ["adb", "fork-server", "server"]))

  @Test func `a daemon that does not run right now hides nobody`() {
    let scene = Self.waiting.with { $0.launch = Self.running([:]) }

    #expect(scene.verdict(of: 200)?.kind == .canGo)
    #expect(scene.verdict(of: 500)?.kind == .canGo)
  }

  // MARK: When launchd does not say what it runs for the whole Mac

  static func silent(hasDaemon: Bool) -> LaunchState {
    LaunchState(readAt: Scene.now, system: nil, hasDaemonOfPerson: hasDaemon)
  }

  @Test(arguments: StaleBackgroundItemsTests.candidates)
  func `what may be a daemon of the person is not found then`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    func found(
      _ markers: [String: String], below parent: ProcessRecord? = nil, terminal: Bool = false,
      hasDaemon: Bool = true
    ) -> [StaleFinding.Kind] {
      StaleBackgroundItemsTests.scene(
        (kind, path, arguments, markers), below: parent, terminal: terminal
      ).with { $0.launch = Self.silent(hasDaemon: hasDaemon) }.findings.map(\.kind)
    }
    let agent = StaleBackgroundItemsTests.agent

    // With a marker each of them is what a Session left behind.
    let marked = [kind == .idleHelper ? .ownerlessLeftover : kind]
    #expect(found(["ID": "gone"]) == marked)
    #expect(found(["ID": "gone"], below: agent) == [])
    #expect(found(["ID": "gone"], below: agent, terminal: true) == marked)
    #expect(found(["ID": "gone"], below: agent, hasDaemon: false) == marked)
    guard kind == .idleHelper else { return }
    #expect(found([:]) == [])
    #expect(found([:], terminal: true) == [kind])
    #expect(found([:], hasDaemon: false) == [kind])
  }

  @Test func `nor is what the process of another user has started`() {
    let root = ProcessRecord.make(50, path: "/usr/bin/sudo", user: 0)
    let scene = StaleBackgroundItemsTests.scene(
      StaleBackgroundItemsTests.candidates[0], below: root)

    #expect(scene.findings.map(\.kind) == [.ownerlessLeftover])
    #expect(scene.with { $0.launch = Self.silent(hasDaemon: false) }.findings.isEmpty)
  }

  @Test func `whoever hangs below a terminal is no daemon, and nobody asks again`() {
    let scene = Self.waiting.with { $0.launch = Self.silent(hasDaemon: true) }

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200]])
    #expect(
      !StalenessRules(ownUser: 501).judge(
        scene.reading, memory: scene.knownMemory, launch: scene.launch, now: Scene.now
      ).needsYoungerLaunchState)
  }
}
