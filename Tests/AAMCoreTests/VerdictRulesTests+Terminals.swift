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

  static let holdingTerminals: [Case] =
    terminalServers.map { server in
      Case(
        "a terminal server that was left behind: \(server.executablePath)", .yourCall, terminals,
        in: .leftBehind(server))
    } + [
      Case("one with an editor in it", .yourCall, terminals, of: 50, in: withTerminals),
      Case("the editor in there", .yourCall, terminals, of: 52, in: withTerminals),
      Case(
        "a leftover that has started one", .yourCall, terminals,
        in: .leftBehind(left, .make(201, parent: 200, path: "/opt/bin/tmux"))),
      Case(
        "a Session nobody touched for a day that has started one", .yourCall,
        "No activity for 1d 6h, but it holds terminals, and nobody can tell whether somebody works "
          + "in them.", of: 100,
        in: .session(
          .idle, active: 30, .make(200, path: "/opt/bin/tmux", markers: ["ID": "a"]))),
    ]
}
