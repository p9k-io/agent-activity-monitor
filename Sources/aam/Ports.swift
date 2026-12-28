import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Ports: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Say which TCP ports are taken, and by whom.",
    discussion: """
      With a port it ends with 0 when somebody holds it, with 1 when it is free, and with 2 when \
      no process of yours holds it and the ports of other users could not be read.
      """
  )

  @Argument(help: "Only this port, from 1 to 65535.")
  var port: UInt16?

  @OptionGroup var output: OutputOptions

  func validate() throws {
    guard port != 0 else { throw ValidationError("There is no port 0.") }
  }

  func run() throws {
    let report = PortsReport(port: port, in: .system())
    if output.json {
      try printJSON(report)
    } else {
      printText(report.text)
    }
    guard report.exitCode == 0 else { throw ExitCode(report.exitCode) }
  }
}

/// The shape `aam ports --json` prints.
struct PortsReport: Encodable {
  struct Row: Encodable {
    let port: UInt16
    let reach: String
    let program: String
    let pid: Int32
    /// Left out when nothing but the name of the program is known.
    let belongsTo: OwnerRow?
    /// How many are connected. Left out when nobody can tell, as with the process of another user.
    let clients: Int?
    let idleSince: Date?
    /// Whether it was seen to work then. Otherwise it may have been idle for longer.
    let idleSinceIsExact: Bool?

    init(_ port: TakenPort) {
      self.port = port.port
      reach = port.reach.key
      program = port.program
      pid = port.pid
      belongsTo = port.holder.map { OwnerRow($0.belonging) }
      clients = port.clients
      let idle = port.holder?.idle.idleSince
      idleSince = idle?.date
      idleSinceIsExact = idle?.isExact
    }
  }

  let takenAt: Date
  /// Whether the ports of other users are among them. When they are not, a port that is missing
  /// here may be taken all the same.
  let foreignPortsRead: Bool
  let ports: [Row]
  /// How the command ends.
  let exitCode: Int32
  /// The same for a person.
  let text: String

  private enum CodingKeys: CodingKey {
    case takenAt, foreignPortsRead, ports
  }

  /// - Parameters:
  ///   - port: The only one to tell about. Nil for all.
  ///   - interval: How long to measure who is idle, in seconds.
  init(port: UInt16?, in monitor: Monitor, over interval: TimeInterval = 1) {
    let sample = monitor.sample(over: interval, detail: [.sockets, .foreignPorts, .profiles])
    let list = PortList(facts: sample.facts, profiles: sample.profiles)
    takenAt = sample.takenAt
    foreignPortsRead = sample.facts.foreign != nil
    guard let port else {
      ports = list.taken.map(Row.init)
      exitCode = 0
      text =
        ([list.headline, "", Self.table(list.taken, now: takenAt)] + [list.gap].compactMap(\.self))
        .joined(separator: "\n")
      return
    }
    let state = list.state(of: port)
    let holders = list.taken.filter { $0.port == port }
    ports = holders.map(Row.init)
    exitCode =
      switch state {
      case .taken: 0
      case .free: 1
      case .unknown: 2
      }
    text = state.text(for: port) ?? Self.table(holders, now: takenAt)
  }

  private static func table(_ ports: [TakenPort], now: Date) -> String {
    columns(
      ["PORT", "PROGRAM", "BELONGS TO", "REACH", "CONNECTED", "IDLE", "PID"],
      ports.map { port in
        [
          String(port.port), port.program, port.holder?.belonging.label ?? "–", port.reach.label,
          port.clients.map(String.init) ?? "–", port.holder?.idle.shortText(now: now) ?? "–",
          String(port.pid),
        ]
      })
  }
}
