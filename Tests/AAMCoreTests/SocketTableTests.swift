import AAMCore
import Testing

/// The processes in these tests: a server, a second one, and programs that connect to them.
private let server: Int32 = 10
private let otherServer: Int32 = 11
private let browser: Int32 = 20
private let script: Int32 = 21

/// Both ends of a connection between two processes on this Mac.
private func connection(
  from client: Int32, _ clientPort: UInt16, to server: Int32, _ port: UInt16
) -> [Connection] {
  [
    Connection(pid: client, localPort: clientPort, remotePort: port, peerIsThisMac: true),
    Connection(pid: server, localPort: port, remotePort: clientPort, peerIsThisMac: true),
  ]
}

struct SocketTablePeersTests {
  @Test func `whoever a process is connected with is its peer, in either direction`() {
    let table = SocketTable(connections: connection(from: browser, 50_001, to: server, 3000))

    #expect(table.peers(of: [server]) == Peers(pids: [browser]))
    #expect(table.peers(of: [browser]) == Peers(pids: [server]))
    #expect(table.peers(of: [script]).isEmpty)
  }

  @Test func `peers that are not on this Mac are counted`() {
    let table = SocketTable(connections: [
      Connection(pid: browser, localPort: 50_001, remotePort: 443, peerIsThisMac: false),
      Connection(pid: browser, localPort: 50_002, remotePort: 443, peerIsThisMac: false),
    ])

    #expect(table.peers(of: [browser]) == Peers(outsideThisMac: 2))
    #expect(!table.peers(of: [browser]).isEmpty)
  }

  @Test func `a peer on this Mac that nobody finds is somebody all the same`() {
    // It belongs to another user, or it went between the reading of one end and of the other.
    let table = SocketTable(connections: [
      Connection(pid: script, localPort: 50_001, remotePort: 5432, peerIsThisMac: true)
    ])

    #expect(table.peers(of: [script]) == Peers(unknown: 1))
    #expect(!table.peers(of: [script]).isEmpty)
  }

  @Test func `the same two ports on another Mac are another connection`() {
    let table = SocketTable(connections: [
      Connection(pid: browser, localPort: 50_001, remotePort: 3000, peerIsThisMac: false),
      Connection(pid: server, localPort: 3000, remotePort: 50_001, peerIsThisMac: true),
    ])

    #expect(table.peers(of: [browser]) == Peers(outsideThisMac: 1))
    #expect(table.peers(of: [server]) == Peers(unknown: 1))
  }

  @Test func `processes that are connected with each other alone have no peers`() {
    let table = SocketTable(
      connections: connection(from: browser, 50_001, to: server, 3000)
        + connection(from: server, 50_002, to: server, 3000)
        + connection(from: script, 50_003, to: otherServer, 4000))

    #expect(table.peers(of: [server, browser]).isEmpty)
    #expect(table.peers(of: [server, browser, script]) == Peers(pids: [otherServer]))
  }

  @Test func `everybody who holds the other end is a peer`() {
    // A process that was started by another may have taken over its connections.
    let table = SocketTable(
      connections: connection(from: browser, 50_001, to: server, 3000) + [
        Connection(pid: script, localPort: 50_001, remotePort: 3000, peerIsThisMac: true)
      ])

    #expect(table.peers(of: [server]) == Peers(pids: [browser, script]))
    #expect(table.peers(of: [server, browser]) == Peers(pids: [script]))
  }

  @Test func `whoever holds a channel may be connected with somebody nobody can name`() {
    let table = SocketTable(
      connections: connection(from: browser, 50_001, to: server, 3000),
      channelHolders: [browser, script])

    #expect(table.peers(of: [script]) == Peers(unknown: 1))
    #expect(table.peers(of: [browser, script]) == Peers(pids: [server], unknown: 2))
    #expect(table.peers(of: [server]) == Peers(pids: [browser]))
    // A channel is for connections the process opens itself.
    #expect(table.clients(of: [script]).isEmpty)
  }
}

