import AAMCore
import Foundation

/// The cases for iTerm2. It runs its terminals in a server of its own, which starts below it. Once
/// that has outlived a crash or an update it hangs below launchd, and the next iTerm2 is connected to
/// it. Nothing in the process table says so.
extension VerdictRulesTests {
  static let iTerm = ProcessRecord.make(80, path: "/Applications/iTerm.app/Contents/MacOS/iTerm2")
  static let nightly = ProcessRecord.make(
    70, path: "/Applications/iTerm Nightly.app/Contents/MacOS/iTerm2")
  static let folderOfITerm = "/Users/me/Library/Application Support/iTerm2/"
  static let quit = "Quit it if you do not need it."
  static let inIt = "The Session \"Checkout redesign\" in it is working."

  /// A Session in a terminal of iTerm2, and what else runs.
  ///
  /// - Parameters:
  ///   - server: The file of the server that the terminal is in.
  ///   - parent: What that hangs below.
  ///   - user: Whose it is, with all that runs in there.
  static func inITerm(
    _ state: SessionState = .working, server: String = folderOfITerm + "iTermServer-3.5.11",
    below parent: Int32 = 1, of user: UInt32 = 501, _ more: ProcessRecord...
  ) -> Scene {
    Scene.session(state).with {
      $0.processes =
        [
          iTerm, .make(81, parent: parent, path: server, user: user),
          .make(85, parent: 81, path: "/usr/bin/login", user: 0),
          .make(
            90, parent: 85, path: "/bin/zsh", user: user, terminal: true, ignoresPoliteRequest: true
          ),
          .make(
            100, parent: 90, path: "/opt/bin/claude", cwd: Scene.storefront, user: user,
            terminal: true),
        ] + more
    }
  }

  /// The same with a second Session, in a newer server.
  ///
  /// - Parameter parent: What that one hangs below. The iTerm2 that runs has started it itself, unless
  ///   it says otherwise.
  static func inTwoServers(_ state: SessionState = .working, newerBelow parent: Int32 = 80) -> Scene
  {
    let window = ProcessRecord.make(
      300, parent: 83, path: "/opt/bin/codex", cwd: Scene.storefront, terminal: true)
    return inITerm(
      state, .make(82, parent: parent, path: folderOfITerm + "iTermServer-3.6.2"),
      .make(83, parent: 82, path: "/bin/zsh", terminal: true), window
    ).with {
      $0.sessions.append(
        .make(
          "b", root: window, harness: .codex, project: Scene.storefront, title: "Rate limiter",
          state: state, resume: "codex resume b"))
    }
  }

  static let ofITerm: [Case] = [
    Case(
      "iTerm2 that is connected to a server from before, in which a Session works", .inUse, inIt,
      of: 80, in: inITerm()),
    Case(
      "the same while the Session waits", .inUse,
      "The Session \"Checkout redesign\" in it is waiting for your answer.", of: 80,
      in: inITerm(.waiting)),
    Case(
      "the same while the Session has work in the background", .inUse,
      "The Session \"Checkout redesign\" in it has work in the background.", of: 80,
      in: inITerm(.background)),
    Case(
      "the same while the Session rests", .yourCall, quit, of: 80, in: inITerm(.idle)),
    Case(
      "iTerm2 whose server hangs below it", .inUse, inIt, of: 80, in: inITerm(below: 80)),
    Case(
      "one with a server from before and one of its own", .inUse, "2 Sessions are working in it.",
      of: 80, in: inTwoServers()),
    Case(
      "each of two iTerm2 when nobody can tell which of them is connected", .inUse, inIt, of: 70,
      in: inITerm(.working, nightly)),
    Case(
      "one that somebody has renamed and put into a folder of their own", .inUse, inIt, of: 80,
      in: inITerm().with {
        $0.processes[0] = .make(80, path: "/Users/me/Applications/Shell.app/Contents/MacOS/iTerm2")
      }),
    Case(
      "the shell that has started iTerm2", .inUse, inIt, of: 60,
      in: inITerm(.working, .make(60, path: "/bin/zsh")).with {
        $0.processes[0] = .make(80, parent: 60, path: iTerm.executablePath)
      }),

    Case("the server itself", .inUse, inIt, of: 81, in: inITerm()),
    Case(
      "a helper of iTerm2", .yourCall, "It is part of iTerm.",
      in: inITerm(
        .working,
        .make(200, parent: 80, path: "/Applications/iTerm.app/Contents/Helpers/iTerm2"))),
    Case(
      "another terminal application beside it", .yourCall, quit, of: 70,
      in: inITerm(
        .working, .make(70, path: "/Applications/Ghostty.app/Contents/MacOS/ghostty"))),
    Case(
      "one of two iTerm2 while the server hangs below the other", .yourCall, quit, of: 80,
      in: inITerm(below: 70, nightly)),
    Case(
      "iTerm2 while the server is somebody else's", .yourCall, quit, of: 80,
      in: inITerm(of: 502)),
    Case(
      "iTerm2 while a file of that name lies somewhere else", .yourCall, quit, of: 80,
      in: inITerm(server: "/opt/bin/iTermServer-3.5.11")),
    Case(
      "iTerm2 while something else in that folder has outlived one", .yourCall, quit, of: 80,
      in: inITerm(server: folderOfITerm + "example")),
  ]
}
