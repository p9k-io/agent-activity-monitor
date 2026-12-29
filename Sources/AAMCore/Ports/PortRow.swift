import Foundation

/// One line of the table of ports: a port with one of those who hold it.
public struct PortRow: Sendable, Equatable, Identifiable {
  /// Two programs can hold the same port, so the port alone does not tell one line from another.
  public struct ID: Sendable, Hashable {
    public let port: UInt16
    public let pid: Int32
  }

  /// Whether a person can end whoever holds the port.
  public enum Ending: Sendable, Equatable {
    /// It belongs to another user, or nothing but its name is known.
    case notOffered
    case possible
    /// It has to stay, for this reason.
    case refused(String)
  }

  public let id: ID
  public let name: String
  /// Which part of the program it is.
  public let part: String?
  /// The name of whom it belongs to. Nil when nobody can tell.
  public let belongsTo: String?
  public let belongsToText: String
  public let reach: Reach
  /// How many are connected. Nil when nobody can tell.
  public let clients: Int?
  public let clientsText: String
  public let idle: IdleTime
  public let idleText: String
  /// Whether a person has slowed it down.
  public let isSlowed: Bool
  /// Who holds the port. Nil when the look did not find the process, and then the line leads
  /// nowhere.
  public let process: ProcessRecord.Key?
  public let ending: Ending

  /// - Parameter ownUser: The account of the person.
  init(_ port: TakenPort, ownUser: UInt32, now: Date) {
    let holder = port.holder
    id = ID(port: port.port, pid: port.pid)
    name = holder?.program.name ?? port.program
    part = holder?.program.part
    belongsTo = holder?.belonging.label
    belongsToText = port.belongsToText
    reach = port.reach
    clients = port.clients
    clientsText = port.clientsText
    idle = holder?.idle ?? .notWatched
    idleText = port.idleText(now: now)
    isSlowed = holder?.isSlowed ?? false
    process = holder?.id
    ending =
      if let holder, holder.process.userID == ownUser {
        holder.verdict.kind == .leaveIt ? .refused(holder.verdict.reason) : .possible
      } else {
        .notOffered
      }
  }
}

// MARK: Its words

extension PortRow {
  /// The name with the part of the program, for whoever cannot see all of it.
  public var fullName: String { [name, part].compactMap(\.self).joined(separator: " ") }

  /// Why the time is not exact, or why there is none.
  public var idleHelp: String? {
    switch idle {
    case .notWatched: "Nobody has watched it."
    case .idle(_, exactly: false): "It was already idle when the app started watching."
    case .busy, .idle(_, exactly: true): nil
    }
  }
}