struct SocketTableClientsTests {
  @Test func `whoever connects to a port is a client of the process that offers it`() {
    let table = SocketTable(
      listeners: [Listener(pid: server, port: 3000, reach: .thisMac)],
      connections: connection(from: browser, 50_001, to: server, 3000))

    #expect(table.clients(of: [server]) == Peers(pids: [browser]))
    #expect(table.clients(of: [browser]).isEmpty)
    #expect(table.clients(of: [server, browser]).isEmpty)
  }

  @Test func `a connection that a process opened itself brings it no client`() {
    let table = SocketTable(
      listeners: [
        Listener(pid: server, port: 3000, reach: .thisMac),
        Listener(pid: otherServer, port: 5432, reach: .thisMac),
      ],
      connections: connection(from: server, 50_001, to: otherServer, 5432) + [
        Connection(pid: server, localPort: 50_002, remotePort: 443, peerIsThisMac: false)
      ])

    #expect(table.clients(of: [server]).isEmpty)
    #expect(table.peers(of: [server]) == Peers(pids: [otherServer], outsideThisMac: 1))
  }

  @Test func `a client that is not on this Mac, or that nobody finds, is one too`() {
    let table = SocketTable(
      listeners: [Listener(pid: server, port: 3000, reach: .network)],
      connections: [
        Connection(pid: server, localPort: 3000, remotePort: 50_001, peerIsThisMac: false),
        Connection(pid: server, localPort: 3000, remotePort: 50_002, peerIsThisMac: true),
      ])

    #expect(table.clients(of: [server]) == Peers(outsideThisMac: 1, unknown: 1))
  }

  @Test func `a client that was handed on to another process is a client of both, and counts once`()
  {
    // A database starts a process for each client and lets it have the connection.
    let worker: Int32 = 12
    let table = SocketTable(
      listeners: [Listener(pid: server, port: 5432, reach: .network)],
      connections: connection(from: script, 50_001, to: worker, 5432) + [
        Connection(pid: worker, localPort: 5432, remotePort: 50_002, peerIsThisMac: false)
      ])
    let clients = Peers(pids: [script], outsideThisMac: 1)

    #expect(table.clients(of: [server]) == clients)
    #expect(table.clients(of: [worker]) == clients)
    #expect(table.clients(of: [server, worker]) == clients)
    #expect(table.peers(of: [server]) == clients)
    #expect(table.clients(of: table.listeners[0]) == 2)
  }

  @Test func `of two servers with the same port, each has the clients it let in`() {
    // One of them speaks the older version of the internet protocol, the other one the newer.
    let table = SocketTable(
      listeners: [
        Listener(pid: server, port: 3000, reach: .thisMac),
        Listener(pid: otherServer, port: 3000, reach: .thisMac),
      ],
      connections: connection(from: browser, 50_001, to: otherServer, 3000))

    #expect(table.clients(of: [otherServer]) == Peers(pids: [browser]))
    #expect(table.clients(of: [server]).isEmpty)
    #expect(table.listeners.map(table.clients(of:)) == [0, 1])
  }

  @Test func `whoever still waits to be let in is a client`() {
    // The system takes a connection in before the server does. A server that hangs never does.
    let table = SocketTable(
      listeners: [Listener(pid: server, port: 3000, reach: .thisMac)],
      connections: [
        Connection(pid: browser, localPort: 50_001, remotePort: 3000, peerIsThisMac: true)
      ])

    #expect(table.clients(of: [server]) == Peers(pids: [browser]))
    #expect(table.peers(of: [server]) == Peers(pids: [browser]))
    #expect(table.clients(of: [browser]).isEmpty)
    #expect(table.peers(of: [browser]) == Peers(unknown: 1))
  }

  @Test func `a connection to elsewhere is no client of a port that has its number by chance`() {
    // Nobody from elsewhere gets to a port that is heard on this Mac only.
    let table = SocketTable(
      listeners: [Listener(pid: server, port: 50_001, reach: .thisMac)],
      connections: [
        Connection(pid: browser, localPort: 50_001, remotePort: 443, peerIsThisMac: false)
      ])

    #expect(table.clients(of: [server]).isEmpty)
    #expect(table.peers(of: [server]).isEmpty)
    #expect(table.clients(of: [browser]).isEmpty)
    #expect(table.peers(of: [browser]) == Peers(outsideThisMac: 1))
  }

