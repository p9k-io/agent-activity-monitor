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
  /// Another reading must settle whether this port is still taken.
  let isLastSeen: Bool
  let isForeign: Bool
}

/// Which TCP ports are taken, as far as one look could tell.
///
/// What it could not tell is no free port: whoever believes that starts a server that fails.
public struct PortList: Sendable, Equatable {
  public enum State: Sendable, Equatable {
    /// With everybody who holds it.
    case taken([TakenPort])
    case free
    /// The readings disagree or not everybody could be asked.
    case unknown
  }

  /// What a look knows about the ports of other users. They are read beside the looks.
  public enum Foreign: Sendable, Equatable {
    case read
    /// The answer is still to come. Until then the list has those from before, when there are any.
    case reading
    /// There was no answer.
    case unread
  }

  /// From the lowest port.
  public let taken: [TakenPort]
  public let foreign: Foreign
  /// Whether the ports of every user are in it. Those of others can be from a while ago.
  public let isAboutAll: Bool
  /// Whether the processes of every user were asked. Otherwise a port that is missing may be taken.
  public var isComplete: Bool { isAboutAll && foreign == .read }

  /// - Parameters:
  ///   - facts: What a look found out about sockets and about the ports of others.
  ///   - profiles: What it found out about the processes.
  ///   - wasAsked: Whether the look was to find out about the ports of others. One that was not
  ///     says nothing about them, and nothing has failed.
  public init(facts: MachineFacts, profiles: [ProcessProfile], wasAsked: Bool = true) {
    let holders = Dictionary(
      profiles.map { ($0.process.pid, $0) }, uniquingKeysWith: { first, _ in first })
    func port(
      _ port: UInt16, _ reach: Reach, of pid: Int32, called name: String, clients: Int?,
      foreign: ForeignListener? = nil
    ) -> TakenPort {
      let verified = !facts.awaitingListenerCheck && !facts.unconfirmedListeners.contains(pid)
      let holder = holders[pid].flatMap { profile in
        (foreign?.matches(profile.id) ?? verified) ? profile : nil
      }
      return TakenPort(
        port: port, reach: reach, pid: pid, program: holder?.program.label ?? name,
        holder: holder, clients: verified ? clients : nil, isLastSeen: foreign?.isLastSeen ?? false,
        isForeign: foreign != nil)
    }

    let own = (facts.sockets?.listeners ?? []).map {
      port(
        $0.port, $0.reach, of: $0.pid, called: "process \($0.pid)",
        clients: facts.sockets?.clients(of: $0))
    }
    var remaining = facts.foreign ?? facts.lastSeenListeners
    var listed: [Int32: Set<UInt16>] = [:]
    if !remaining.isEmpty {
      for row in own { listed[row.pid, default: []].insert(row.port) }
      // The PID can now belong to a local server. Let reach decide whether its
      // socket accounts for the reading, without giving it another socket.
      for i in remaining.indices where listed[remaining[i].pid]?.contains(remaining[i].port) == true
      {
        remaining[i].opener = .missing
      }
    }
    let others =
      remaining
      .stillHeld(besides: facts.sockets?.listeners ?? []) { holders[$0] != nil }
      .map { port($0.port, $0.reach, of: $0.pid, called: $0.name, clients: nil, foreign: $0) }
    taken = (own + others).sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    foreign =
      if facts.isReadingForeign {
        .reading
      } else if facts.foreign != nil {
        .read
      } else {
        wasAsked ? .unread : .reading
      }
    isAboutAll = facts.sockets != nil && facts.foreign != nil
  }

  public func state(of port: UInt16) -> State {
    let rows = taken.filter { $0.port == port }
    if !rows.isEmpty {
      let holders = rows.filter { !$0.isLastSeen }
      return holders.isEmpty ? .unknown : .taken(holders)
    }
    return isComplete ? .free : .unknown
  }
}
