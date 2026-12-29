import Foundation

@testable import AAMCore

/// A made-up Mac with a port of every kind the table of ports has a line for.
enum PortScene {
  typealias Scene = VerdictScene

  /// A dev server of the Session Checkout redesign in storefront. The browser shows a page of it.
  static let vite = ProcessRecord.make(
    200, parent: 100, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"],
    cwd: Scene.storefront)
  /// The server of a Harness, which is a part of a program.
  static let openCode = ProcessRecord.make(
    210, path: "/opt/bin/opencode", arguments: ["opencode", "serve"])
  static let notes = ProcessRecord.make(
    310, path: "/Applications/Café Notes.app/Contents/MacOS/Café Notes")
  /// A process of the person that has to stay.
  static let loginWindow = ProcessRecord.make(
    320, path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow")
  static let daemon = ProcessRecord.make(330, path: "/usr/sbin/exampled", user: 0)
  static let ofSomebodyElse = ProcessRecord.make(340, path: "/opt/bin/example-db", user: 502)

  static let mac = Scene.session(
    .working, Scene.browser, vite, openCode, notes, loginWindow, daemon, ofSomebodyElse
  ).with {
    $0.sockets = SocketTable(
      listeners: [
        Listener(pid: 200, port: 5173, reach: .thisMac),
        Listener(pid: 210, port: 4096, reach: .network),
        Listener(pid: 310, port: 8080, reach: .network),
        Listener(pid: 320, port: 3283, reach: .thisMac),
      ],
      connections: [
        Connection(pid: 70, localPort: 50_000, remotePort: 5173, peerIsThisMac: true),
        Connection(pid: 200, localPort: 5173, remotePort: 50_000, peerIsThisMac: true),
      ])
    $0.foreign = [
      ForeignListener(pid: 330, name: "exampled", port: 631, reach: .network),
      ForeignListener(pid: 340, name: "example-db", port: 5432, reach: .thisMac),
      // It has started since the processes were listed.
      ForeignListener(pid: 999, name: "somebody", port: 5433, reach: .thisMac),
    ]
    $0.idle = [
      200: .busy(since: nil), 310: .idle(since: Scene.ago(hours: 3, minutes: 2), exactly: false),
      320: .notWatched,
    ]
  }

  static func list(_ scene: VerdictScene = mac) -> PortList {
    PortList(facts: scene.facts, profiles: scene.profiler.profiles())
  }
}
