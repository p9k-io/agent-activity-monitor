import Foundation

// How processes, ports and the whole Mac are worded, so that the app, the command line tool and the
// MCP server say the same.

extension Format {
  /// Bytes a second below which a disk has next to nothing to do.
  private static let little = 100_000.0

  /// Whether so many bytes a second are worth telling.
  static func isMuch(_ bytesPerSecond: Double) -> Bool { bytesPerSecond >= little }

  /// How much moves in a second. Drives are sold in thousands of bytes, so this counts in those
  /// as well.
  public static func rate(_ bytesPerSecond: Double, locale: Locale = .current) -> String {
    let megabytes = bytesPerSecond.isFinite && isMuch(bytesPerSecond) ? bytesPerSecond / 1e6 : 0
    let (value, unit) = megabytes >= 999.5 ? (megabytes / 1000, "GB") : (megabytes, "MB")
    let number = value.formatted(
      .number.precision(.fractionLength(0...(value < 10 ? 1 : 0))).locale(locale))
    return "\(number) \(unit)/s"
  }

  /// The same for the column of a table, with a dash for next to nothing.
  public static func shortRate(_ bytesPerSecond: Double, locale: Locale = .current) -> String {
    isMuch(bytesPerSecond) ? rate(bytesPerSecond, locale: locale) : "–"
  }
}

extension Verdict.Kind {
  public var label: String {
    switch self {
    case .canGo: "Can go"
    case .yourCall: "Your call"
    case .inUse: "In use"
    case .comesBack: "Comes back"
    case .leaveIt: "Leave it"
    }
  }
}

extension Belonging {
  /// What it belongs to, as one word for whoever reads the JSON.
  public var kind: String {
    switch self {
    case .session: "session"
    case .engine: "engine"
    case .project: "project"
    case .application: "application"
    case .backgroundItem: "backgroundItem"
    case .macOS: "macOS"
    case .otherUser: "otherUser"
    case .unknown: "unknown"
    }
  }

  /// The name of what it belongs to.
  public var label: String {
    switch self {
    case .session(_, let title, _): title
    case .engine(let harness): harness.label
    case .project(let project): project.name
    case .application(let name): name
    case .backgroundItem(let label): label
    case .macOS: "macOS"
    case .otherUser(let user): user == 0 ? "root" : "Another user"
    case .unknown: "Nobody known"
    }
  }
}

extension Reach {
  public var label: String {
    switch self {
    case .thisMac: "This Mac"
    case .network: "Network"
    }
  }
}

extension TakenPort {
  /// The name of whom its holder belongs to.
  public var belongsToText: String { isLastSeen ? "Last seen" : holder?.belonging.label ?? "–" }

  public var clientsText: String { clients.map(String.init) ?? "–" }

  /// How long its holder has done nothing.
  public func idleText(now: Date) -> String { holder?.idle.shortText(now: now) ?? "–" }
}

extension PortList {
  /// How many ports are taken: "42 ports taken, 9 can be reached from the network." Without those
  /// of other users it does not claim to be about all of them.
  public var headline: String { [takenText, reachText].compactMap(\.self).joined(separator: " ") }

  /// The first half of the headline, and all of it when no port is taken.
  public var takenText: String {
    let confirmed = Set(taken.lazy.filter { !$0.isLastSeen }.map(\.port))
    let ports = confirmed.count
    let uncertain = Set(taken.lazy.filter(\.isLastSeen).map(\.port)).subtracting(confirmed).count
    guard ports > 0 else {
      if uncertain > 0 {
        return "\(uncertain) \(uncertain == 1 ? "port" : "ports") unconfirmed."
      }
      return isComplete ? "No port is taken." : "No process of yours holds a port."
    }
    return "\(ports) \(ports == 1 ? "port" : "ports") taken"
      + "\(isAboutAll ? "" : " by processes of yours"),"
      + (uncertain > 0 ? " \(uncertain) unconfirmed," : "")
  }

  /// The second half: how many of them others can reach. Nil when no port is taken.
  public var reachText: String? {
    guard taken.contains(where: { !$0.isLastSeen }) else { return nil }
    return "\(isReachable ? String(reachable) : "none") can be reached from the network."
  }

  /// Whether the second half is something a person should notice.
  public var isReachable: Bool { reachable > 0 }

  private var reachable: Int {
    Set(taken.lazy.filter { !$0.isLastSeen && $0.reach == .network }.map(\.port)).count
  }

  /// What a person has to know about what the list leaves out. Nil when that is nothing.
  public var gap: String? {
    switch foreign {
    case .read: nil
    case .reading: "The ports of other users are being read."
    case .unread: "The ports of other users could not be read."
    }
  }

  /// The same for whoever goes on watching: they also want to know when that is to change.
  public var foreignText: String {
    switch foreign {
    case .read: "Ports of other users are read every 30 seconds."
    case .reading: "The ports of other users are being read."
    case .unread: "The ports of other users could not be read. The next try is in 30 seconds."
    }
  }
}

extension PortList.State {
  /// What there is to say about a port that has no holder to show. Nil for one that has.
  public func text(for port: UInt16) -> String? {
    answer(for: port).map { [$0.text, $0.more].compactMap(\.self).joined(separator: " ") }
  }

  /// The same as an answer, and what has to be added to it.
  func answer(for port: UInt16) -> (text: String, more: String?)? {
    switch self {
    case .taken: nil
    case .free: ("Port \(port) is free.", nil)
    case .unknown:
      (
        "No process of yours holds port \(port).",
        "Whether another user does cannot be told right now."
      )
    }
  }
}
