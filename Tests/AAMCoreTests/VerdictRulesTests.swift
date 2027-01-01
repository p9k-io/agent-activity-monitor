import AAMCore
import Foundation
import Testing

/// What the app says about ending a process. People end processes because of it, so every rule is
/// here with a case of its own, and so is every pair of rules of which the first one has to win.
struct VerdictRulesTests {
  typealias Scene = VerdictScene

  struct Case: Sendable, CustomTestStringConvertible {
    let situation: String
    let kind: Verdict.Kind
    let reason: String
    let pid: Int32
    let scene: Scene

    /// - Parameter pid: Whose Verdict it is.
    init(
      _ situation: String, _ kind: Verdict.Kind, _ reason: String, of pid: Int32 = 200,
      in scene: Scene
    ) {
      self.situation = situation
      self.kind = kind
      self.reason = reason
      self.pid = pid
      self.scene = scene
    }

    var testDescription: String { situation }
  }

  func check(_ row: Case) {
    let verdict = row.scene.verdict(of: row.pid)
    #expect(verdict?.kind == row.kind)
    #expect(verdict?.reason == row.reason)
  }

  @Test(arguments: untouchable)
  func `what must not be ended comes before everything else`(row: Case) { check(row) }

  @Test(arguments: keptAndStale)
  func `of what is Stale only that with nothing against it can go`(row: Case) { check(row) }

  @Test(arguments: objections)
  func `what speaks against ending something Stale is told`(row: Case) { check(row) }

  @Test(arguments: returning)
  func `what would come back says who starts it, although it is Stale`(row: Case) { check(row) }

  @Test(arguments: staying)
  func `what nobody starts again can go`(row: Case) { check(row) }

  @Test(arguments: holdingTerminals)
  func `what holds terminals may have a person in it`(row: Case) { check(row) }

  @Test(arguments: supervising)
  func `what supervisord runs may be of a person, whatever its marker says`(row: Case) {
    check(row)
  }

  @Test(arguments: rememberingResults)
  func `what a notebook remembers is up to a person`(row: Case) { check(row) }

  @Test func `what has ended in there is no reason to keep it`() {
    let scene = Scene.leftBehind(Self.leftSupervisord, Self.runs(200, for: 60, zombie: true))

    #expect(scene.verdict(of: 60)?.kind == .canGo)
  }

  @Test(arguments: startingEngines)
  func `what has started an engine may take it along`(row: Case) { check(row) }

  @Test(arguments: severalObjections)
  func `of several objections the one that says most is told`(row: Case) { check(row) }

  @Test(arguments: startedAgain)
  func `what comes back by itself says who starts it`(row: Case) { check(row) }

  @Test(arguments: engines)
  func `an engine goes by the Sessions in it`(row: Case) { check(row) }

  @Test(arguments: inSessions)
  func `what belongs to a Session goes by what that is doing`(row: Case) { check(row) }

  @Test(arguments: ofITerm)
  func `what runs in a terminal of iTerm2 runs in iTerm2, wherever its server hangs`(row: Case) {
    check(row)
  }

  @Test(arguments: others)
  func `everything else is up to a person, unless somebody uses it`(row: Case) { check(row) }

  // MARK: Who is judged

  static let app = "/Applications/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor"
  static let node = "/opt/bin/node"
  static let ofGone = Scene.markerOfGone
  /// A script that a Session which has ended left behind.
  static let left = ProcessRecord.make(
    200, path: node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
    markers: ofGone)
  static let sudo = ProcessRecord.make(200, parent: 100, path: "/usr/bin/sudo", user: 0)
  static let lsd = "/usr/libexec/lsd"
  static let rootHelper = ProcessRecord.make(
    200, path: "/Library/PrivilegedHelperTools/com.example.helper", user: 0)
  static let loginwindow =
    "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"

