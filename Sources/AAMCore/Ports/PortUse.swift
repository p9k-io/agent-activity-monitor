/// From where somebody can connect to a port.
public enum Reach: Sendable, Comparable {
  /// Only from this Mac.
  case thisMac
  /// From every network the Mac is on too, as far as its firewall allows.
  case network

  /// - Parameter address: The bytes of the address the port is open on, four or sixteen of them.
  public init(address: [UInt8]) {
    let isOwn =
      address.count == 4
      ? address.first == 127
      : address.last == 1 && address.dropLast().allSatisfy { $0 == 0 }
    self = isOwn ? .thisMac : .network
  }
}

/// A TCP port that a process waits for connections on.
public struct Listener: Sendable, Equatable {
  public let pid: Int32
  public let port: UInt16
  public let reach: Reach

  public init(pid: Int32, port: UInt16, reach: Reach) {
    self.pid = pid
    self.port = port
    self.reach = reach
  }

  /// The same with each port of a process only once, in the order of their numbers. A server that
  /// speaks both versions of the internet protocol may open its port twice, and what counts then
  /// is the wider reach.
  public static func joined(_ listeners: [Listener]) -> [Listener] {
    var joined: [Listener] = []
    let widestFirst = listeners.sorted {
      ($0.port, $0.pid, $1.reach) < ($1.port, $1.pid, $0.reach)
    }
    for listener in widestFirst
    where joined.last?.port != listener.port || joined.last?.pid != listener.pid {
      joined.append(listener)
    }
    return joined
  }
}

/// A TCP port that a process of another user waits for connections on.
public struct ForeignListener: Sendable, Equatable {
  /// A hint for the next look, separate from the listener reported by nettop.
  package var userAtReading: UInt32?

  /// nettop keeps naming the opener after it hands the socket on. Its PID alone must
  /// never lead to a process that started later.
  package enum Opener: Sendable, Equatable {
    case unchecked
    case found(ProcessRecord.Key)
    case missing
  }
  package var opener: Opener = .unchecked
  /// The last reading cannot distinguish a closed socket from one passed on.
  package var isLastSeen = false

  package func matches(_ key: ProcessRecord.Key) -> Bool {
    opener == .unchecked || opener == .found(key)
  }

  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.pid == rhs.pid && lhs.name == rhs.name && lhs.port == rhs.port && lhs.reach == rhs.reach
      && lhs.isLastSeen == rhs.isLastSeen
  }
  public let pid: Int32
  /// The name of the program, which the system may have cut short.
  public let name: String
  public let port: UInt16
  public let reach: Reach

  public init(pid: Int32, name: String, port: UInt16, reach: Reach) {
    self.pid = pid
    self.name = name
    self.port = port
    self.reach = reach
  }
}

extension [ForeignListener] {
  /// Without whoever has handed their port to a process of the user and is gone.
  ///
  /// macOS goes on naming whoever has opened a port, also after they have handed it to another
  /// process and ended. So somebody a look did not find is no second holder of a port of the user's,
  /// unless they are heard further.
  ///
  /// - Parameters:
  ///   - own: The ports the look found the processes of the user with.
  ///   - isFound: Whether it found the process with that identifier.
  public func stillHeld(besides own: [Listener], isFound: (Int32) -> Bool) -> Self {
    guard !isEmpty, !own.isEmpty else { return self }
    let reach = Dictionary(own.map { ($0.port, $0.reach) }, uniquingKeysWith: Swift.max)
    return filter { listener in
      (listener.opener != .missing && isFound(listener.pid))
        || (reach[listener.port].map { $0 < listener.reach } ?? true)
    }
  }
}

/// A TCP port in use: who holds it, and how many are connected to it.
public struct PortUse: Sendable, Equatable {
  public let process: ProcessRecord
  public let port: UInt16
  public let reach: Reach
  /// Nil when nobody knows, as with the process of another user.
  public let clients: Int?

  public init(process: ProcessRecord, port: UInt16, reach: Reach, clients: Int?) {
    self.process = process
    self.port = port
    self.reach = reach
    self.clients = clients
  }
}
