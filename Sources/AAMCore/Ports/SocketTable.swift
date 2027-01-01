/// One end of a connection over the internet protocol: an established one over TCP, or a UDP socket
/// that has a fixed peer.
public struct Connection: Sendable, Equatable {
  /// Who holds this end.
  public let pid: Int32
  public let localPort: UInt16
  public let remotePort: UInt16
  /// Whether the other end is on this Mac too.
  public let peerIsThisMac: Bool
  /// The address of the other end, which tells whether two connections lead to the same place.
  /// Empty when nobody knows it.
  public let peerAddress: [UInt8]

  public init(
    pid: Int32, localPort: UInt16, remotePort: UInt16, peerIsThisMac: Bool,
    peerAddress: [UInt8] = []
  ) {
    self.pid = pid
    self.localPort = localPort
    self.remotePort = remotePort
    self.peerIsThisMac = peerIsThisMac
    self.peerAddress = peerAddress
  }
}

/// One end of a connection through a Unix socket.
public struct SocketLink: Sendable, Equatable {
  /// Who holds this end.
  public let pid: Int32
  /// What the system calls this end.
  public let socket: UInt64
  /// What it calls the other end.
  public let peer: UInt64
  /// Whether it came to be because somebody connected to a socket this process offers.
  public let isAccepted: Bool

  public init(pid: Int32, socket: UInt64, peer: UInt64, isAccepted: Bool) {
    self.pid = pid
    self.socket = socket
    self.peer = peer
    self.isAccepted = isAccepted
  }
}

/// One end of a pipe, as the shell puts one between the two programs of `server | tee server.log`.
public struct PipeEnd: Sendable, Equatable {
  /// Who holds this end.
  public let pid: Int32
  /// What the system calls this end.
  public let pipe: UInt64
  /// What it calls the other end.
  public let peer: UInt64
  /// Whether it is the end to write into. The other one is there to read from.
  public let isWriting: Bool
  /// Whether whoever holds it was started to read it as its input, as `claude -p` is in
  /// `feed | claude -p`.
  public let isInput: Bool

  public init(pid: Int32, pipe: UInt64, peer: UInt64, isWriting: Bool, isInput: Bool = false) {
    self.pid = pid
    self.pipe = pipe
    self.peer = peer
    self.isWriting = isWriting
    self.isInput = isInput
  }
}

/// A UDP port that is open to everybody who can reach it. Nobody can tell who sends to it, because
/// that takes no connection.
public struct DatagramPort: Sendable, Hashable {
  public let pid: Int32
  public let port: UInt16

  public init(pid: Int32, port: UInt16) {
    self.pid = pid
    self.port = port
  }
}

/// Whom some processes are connected with, leaving out those processes themselves.
public struct Peers: Sendable, Equatable {
  /// The ones among the processes that were read.
  public var pids: Set<Int32>
  /// Connections that lead away from this Mac.
  public var outsideThisMac: Int
  /// Connections on this Mac whose other end was not found, and processes that may have some
  /// nobody can list. Each stands for somebody all the same.
  public var unknown: Int

  public init(pids: Set<Int32> = [], outsideThisMac: Int = 0, unknown: Int = 0) {
    self.pids = pids
    self.outsideThisMac = outsideThisMac
    self.unknown = unknown
  }

  public var count: Int { pids.count + outsideThisMac + unknown }
  public var isEmpty: Bool { count == 0 }
}

/// The sockets and pipes of the processes that were read, at one moment.
public struct SocketTable: Sendable, Equatable {
  public let listeners: [Listener]
  /// Those over TCP.
  public let connections: [Connection]
  public let links: [SocketLink]
  public let datagramPorts: [DatagramPort]
  /// Those over UDP, whose ports have nothing to do with the TCP ports of the same numbers.
  public let datagramConnections: [Connection]
  /// Only those whose other end somebody still holds.
  public let pipes: [PipeEnd]
  /// Who offers a Unix socket that others can connect to.
  public let unixListeners: Set<Int32>
  /// Processes that are there, but whose sockets and pipes could not be read, or not all of them.
  /// Whom they are connected with is not known.
  public let unreadable: Set<Int32>
  /// Who uses the network without sockets as well. Apple's own networking does that for
  /// connections that lead away from this Mac. Nobody can tell with whom, or whether there is one
  /// right now.
  public let channelHolders: Set<Int32>

  private let contacts: Contacts
  private let contactsThroughPipes: Contacts

