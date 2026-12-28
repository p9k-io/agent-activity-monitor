/// A TCP port that somebody waits for connections on, with what is known about who that is.
public struct TakenPort: Sendable, Equatable {
  public let port: UInt16
  public let reach: Reach
  public let pid: Int32
  /// What the program that holds it is called.
  public let program: String
  /// Everything there is to say about who holds it. Nil when the look did not find the process: it
  /// has started since, or it runs where only its name can be told.
  public let holder: ProcessProfile?
  /// How many are connected to it. Nil when nobody knows, as with the process of another user.
  public let clients: Int?
}

/// Which TCP ports are taken, as far as one look could tell.
///
/// What it could not tell is no free port: whoever believes that starts a server that fails.
public struct PortList: Sendable, Equatable {
  public enum State: Sendable, Equatable {
    /// With everybody who holds it.
    case taken([TakenPort])
    case free
    /// Nobody who could be asked holds it, and not everybody could be.
    case unknown
  }

  /// From the lowest port.
  public let taken: [TakenPort]
  /// Whether the processes of every user were asked. Otherwise a port that is missing may be taken.
  public let isComplete: Bool

  /// - Parameters:
  ///   - facts: What a look found out about sockets and about the ports of others.
  ///   - profiles: What it found out about the processes.
  public init(facts: MachineFacts, profiles: [ProcessProfile]) {
    let holders = Dictionary(
      profiles.map { ($0.process.pid, $0) }, uniquingKeysWith: { first, _ in first })
    func port(
      _ port: UInt16, _ reach: Reach, of pid: Int32, called name: String, clients: Int?
    ) -> TakenPort {
      let holder = holders[pid]
      return TakenPort(
        port: port, reach: reach, pid: pid, program: holder?.program.label ?? name,
        holder: holder, clients: clients)
    }

    let own = (facts.sockets?.listeners ?? []).map {
      port(
        $0.port, $0.reach, of: $0.pid, called: "process \($0.pid)",
        clients: facts.sockets?.clients(of: $0))
    }
    let others = (facts.foreign ?? []).filter { listener in
      !own.contains { $0.pid == listener.pid && $0.port == listener.port }
    }
    .map { port($0.port, $0.reach, of: $0.pid, called: $0.name, clients: nil) }
    taken = (own + others).sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    isComplete = facts.sockets != nil && facts.foreign != nil
  }

  public func state(of port: UInt16) -> State {
    let holders = taken.filter { $0.port == port }
    if !holders.isEmpty { return .taken(holders) }
    return isComplete ? .free : .unknown
  }
}