  @Test func `each port has clients of its own, and one that connects twice is one client`() {
    let page = Listener(pid: server, port: 3000, reach: .network)
    let updates = Listener(pid: server, port: 24_678, reach: .network)
    let table = SocketTable(
      listeners: [page, updates],
      connections: connection(from: browser, 50_001, to: server, 3000)
        + connection(from: browser, 50_002, to: server, 3000)
        + connection(from: browser, 50_003, to: server, 24_678)
        + connection(from: script, 50_004, to: server, 3000)
        + connection(from: server, 50_005, to: server, 3000) + [
          Connection(pid: server, localPort: 3000, remotePort: 50_006, peerIsThisMac: false)
        ])

    #expect(table.clients(of: page) == 3)
    #expect(table.clients(of: updates) == 1)
  }

  /// A browser on a phone holds up to six connections to a server.
  @Test func `somebody outside this Mac who connects more than once is one client`() {
    let page = Listener(pid: server, port: 3000, reach: .network)
    let phone: [UInt8] = [192, 0, 2, 7]
    let tablet: [UInt8] = [192, 0, 2, 8]
    func table(_ addresses: [UInt8]...) -> SocketTable {
      SocketTable(
        listeners: [page],
        connections: addresses.enumerated().map { place, address in
          Connection(
            pid: server, localPort: 3000, remotePort: UInt16(50_001 + place), peerIsThisMac: false,
            peerAddress: address)
        })
    }

    #expect(table(phone, phone, tablet, phone).clients(of: page) == 2)
    // Without an address nobody can tell whether it is the same one again.
    #expect(table(phone, [], []).clients(of: page) == 3)
    // Whoever asks about a process hears of every connection that leads away from this Mac.
    #expect(table(phone, phone, tablet).clients(of: [server]) == Peers(outsideThisMac: 3))
  }

  /// Such as a proxy that runs as root and keeps some connections to the server behind it open. The
  /// other end of each of them cannot be read.
  @Test func `a program of another user that connects more than once is one client`() {
    let page = Listener(pid: server, port: 3000, reach: .thisMac)
    func table(_ addresses: [UInt8]...) -> SocketTable {
      SocketTable(
        listeners: [page],
        connections: addresses.enumerated().map { place, address in
          Connection(
            pid: server, localPort: 3000, remotePort: UInt16(50_001 + place), peerIsThisMac: true,
            peerAddress: address)
        } + [Connection(pid: script, localPort: 60_001, remotePort: 3000, peerIsThisMac: true)]
          + [Connection(pid: server, localPort: 3000, remotePort: 60_001, peerIsThisMac: true)])
    }
    let home: [UInt8] = [127, 0, 0, 1]

    // The script can be read, so it is somebody else.
    #expect(table(home, home, home, home).clients(of: page) == 2)
    #expect(table(home, [], []).clients(of: page) == 4)
    #expect(table(home, home).clients(of: [server]) == Peers(pids: [script], unknown: 2))
  }

  @Test func `a port that a process has open more than once is one port`() {
    let table = SocketTable(
      listeners: [
        Listener(pid: server, port: 3000, reach: .thisMac),
        Listener(pid: server, port: 3000, reach: .network),
      ],
      datagramPorts: [
        DatagramPort(pid: server, port: 5353), DatagramPort(pid: script, port: 5353),
        DatagramPort(pid: server, port: 5353),
      ])

    #expect(table.listeners == [Listener(pid: server, port: 3000, reach: .network)])
    #expect(
      table.datagramPorts == [
        DatagramPort(pid: server, port: 5353), DatagramPort(pid: script, port: 5353),
      ])
  }
}

/// UDP sockets that have a fixed peer.
struct SocketTableDatagramTests {
  @Test func `a UDP socket with a peer that is not on this Mac is a connection to elsewhere`() {
    // The port with that number on this Mac is another one.
    let table = SocketTable(
      datagramPorts: [DatagramPort(pid: server, port: 443)],
      datagramConnections: [
        Connection(pid: browser, localPort: 50_001, remotePort: 443, peerIsThisMac: false)
      ])

    #expect(table.peers(of: [browser]) == Peers(outsideThisMac: 1))
    #expect(table.clients(of: [browser]).isEmpty)
    #expect(table.peers(of: [server]).isEmpty)
  }

