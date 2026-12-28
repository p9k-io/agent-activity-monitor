import AAMCore
import Foundation

/// The cases for programs that keep terminals open when nobody looks at them. A person can come to
/// one of those at any time, also when an agent has started it.
extension VerdictRulesTests {
  static let terminals =
    "Its Session ended 5h 2m ago, but it holds terminals, and nobody can tell whether somebody "
    + "works in them."

  /// The way each of them runs when nobody is there.
  static let terminalServers: [ProcessRecord] = [
    .make(200, path: "/opt/bin/tmux", arguments: ["tmux", "new-session", "-d"], markers: ofGone),
    // It writes its name like this, so that it is told from the one a person looks at.
    .make(200, path: "/usr/bin/screen", arguments: ["SCREEN", "-dmS", "dev"], markers: ofGone),
    .make(
      200, path: "/opt/bin/zellij", arguments: ["/opt/bin/zellij", "--server", "/tmp/zellij/dev"],
      markers: ofGone),
    .make(200, path: "/opt/bin/abduco", arguments: ["abduco", "-n", "dev"], markers: ofGone),
    .make(200, path: "/opt/bin/dtach", arguments: ["dtach", "-n", "/tmp/dev"], markers: ofGone),
  ]

  /// One of them with a shell and an editor in it, as a Session that has ended left them behind.
  /// All that runs in there has the marker of whoever came first.
  static let withTerminals = Scene.leftBehind(
    .make(50, path: "/opt/bin/tmux", arguments: ["tmux", "new-session", "-d"], markers: ofGone),
    .make(51, parent: 50, path: "/bin/zsh", terminal: true, markers: ofGone),
    .make(52, parent: 51, path: "/opt/bin/nvim", terminal: true, markers: ofGone))

  /// The same with a dev server in there, which is a finding of its own.
  static let withServerInTerminal = withTerminals.with {
    $0.processes.append(
      .make(
        53, parent: 51, path: node, arguments: ["node", "/opt/bin/vite"], cwd: Scene.storefront,
        terminal: true, markers: ofGone))
  }

  /// macOS shows nobody the environment of its own programs, so nothing tells that this one was
  /// left behind as well.
  static let withScreen = Scene.leftBehind(
    .make(50, path: "/usr/bin/screen", arguments: ["SCREEN", "-dmS", "dev"], cwd: "/"),
    .make(51, parent: 50, path: "/bin/zsh", terminal: true),
    .make(52, parent: 51, path: "/opt/bin/nvim", terminal: true, markers: ofGone))

  /// The same Mac with the terminal server of a person in place of the terminal application.
  static func insideTmux(_ scene: Scene) -> Scene {
    scene.with { $0.processes[0] = .make(80, path: "/opt/bin/tmux", arguments: ["tmux"]) }
  }

  static let holdingTerminals: [Case] =
    terminalServers.map { server in
      Case(
        "a terminal server that was left behind: \(server.executablePath)", .yourCall, terminals,
        in: .leftBehind(server))
    } + [
      Case("one with an editor in it", .yourCall, terminals, of: 50, in: withTerminals),
      Case("the editor in there", .yourCall, terminals, of: 52, in: withTerminals),
      Case(
        "a dev server in there", .yourCall,
        "No CPU use for 3h 2m, but it runs in tmux, and nobody can tell whether somebody works "
          + "there.", of: 53, in: withServerInTerminal),
      Case(
        "an editor in the screen of macOS", .yourCall,
        "Its Session ended 5h 2m ago, but it runs in screen, and nobody can tell whether somebody "
          + "works there.", of: 52, in: withScreen),
      Case(
        "a leftover that has started one", .yourCall, terminals,
        in: .leftBehind(left, .make(201, parent: 200, path: "/opt/bin/tmux"))),
      Case(
        "a Session nobody touched for a day that has started one", .yourCall,
        "No activity for 1d 6h, but it holds terminals, and nobody can tell whether somebody works "
          + "in them.", of: 100,
        in: .session(
          .idle, active: 30, .make(200, path: "/opt/bin/tmux", markers: ["ID": "a"]))),
      Case(
        "a server that an idle Session runs in one it has started", .yourCall,
        "No CPU use for 3h 2m, but it runs in tmux, and nobody can tell whether somebody works "
          + "there.", of: 201,
        in: .session(
          .idle, active: 5, .make(200, path: "/opt/bin/tmux", markers: ["ID": "a"]),
          .make(
            201, parent: 200, path: node, arguments: ["node", "/opt/bin/vite"],
            cwd: Scene.storefront, terminal: true, markers: ["ID": "a"]))),
      Case(
        "a leftover in one that was not left behind", .yourCall,
        "Its Session ended 5h 2m ago, but it runs in tmux, and nobody can tell whether somebody "
          + "works there.",
        in: .leftBehind(
          .make(50, path: "/opt/bin/tmux", arguments: ["tmux", "new-session"]),
          .make(200, parent: 50, path: "/opt/bin/worker", markers: ofGone))),
      Case(
        "leftovers of which one runs in there", .yourCall,
        "Its Session ended 5h 2m ago, but it runs in tmux, and nobody can tell whether somebody "
          + "works there.",
        in: .leftBehind(
          .make(50, path: "/opt/bin/tmux", arguments: ["tmux", "new-session"]),
          .make(200, path: "/opt/bin/worker", markers: ofGone),
          .make(201, parent: 50, path: "/opt/bin/worker", markers: ofGone))),
      Case(
        "a server in one that launchd keeps running", .yourCall,
        "No CPU use for 3h 2m, but it runs in tmux, and nobody can tell whether somebody works "
          + "there.",
        in: Scene.session(.idle, active: 5).with {
          $0.processes += [
            .make(50, path: "/opt/homebrew/bin/tmux", arguments: ["tmux", "new-session"]),
            .make(
              200, parent: 50, path: node, arguments: dev, cwd: Scene.storefront, terminal: true,
              markers: ["ID": "a"]),
          ]
          $0.launch = Scene.item("com.example.terminal", pid: 50)
        }),

      // Whatever a Harness in there has started is no work of a person.
      Case(
        "a Session nobody touched for a day in the terminal server of a person", .canGo,
        "No activity for 1d 6h.", of: 100, in: insideTmux(.session(.idle, active: 30))),
      Case(
        "a server that a Session in there has started", .canGo, "No CPU use for 3h 2m.",
        in: insideTmux(.session(.idle, active: 5, server))),
    ]
}
