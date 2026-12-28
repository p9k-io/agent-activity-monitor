import AAMCore
import Foundation

/// The cases for a process manager that starts everything with its own environment. An agent has
/// started it, so all it runs has the marker of that Session, also what a person has added since.
extension VerdictRulesTests {
  static let supervised =
    "Its Session ended 5h 2m ago, but it keeps programs running, and nobody can tell who added them."

  /// supervisord, started by the Session that has ended.
  static let leftSupervisord = ProcessRecord.make(
    60, path: supervisord.executablePath, arguments: supervisord.arguments, markers: ofGone)

  static func runs(_ pid: Int32, for parent: Int32, zombie: Bool = false) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/worker", cwd: "/work/invoices", zombie: zombie,
      markers: ofGone)
  }

  /// What a person has added to it, with nothing that would tell so.
  static let withPrograms = Scene.leftBehind(leftSupervisord, runs(200, for: 60))

  /// The same, where a package runner has started it.
  static let withRunner = Scene.leftBehind(
    .make(50, path: "/opt/bin/uv", arguments: ["uv", "run", "supervisord"], markers: ofGone),
    .make(
      60, parent: 50, path: supervisord.executablePath, arguments: supervisord.arguments,
      markers: ofGone),
    runs(200, for: 60))

  static let supervising: [Case] = [
    Case("supervisord with a program in it", .yourCall, supervised, of: 60, in: withPrograms),
    Case("the program in there", .yourCall, supervised, in: withPrograms),
    Case(
      "the uv that has started supervisord with a program in it", .yourCall, supervised, of: 50,
      in: withRunner),
    Case(
      "supervisord with a dev server in it", .yourCall, supervised, of: 60,
      in: .leftBehind(leftSupervisord, managed(by: 60))),
    Case(
      "the dev server in there", .yourCall,
      "No CPU use for 3h 2m, but supervisord starts it again.",
      in: .leftBehind(leftSupervisord, managed(by: 60))),
    Case(
      "a leftover that has started one", .yourCall, supervised,
      in: .leftBehind(
        left,
        .make(
          201, parent: 200, path: supervisord.executablePath, arguments: supervisord.arguments),
        runs(202, for: 201))),
    Case(
      "a Session nobody touched for a day that has started one", .yourCall,
      "No activity for 1d 6h, but it keeps programs running, and nobody can tell who added them.",
      of: 100,
      in: .session(
        .idle, active: 30,
        .make(
          60, path: supervisord.executablePath, arguments: supervisord.arguments,
          markers: ["ID": "a"]),
        .make(200, parent: 60, path: "/opt/bin/worker", markers: ["ID": "a"]))),

    // There is nothing in it that a person may want.
    Case(
      "supervisord that runs nothing", .canGo, "Its Session ended 5h 2m ago.", of: 60,
      in: .leftBehind(leftSupervisord)),
  ]
}