  @Test func `of two UDP sockets that are each other's peer either may be the server`() {
    let table = SocketTable(
      datagramConnections: connection(from: script, 50_001, to: server, 50_002))

    #expect(table.peers(of: [script]) == Peers(pids: [server]))
    #expect(table.peers(of: [server]) == Peers(pids: [script]))
    #expect(table.peers(of: [server, script]).isEmpty)
    // A server may connect its only socket to its first client, and then its port is open no more.
    #expect(table.clients(of: [server]) == Peers(pids: [script]))
    #expect(table.clients(of: [script]) == Peers(pids: [server]))
    #expect(table.clients(of: [server, script]).isEmpty)
  }

  @Test func `whoever connects to an open UDP port is a client of the process that has it open`() {
    let table = SocketTable(
      datagramPorts: [DatagramPort(pid: server, port: 8125)],
      datagramConnections: [
        Connection(pid: script, localPort: 50_001, remotePort: 8125, peerIsThisMac: true)
      ])

    #expect(table.clients(of: [server]) == Peers(pids: [script]))
    #expect(table.peers(of: [server]) == Peers(pids: [script]))
    #expect(table.peers(of: [script]) == Peers(pids: [server]))
    #expect(table.clients(of: [script]).isEmpty)
    #expect(table.peers(of: [server, script]).isEmpty)
  }

  @Test func `a server may have a UDP socket for each client besides the open port`() {
    // The one for the script it has left to another process.
    let worker: Int32 = 12
    let table = SocketTable(
      datagramPorts: [DatagramPort(pid: server, port: 8125)],
      datagramConnections: connection(from: script, 50_001, to: worker, 8125) + [
        Connection(pid: server, localPort: 8125, remotePort: 50_002, peerIsThisMac: false),
        Connection(pid: server, localPort: 8125, remotePort: 50_003, peerIsThisMac: true),
      ])
    let clients = Peers(pids: [script], outsideThisMac: 1, unknown: 1)

    #expect(table.clients(of: [server]) == clients)
    #expect(table.clients(of: [server, worker]) == clients)
    #expect(table.clients(of: [worker]) == Peers(pids: [script]))
    #expect(table.peers(of: [script]) == Peers(pids: [worker]))
  }

  @Test func `a UDP server that connects to another one is its client, not the other way round`() {
    let table = SocketTable(
      datagramPorts: [
        DatagramPort(pid: server, port: 8125), DatagramPort(pid: otherServer, port: 8126),
      ],
      datagramConnections: [
        Connection(pid: otherServer, localPort: 50_001, remotePort: 8125, peerIsThisMac: true)
      ])

    #expect(table.clients(of: [server]) == Peers(pids: [otherServer]))
    #expect(table.clients(of: [otherServer]).isEmpty)
    #expect(table.peers(of: [otherServer]) == Peers(pids: [server]))
  }

  @Test func `between two open UDP ports each side is a client, because either may be the server`()
  {
    // A server may connect to those who only send to it.
    let table = SocketTable(
      datagramPorts: [
        DatagramPort(pid: server, port: 8125), DatagramPort(pid: script, port: 50_001),
      ],
      datagramConnections: [
        Connection(pid: server, localPort: 8125, remotePort: 50_001, peerIsThisMac: true)
      ])

    #expect(table.clients(of: [server]) == Peers(pids: [script]))
    #expect(table.clients(of: [script]) == Peers(pids: [server]))
    #expect(table.peers(of: [server]) == Peers(pids: [script]))
    #expect(table.peers(of: [script]) == Peers(pids: [server]))
    #expect(table.peers(of: [server, script]).isEmpty)
  }

  @Test func `a UDP peer on this Mac that nobody finds is somebody all the same`() {
    let table = SocketTable(datagramConnections: [
      Connection(pid: script, localPort: 50_001, remotePort: 8125, peerIsThisMac: true)
    ])

    #expect(table.peers(of: [script]) == Peers(unknown: 1))
  }

