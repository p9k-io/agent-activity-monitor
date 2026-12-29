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

  /// What a look knows about the ports of other users. They are read beside the looks.
  public enum Foreign: Sendable, Equatable {
    case read
    /// The answer is still to come.
    case reading
    /// There was no answer.
    case unread
  }

  /// From the lowest port.
  public let taken: [TakenPort]
  public let foreign: Foreign
  /// Whether the processes of every user were asked. Otherwise a port that is missing may be taken.
  public let isComplete: Bool

  /// - Parameters:
  ///   - facts: What a look found out about sockets and about the ports of others.
  ///   - profiles: What it found out about the processes.
  ///   - wasAsked: Whether the look was to find out about the ports of others. One that was not
  ///     says nothing about them, and nothing has failed.
  public init(facts: MachineFacts, profiles: [ProcessProfile], wasAsked: Bool = true) {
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
    // macOS goes on naming whoever has opened a port, also after they have handed it to another
    // process and ended. So somebody the look did not find is no second holder of a port of yours,
    // unless they are heard further.
    let others = (facts.foreign ?? []).filter { listener in
      let isFound = holders[listener.pid] != nil
      return !own.contains {
        $0.port == listener.port
          && ($0.pid == listener.pid || !isFound && $0.reach >= listener.reach)
      }
    }
    .map { port($0.port, $0.reach, of: $0.pid, called: $0.name, clients: nil) }
    taken = (own + others).sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    foreign =
      if facts.foreign != nil {
        .read
      } else if facts.isReadingForeign || !wasAsked {
        .reading
      } else {
        .unread
      }
    isComplete = facts.sockets != nil && foreign == .read
  }

  public func state(of port: UInt16) -> State {
    let holders = taken.filter { $0.port == port }
    if !holders.isEmpty { return .taken(holders) }
    return isComplete ? .free : .unknown
  }
}