  public init(
    listeners: [Listener] = [], connections: [Connection] = [], links: [SocketLink] = [],
    datagramPorts: [DatagramPort] = [], datagramConnections: [Connection] = [],
    pipes: [PipeEnd] = [], unixListeners: Set<Int32> = [], unreadable: Set<Int32> = [],
    channelHolders: Set<Int32> = []
  ) {
    self.listeners = Listener.joined(listeners)
    self.connections = connections
    self.links = links
    self.datagramPorts = Set(datagramPorts).sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    self.datagramConnections = datagramConnections
    self.pipes = pipes
    self.unixListeners = unixListeners
    self.unreadable = unreadable
    self.channelHolders = channelHolders

    var contacts = Contacts()
    contacts.add(connections, to: self.listeners)
    contacts.add(datagramConnections, to: self.datagramPorts)
    contacts.add(links, countingUnknownServers: !unreadable.isEmpty)
    self.contacts = contacts

    var contactsThroughPipes = Contacts()
    contactsThroughPipes.add(pipes)
    self.contactsThroughPipes = contactsThroughPipes
  }

  /// Everybody these processes have a connection with, in either direction.
  ///
  /// - Parameter countingPipes: Whether whoever holds the other end of a pipe counts as well. Most
  ///   programs are connected that way with what has started them.
  public func peers(of pids: Set<Int32>, countingPipes: Bool = false) -> Peers {
    var peers = contacts.peers(of: pids) { _ in true }
    peers.unknown += pids.count(where: channelHolders.contains)
    if countingPipes {
      let others = contactsThroughPipes.peers(of: pids) { _ in true }
      peers.pids.formUnion(others.pids)
      peers.unknown += others.unknown
    }
    return peers
  }

  /// Who writes into a pipe that these processes read from. A program ends as soon as it writes
  /// something that nobody is there to read.
  public func writers(to pids: Set<Int32>) -> Peers {
    contactsThroughPipes.peers(of: pids) { $0 != nil }
  }

  /// Those of them who write what these processes read as their input.
  public func inputWriters(to pids: Set<Int32>) -> Peers {
    contactsThroughPipes.peers(of: pids) { $0 == .input }
  }

  /// Who reads from a pipe that these processes write into. It hears when nobody writes any more,
  /// and many a program ends then.
  public func readers(of pids: Set<Int32>) -> Peers {
    contactsThroughPipes.peers(of: pids) { $0 == nil }
  }

  /// Only those who connected to these processes, and so use what they offer.
  public func clients(of pids: Set<Int32>) -> Peers {
    contacts.peers(of: pids) { $0 != nil }
  }

  /// How many connected to this port. Whoever did so more than once counts once: a process, or an
  /// address where nobody can tell which process it is.
  public func clients(of listener: Listener) -> Int {
    contacts.clients(of: listener)
  }
}

/// Who is at the other end of each connection. It is worked out once for all, because every look
/// asks about hundreds of processes one after the other.
private struct Contacts: Sendable, Equatable {
  /// What the other side of a connection came for.
  enum Offer: Equatable {
    case port(UInt16)
    case datagramPort
    case unixSocket
    /// To write to whoever reads from this end.
    case pipe
    /// To write what is the input of whoever reads from this end.
    case input
  }

  private struct Contact: Equatable {
    /// Everybody who holds the other end. Nobody when it was not found.
    var pids: [Int32] = []
    var isOutsideThisMac = false
    /// Where the other end is. Empty when nobody knows it.
    var address: [UInt8] = []
    /// Nil when it was not the other side that opened the connection.
    var offer: Offer?
  }

  private var contacts: [Contact] = []
  /// Where in `contacts` those of a process are. One connection may concern several processes.
  private var places: [Int32: [Int]] = [:]

  /// - Parameter counts: Whether to count a connection, by what the other side came for.
  func peers(of pids: Set<Int32>, where counts: (Offer?) -> Bool) -> Peers {
    var peers = Peers()
    for place in Set(pids.lazy.compactMap { places[$0] }.joined()) {
      let contact = contacts[place]
      guard counts(contact.offer) else { continue }
      if contact.isOutsideThisMac {
        peers.outsideThisMac += 1
      } else if contact.pids.isEmpty {
        peers.unknown += 1
      } else {
        peers.pids.formUnion(contact.pids)
      }
    }
    peers.pids.subtract(pids)
    return peers
  }

  /// How many came to this port. Whoever is not among the processes that were read is known by the
  /// address: somebody outside this Mac, or a program that another user runs on it. Where the
  /// address is missing, each connection stands for somebody else.
  func clients(of listener: Listener) -> Int {
    let offer = Offer.port(listener.port)
    let addresses = (places[listener.pid] ?? []).map { contacts[$0] }
      .filter { $0.offer == offer && $0.pids.isEmpty && !$0.address.isEmpty }
      .map(\.address)
    let all = peers(of: [listener.pid]) { $0 == offer }.count
    return all - addresses.count + Set(addresses).count
  }

