import AAMCore
import Foundation
import Testing

/// What the section Projects says about Sessions and about the engines they run in.
struct ProjectWordingTests {
  static let now = epoch.addingTimeInterval(100 * 3600)
  static let engine = ProcessRecord.make(200, path: "/opt/bin/opencode")
  static let window = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)
  static let terminal = HostPlace(
    host: "Example Terminal", hostPID: 80, location: "Shop › checkout", reference: [:])

  /// - Parameter hours: How long ago somebody did something in it. Nil when nobody can tell.
  static func session(
    _ state: SessionState = .idle, of harness: HarnessID = .openCode, active hours: Double? = 5,
    ownsRoot: Bool = true, resume: String? = "opencode --session a", isOpenInApp: Bool? = false,
    mayBeOpenInEditor: Bool = false, mayShow: OtherConversation? = nil
  ) -> Session {
    Session(
      id: SessionID(harness: harness, value: "a"), root: ownsRoot ? window.key : engine.key,
      project: Project(root: "/work/storefront"), workingDirectory: "/work/storefront",
      title: resume == nil ? nil : "Checkout redesign", state: state,
      lastActivityAt: hours.map { now.addingTimeInterval(-$0 * 3600) }, resumeCommand: resume,
      markers: [:], ownsRoot: ownsRoot, engines: ownsRoot ? [] : [engine.key],
      isOpenInApp: isOpenInApp, mayBeOpenInEditor: mayBeOpenInEditor, mayShow: mayShow)
  }

  static func other(_ title: String?) -> OtherConversation {
    OtherConversation(id: SessionID(harness: .openCode, value: "b"), title: title)
  }

  // MARK: Sessions

  @Test(arguments: [
    (HarnessID.claudeCode, "Claude Code"), (.codex, "Codex"), (.openCode, "OpenCode"),
  ])
  func `a Session says who runs it, when it was active and where its terminal is`(
    harness: HarnessID, name: String
  ) {
    #expect(
      Self.session(of: harness).detail(at: Self.terminal, now: Self.now)
        == "\(name) · last active 5h 0m ago · Example Terminal › Shop › checkout")
    #expect(
      Self.session(.working, of: harness).detail(at: nil, now: Self.now)
        == "\(name) · last active now")
  }

  @Test func `when it was active is a dash when nobody can tell`() {
    #expect(
      Self.session(.unknown, active: nil).detail(at: nil, now: Self.now)
        == "OpenCode · last active –")
  }

  @Test func `without a window it says so in the place of the terminal`() {
    #expect(
      Self.session(.working, ownsRoot: false).detail(at: nil, now: Self.now)
        == "OpenCode · last active now · No window")
    #expect(
      Self.session(active: 1, ownsRoot: false, isOpenInApp: true).detail(at: nil, now: Self.now)
        == "OpenCode · last active 1h 0m ago · Open in the OpenCode app")
    #expect(
      Self.session(active: 1, ownsRoot: false, isOpenInApp: nil).detail(at: nil, now: Self.now)
        == "OpenCode · last active 1h 0m ago · May be open in the OpenCode app")
  }

  @Test(
    arguments: [
      (false, "May be open in an editor"), (nil, "May be open in the OpenCode app or in an editor"),
      (true, "Open in the OpenCode app"),
    ] as [(Bool?, String)])
  func `while an editor may have it open it says that`(isOpenInApp: Bool?, place: String) {
    let session = Self.session(
      active: 1, ownsRoot: false, isOpenInApp: isOpenInApp, mayBeOpenInEditor: true)

    #expect(session.detail(at: nil, now: Self.now) == "OpenCode · last active 1h 0m ago · \(place)")
    // One with a window is where that is.
    #expect(
      Self.session(active: 1, isOpenInApp: isOpenInApp, mayBeOpenInEditor: true)
        .detail(at: Self.terminal, now: Self.now)
        == "OpenCode · last active 1h 0m ago · Example Terminal › Shop › checkout")
  }

  @Test func `a window nobody can place tells what it may show and why nothing reopens it`() {
    let window = Self.session(.unknown, resume: nil, mayShow: Self.other("Fix the login"))

    #expect(window.displayTitle == "OpenCode window")
    #expect(
      window.doubt
        == "It may show \"Fix the login\". Which conversation it shows cannot be told.")
    #expect(
      Self.session(.unknown, resume: nil).doubt == "Which conversation it shows cannot be told.")
  }

  @Test func `a window that is known for one conversation tells which other one it may show`() {
    #expect(
      Self.session(mayShow: Self.other("Fix the login")).doubt == "It may show \"Fix the login\".")
    #expect(Self.session().doubt == nil)
  }

  @Test func `a Session without a window leaves nothing open about one`() {
    #expect(Self.session(ownsRoot: false, resume: nil).doubt == nil)
  }

  // MARK: Engines

  static func inventory(
    comesBack: Bool = true, _ sessions: Session...
  ) -> (EngineInventory, Inventory) {
    let shared = EngineInventory(
      engine: Engine(root: engine.key, harness: .openCode, comesBack: comesBack),
      processes: [AttributedProcess(process: engine, evidence: .tree, kind: .harness)])
    let project = ProjectInventory(
      project: Project(root: "/work/storefront"),
      sessions: sessions.map { SessionInventory(session: $0, processes: []) }, loose: [])
    return (
      shared, Inventory(takenAt: now, projects: [project], engines: [shared], unattributed: [])
    )
  }

  @Test func `the service all windows share is called that, and any other server what it is`() {
    #expect(Self.inventory().0.engine.heading == "Shared OpenCode service")
    #expect(Self.inventory(comesBack: false).0.engine.heading == "OpenCode server")
  }

  @Test func `an engine says how many Sessions run in it, wherever their Projects are`() {
    let working = Self.session(.working, ownsRoot: false)
    let resting = Self.session(ownsRoot: false)
    func detail(_ sessions: Session...) -> String {
      let project = ProjectInventory(
        project: Project(root: "/work/api"),
        sessions: sessions.map { SessionInventory(session: $0, processes: []) }, loose: [])
      let (engine, inventory) = Self.inventory(resting)
      return Inventory(
        takenAt: Self.now, projects: inventory.projects + [project], engines: inventory.engines,
        unattributed: []
      ).detail(of: engine)
    }

    #expect(detail() == "1 Session runs in it")
    #expect(detail(resting) == "2 Sessions run in it")
    #expect(detail(working) == "2 Sessions run in it, 1 of them is working")
    #expect(detail(working, working) == "3 Sessions run in it, 2 of them are working")
  }

  @Test func `a Session that has nothing to do with an engine does not count in it`() {
    let (engine, inventory) = Self.inventory(Self.session(.working))

    #expect(inventory.detail(of: engine) == "No Session runs in it")
  }

  @Test func `an engine whose only Session works says that as well`() {
    let (engine, inventory) = Self.inventory(Self.session(.working, ownsRoot: false))

    #expect(inventory.detail(of: engine) == "1 Session runs in it and is working")
  }

  // MARK: Processes

  @Test func `what belongs to no Session tells whether Sessions have left some of it behind`() {
    func detail(_ processes: AttributedProcess...) -> String {
      ProjectInventory(project: Project(root: "/work/api"), sessions: [], loose: processes)
        .looseDetail
    }
    let server = AttributedProcess(
      process: .make(300, path: "/opt/bin/node"), evidence: .inferred, kind: .devServer)
    let leftover = AttributedProcess(
      process: .make(301, path: "/opt/bin/node"), evidence: .remembered, kind: .mcpServer,
      isOrphan: true)

    #expect(detail(server) == "Running inside the Project")
    #expect(
      detail(server, leftover)
        == "Left behind by Sessions that ended, or running inside the Project")
  }

  @Test(arguments: [(0, "0 processes"), (1, "1 process"), (12, "12 processes")])
  func `a number of processes is told in words`(count: Int, expected: String) {
    #expect(Format.processes(count) == expected)
  }
}