  @Test func `TCP and UDP ports with the same number have nothing to do with each other`() {
    let page = Listener(pid: server, port: 3000, reach: .network)
    let table = SocketTable(
      listeners: [page],
      connections: [
        Connection(pid: browser, localPort: 50_001, remotePort: 4000, peerIsThisMac: true)
      ],
      datagramPorts: [DatagramPort(pid: otherServer, port: 4000)],
      datagramConnections: [
        Connection(pid: script, localPort: 50_002, remotePort: 3000, peerIsThisMac: true),
        Connection(pid: script, localPort: 4000, remotePort: 50_001, peerIsThisMac: true),
        Connection(pid: script, localPort: 3000, remotePort: 443, peerIsThisMac: false),
      ])

    #expect(table.peers(of: [browser]) == Peers(unknown: 1))
    #expect(table.peers(of: [script]) == Peers(outsideThisMac: 1, unknown: 2))
    #expect(table.peers(of: [server]).isEmpty)
    #expect(table.clients(of: page) == 0)
  }

  @Test func `whoever connects to a UDP port is no client of the TCP port with that number`() {
    let page = Listener(pid: server, port: 3000, reach: .network)
    let table = SocketTable(
      listeners: [page],
      datagramPorts: [DatagramPort(pid: server, port: 3000)],
      datagramConnections: [
        Connection(pid: script, localPort: 50_001, remotePort: 3000, peerIsThisMac: true)
      ])

    #expect(table.clients(of: [server]) == Peers(pids: [script]))
    #expect(table.clients(of: page) == 0)
  }
}

struct SocketTableLinksTests {
  /// Both ends of a connection through a Unix socket: the client's, and the one that came of it
  /// at the server.
  private func link(
    from client: Int32, _ clientSocket: UInt64, to server: Int32, _ serverSocket: UInt64
  ) -> [SocketLink] {
    [
      SocketLink(pid: client, socket: clientSocket, peer: serverSocket, isAccepted: false),
      SocketLink(pid: server, socket: serverSocket, peer: clientSocket, isAccepted: true),
    ]
  }

  @Test func `whoever connects to a Unix socket is a client of the process that let it in`() {
    let table = SocketTable(links: link(from: script, 0xa1, to: server, 0xb1))

    #expect(table.clients(of: [server]) == Peers(pids: [script]))
    #expect(table.clients(of: [script]).isEmpty)
    #expect(table.peers(of: [server]) == Peers(pids: [script]))
    #expect(table.peers(of: [script]) == Peers(pids: [server]))
    #expect(table.peers(of: [server, script]).isEmpty)
  }

  @Test func `of two sockets that were made as a pair, neither is the client`() {
    // That is how many a program talks with the ones it has started.
    let table = SocketTable(links: [
      SocketLink(pid: server, socket: 0xa1, peer: 0xb1, isAccepted: false),
      SocketLink(pid: script, socket: 0xb1, peer: 0xa1, isAccepted: false),
    ])

    #expect(table.peers(of: [server]) == Peers(pids: [script]))
    #expect(table.clients(of: [server]).isEmpty)
    #expect(table.clients(of: [script]).isEmpty)
  }

  @Test func `a client that nobody finds counts, and a server that nobody finds does not`() {
    // Such a server is a part of macOS, like the one that looks up names for every program.
    let table = SocketTable(links: [
      SocketLink(pid: server, socket: 0xb1, peer: 0xa1, isAccepted: true),
      SocketLink(pid: script, socket: 0xa2, peer: 0xb2, isAccepted: false),
    ])

    #expect(table.clients(of: [server]) == Peers(unknown: 1))
    #expect(table.peers(of: [server]) == Peers(unknown: 1))
    #expect(table.peers(of: [script]).isEmpty)
  }

  @Test func `when a process could not be read, a server that nobody finds counts as well`() {
    // It may be that very process.
    let table = SocketTable(
      links: [SocketLink(pid: script, socket: 0xa1, peer: 0xb1, isAccepted: false)],
      unreadable: [30])

    #expect(table.peers(of: [script]) == Peers(unknown: 1))
    #expect(table.clients(of: [script]).isEmpty)
  }
}