  private mutating func add(_ contact: Contact, for pids: [Int32]) {
    for pid in pids {
      places[pid, default: []].append(contacts.count)
    }
    contacts.append(contact)
  }

  private mutating func add(_ contact: Contact, for pid: Int32) {
    places[pid, default: []].append(contacts.count)
    contacts.append(contact)
  }

  mutating func add(_ connections: [Connection], to listeners: [Listener]) {
    let ends = Ends(connections)
    let listenersByPort = Dictionary(grouping: listeners, by: \.port)
    for end in connections {
      // From elsewhere nobody gets to a port that is heard on this Mac only. An outgoing
      // connection may have been given the same number.
      let hosts = (listenersByPort[end.localPort] ?? [])
        .filter { end.peerIsThisMac || $0.reach == .network }.map(\.pid)
      let others = ends.holders(oppositeTo: end)
      add(end, others: others, hosts: hosts, offer: .port(end.localPort))

      if end.peerIsThisMac, others.isEmpty, hosts.isEmpty,
        let called = listenersByPort[end.remotePort]
      {
        // The system has taken the connection in, but the server has not looked at it yet.
        add(
          Contact(pids: [end.pid], offer: .port(end.remotePort)), for: called.map(\.pid))
      }
    }
  }

  mutating func add(_ connections: [Connection], to ports: [DatagramPort]) {
    let ends = Ends(connections)
    let hostsByPort = Dictionary(grouping: ports, by: \.port).mapValues { $0.map(\.pid) }
    for end in connections {
      // The port at this end may be open as well. Either side may be the server then, so each is
      // a client of the other.
      var hosts = hostsByPort[end.localPort] ?? []
      var others = ends.holders(oppositeTo: end)
      if end.peerIsThisMac, let called = hostsByPort[end.remotePort] {
        // With UDP a server needs no more than its open port for all who connect to it.
        if others.isEmpty {
          others = called
          add(Contact(pids: [end.pid], offer: .datagramPort), for: called)
        }
      } else if hosts.isEmpty, !others.isEmpty {
        // A server may connect its only socket to its first client, and then no port is open any
        // more that would tell it from the client.
        hosts = [end.pid]
      }
      add(end, others: others, hosts: hosts, offer: .datagramPort)
    }
  }

  /// - Parameters:
  ///   - others: Who holds the other end.
  ///   - hosts: Who offers the port this end is at. The other side came to it then.
  private mutating func add(_ end: Connection, others: [Int32], hosts: [Int32], offer: Offer) {
    let contact = Contact(
      pids: others, isOutsideThisMac: !end.peerIsThisMac, address: end.peerAddress,
      offer: hosts.isEmpty ? nil : offer)
    // Whoever holds a connection to a port without offering it was handed it by a host.
    add(contact, for: hosts.contains(end.pid) ? [end.pid] : [end.pid] + hosts)
  }

  /// - Parameter countingUnknownServers: Whether a server that was not found may be anything else
  ///   than a part of macOS. Almost every program is connected to a few of those.
  mutating func add(_ links: [SocketLink], countingUnknownServers: Bool) {
    var holders: [UInt64: [Int32]] = [:]
    holders.reserveCapacity(links.count)
    for link in links { holders[link.socket, default: []].append(link.pid) }
    for link in links {
      let others = holders[link.peer] ?? []
      guard !others.isEmpty || link.isAccepted || countingUnknownServers else { continue }
      add(Contact(pids: others, offer: link.isAccepted ? .unixSocket : nil), for: link.pid)
    }
  }

  mutating func add(_ pipes: [PipeEnd]) {
    var holders: [UInt64: [Int32]] = [:]
    holders.reserveCapacity(pipes.count)
    contacts.reserveCapacity(pipes.count)
    for end in pipes { holders[end.pipe, default: []].append(end.pid) }
    for end in pipes {
      let others = holders[end.peer] ?? []
      let offer: Offer? = end.isWriting ? nil : end.isInput ? .input : .pipe
      add(Contact(pids: others, offer: offer), for: end.pid)
    }
  }
}

/// All ends on this Mac over one protocol, to find the other end of each.
private struct Ends {
  private struct Ports: Hashable {
    let local, remote: UInt16
  }

  private var holders: [Ports: [Int32]] = [:]

  init(_ connections: [Connection]) {
    for end in connections where end.peerIsThisMac {
      holders[Ports(local: end.localPort, remote: end.remotePort), default: []].append(end.pid)
    }
  }

  /// Who holds the other end. It has the same two ports, the other way round.
  func holders(oppositeTo end: Connection) -> [Int32] {
    guard end.peerIsThisMac else { return [] }
    return holders[Ports(local: end.remotePort, remote: end.localPort)] ?? []
  }
}