  static func keeping(_ processes: ProcessRecord...) -> [Kept] {
    processes.map { Kept(key: $0.key, name: $0.name, since: Scene.ago(hours: 1)) }
  }

  // MARK: What must not be ended

  static let untouchable: [Case] = [
    Case(
      "the first process of the Mac", .leaveIt, "It belongs to macOS, not to you.", of: 1,
      in: Scene(processes: [.make(1, parent: 0, path: "/sbin/launchd", user: 0)])),
    Case(
      "the first process of the Mac when nobody can read its path", .leaveIt,
      "It belongs to macOS, not to you.", of: 1,
      in: Scene(processes: [.make(1, parent: 0, path: "launchd", user: 0)])),
    Case(
      "the first process of the Mac when it runs as the one who looks", .leaveIt,
      "It belongs to macOS, not to you.", of: 1,
      in: Scene(processes: [.make(1, parent: 0, path: "/sbin/launchd")])),
    Case(
      "a program of macOS that runs as root", .leaveIt, "It belongs to macOS, not to you.",
      in: Scene(processes: [
        .make(
          200,
          path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/"
            + "Support/mds", user: 0)
      ])),
    Case(
      "a program of another person", .leaveIt, "It belongs to another user.",
      in: Scene(processes: [.make(200, path: node, user: 502)])),
    Case(
      "the login window of another person", .leaveIt, "It belongs to macOS, not to you.",
      in: Scene(processes: [.make(200, path: loginwindow, user: 502)])),
    Case(
      "what root ran and nobody has collected", .leaveIt, "It belongs to another user.",
      in: .session(.working, .make(200, parent: 100, path: "helper", user: 0, zombie: true))),
    Case(
      "what a Session that nobody touched for a day runs as another user", .leaveIt,
      "It belongs to macOS, not to you.", in: .session(.idle, active: 30, sudo)),
    Case(
      "the same in a Session that a person keeps", .leaveIt, "It belongs to macOS, not to you.",
      in: Scene.session(.idle, active: 30, sudo).with { $0.kept = keeping(Scene.window) }),
    Case(
      "the same in a Session that has waited for an answer since", .leaveIt,
      "It belongs to macOS, not to you.", in: .session(.waiting, active: 30, sudo)),
    Case(
      "the same in a Session that works", .leaveIt, "It belongs to macOS, not to you.",
      in: .session(.working, sudo)),
    Case(
      "the same while something of yours works below it", .leaveIt,
      "It belongs to macOS, not to you.",
      in: Scene.session(.idle, active: 2, sudo, .make(201, parent: 200, path: "/opt/bin/worker"))
        .with { $0.idle[201] = busy(minutes: 1) }),
    Case(
      "the same in a server of a Harness", .leaveIt, "It belongs to macOS, not to you.", of: 201,
      in: engine(runs: 2, .make(201, parent: 200, path: "/usr/bin/sudo", user: 0))),
    Case(
      "what opened a terminal tab in which somebody uses a server", .leaveIt,
      "It belongs to macOS, not to you.",
      in: Scene(
        processes: [
          Scene.terminal, Scene.browser, .make(200, parent: 80, path: "/usr/bin/login", user: 0),
          .make(201, parent: 200, path: "/bin/zsh", terminal: true),
          .make(202, parent: 201, path: node, terminal: true),
        ], sockets: .connecting([(70, 202)]))),
    Case(
      "a background item of the whole Mac that always runs", .leaveIt,
      "It belongs to another user.", in: on(Scene.item(), rootHelper)),
    Case(
      "a background item of the whole Mac that runs on a schedule", .leaveIt,
      "It belongs to another user.",
      in: on(Scene.item(restart: .never, every: 600), rootHelper)),
    Case(
      "a helper of an application that runs as root", .leaveIt, "It belongs to another user.",
      in: Scene(processes: [
        .make(200, path: "/Applications/Example.app/Contents/Library/exampled", user: 0)
      ])),
    Case(
      "the login window", .leaveIt, "Ending it logs you out.",
      in: Scene(processes: [.make(200, path: loginwindow)])),
    Case(
      "the part of macOS whose manual forbids it", .leaveIt,
      "Its manual says that it must not be ended.",
      in: on(Scene.item("com.apple.lsd", isApple: true), .make(200, path: lsd))),
    Case(
      "the same among leftovers that can go", .leaveIt,
      "Its manual says that it must not be ended.", of: 201,
      in: .leftBehind(left, .make(201, parent: 200, path: lsd))),
    Case(
      "the same after it has ended", .leaveIt, "Its manual says that it must not be ended.",
      in: Scene(processes: [.make(200, parent: 90, path: lsd, zombie: true)])),
    Case(
      "a tool of a person that is only called the same", .yourCall,
      "Idle for 3h 2m, and nothing says what it is for.",
      in: Scene(processes: [.make(200, path: "/opt/homebrew/bin/lsd", terminal: true)])),
    Case(
      "the app itself", .leaveIt, "This is Agent Activity Monitor itself.",
      in: Scene(processes: [.make(200, path: app)], protected: [200])),
    Case(
      "the app itself, which a person has chosen to keep", .leaveIt,
      "This is Agent Activity Monitor itself.",
      in: Scene(
        processes: [.make(200, path: app)], kept: keeping(.make(200, path: app)),
        protected: [200])),
    Case(
      "a terminal the app was started from, although a Session works in it", .leaveIt,
      "Agent Activity Monitor runs in it.", of: 80,
      in: Scene.session(.working, .make(200, parent: 90, path: app)).with {
        $0.protected = [200, 90, 80]
      }),
    Case(
      "an idle shell of a working Session that has started the app", .leaveIt,
      "Agent Activity Monitor runs in it.",
      in: Scene.session(
        .working, .make(200, parent: 100, path: "/bin/zsh"), .make(201, parent: 200, path: app)
      ).with { $0.protected = [201, 200, 100, 90, 80] }),
    Case(
      "a server of a Harness that has started the app and that somebody uses", .leaveIt,
      "Agent Activity Monitor runs in it.",
      in: engine(runs: 2, .make(201, parent: 200, path: app)).with {
        $0.protected = [201, 200]
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "a Session that nobody touched for a day and that has started the app", .leaveIt,
      "Agent Activity Monitor runs in it.", of: 100,
      in: Scene.session(.idle, active: 30, .make(200, parent: 100, path: app)).with {
        $0.protected = [200, 100, 90, 80]
      }),
    Case(
      "what has ended in a working Session", .leaveIt,
      "It has ended already and waits for Claude Code to collect it.",
      in: .session(.working, .make(200, parent: 100, path: "node", zombie: true))),
    Case(
      "a language server that has ended in an idle Session", .leaveIt,
      "It has ended already and waits for Claude Code to collect it.",
      in: .session(.idle, active: 2, .make(200, parent: 100, path: "gopls", zombie: true))),
    Case(
      "what has ended in a server of a Harness", .leaveIt,
      "It has ended already and waits for OpenCode to collect it.", of: 201,
      in: engine(runs: 2, .make(201, parent: 200, path: "node", zombie: true))),
    Case(
      "what has ended and is waited for by nobody known", .leaveIt,
      "It has ended already and waits to be collected.",
      in: Scene(processes: [.make(200, parent: 999, path: "node", zombie: true)])),
    Case(
      "what has ended among leftovers that can go", .leaveIt,
      "It has ended already and waits for import.mjs to collect it.", of: 201,
      in: .leftBehind(left, .make(201, parent: 200, path: "node", zombie: true))),
    Case(
      "what has ended among leftovers that a person keeps", .leaveIt,
      "It has ended already and waits for import.mjs to collect it.", of: 201,
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "node", zombie: true)).with {
        $0.kept = keeping(left)
      }),
  ]
}
