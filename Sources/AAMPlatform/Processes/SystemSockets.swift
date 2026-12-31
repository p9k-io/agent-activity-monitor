import AAMCore
import Darwin

/// The sockets and pipes of the current user's processes, as libproc tells them, and the ports of
/// everybody else, which it does not tell.
public struct SystemSockets: SocketSource {
  private let nettop: NettopRunner

  public init(nettop: NettopRunner = .shared) {
    self.nettop = nettop
  }

  public func table(of pids: [Int32]) -> SocketTable {
    var reading = SocketReading()
    for pid in pids {
      reading.read(pid)
    }
    return SocketTable(
      listeners: reading.listeners, connections: reading.connections, links: reading.links,
      datagramPorts: reading.datagramPorts, datagramConnections: reading.datagramConnections,
      pipes: reading.pipes, unixListeners: reading.unixListeners, unreadable: reading.unreadable,
      channelHolders: reading.channelHolders)
  }

  public func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
    guard let output = nettop.output(), let listeners = NettopOutput.parse(output) else {
      return nil
    }
    return Self.identify(
      listeners, besides: pids,
      reading: { pid in
        guard let process = KernelProcessTable.process(pid) else { return (nil, .missing) }
        return (process.userID, .found(process.key))
      })
  }

  /// A server started after the last look may be gone by the next. Ask once per process
  /// while the answer is fresh. A missing opener may have handed its port to somebody else.
  static func identify(
    _ listeners: [ForeignListener], besides pids: Set<Int32>, user: (Int32) -> UInt32?
  ) -> [ForeignListener] {
    identify(listeners, besides: pids, reading: { (user($0), .unchecked) })
  }

  private static func identify(
    _ listeners: [ForeignListener], besides pids: Set<Int32>,
    reading: (Int32) -> (UInt32?, ForeignListener.Opener)
  ) -> [ForeignListener] {
    var known: [Int32: (UInt32?, ForeignListener.Opener)] = [:]
    return listeners.compactMap { listener in
      guard !pids.contains(listener.pid) else { return nil }
      var result = listener
      let identity = known[listener.pid] ?? reading(listener.pid)
      known[listener.pid] = identity
      (result.userAtReading, result.opener) = identity
      return result
    }
  }
}

/// What was found so far, going through one process after the other.
private struct SocketReading {
  private(set) var listeners: [Listener] = []
  private(set) var connections: [Connection] = []
  private(set) var links: [SocketLink] = []
  private(set) var datagramPorts: [DatagramPort] = []
  private(set) var datagramConnections: [Connection] = []
  private(set) var pipes: [PipeEnd] = []
  private(set) var unixListeners: Set<Int32> = []
  private(set) var unreadable: Set<Int32> = []
  private(set) var channelHolders: Set<Int32> = []

  /// Kept from one process to the next, with room for all that almost any of them holds.
  private var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 4096)
  private var seen: Set<UInt64> = []

  mutating func read(_ pid: Int32) {
    guard let count = listDescriptors(of: pid) else {
      unreadable.insert(pid)
      return
    }
    seen.removeAll(keepingCapacity: true)
    for descriptor in descriptors[..<count] {
      switch Int32(bitPattern: descriptor.proc_fdtype) {
      case PROX_FDTYPE_SOCKET:
        readSocket(descriptor.proc_fd, of: pid)
      case PROX_FDTYPE_PIPE:
        readPipe(descriptor.proc_fd, of: pid)
      case PROX_FDTYPE_CHANNEL:
        channelHolders.insert(pid)
      default:
        break
      }
    }
  }

  private mutating func readSocket(_ descriptor: Int32, of pid: Int32) {
    var socket = socket_fdinfo()
    // A process may hold one socket under several descriptors.
    if read(descriptor, of: pid, as: PROC_PIDFDSOCKETINFO, into: &socket),
      seen.insert(socket.psi.soi_so).inserted
    {
      add(socket.psi, of: pid)
    }
  }

  private mutating func readPipe(_ descriptor: Int32, of pid: Int32) {
    var pipe = pipe_fdinfo()
    guard read(descriptor, of: pid, as: PROC_PIDFDPIPEINFO, into: &pipe),
      // Without another end nobody is there any more to read or to write.
      pipe.pipeinfo.pipe_peerhandle != 0, seen.insert(pipe.pipeinfo.pipe_handle).inserted
    else { return }
    let isWriting = Int32(bitPattern: pipe.pfi.fi_openflags) & FWRITE != 0
    pipes.append(
      PipeEnd(
        pid: pid, pipe: pipe.pipeinfo.pipe_handle, peer: pipe.pipeinfo.pipe_peerhandle,
        isWriting: isWriting,
        // Of several descriptors for one end the lowest comes first, so this one is never missed.
        isInput: !isWriting && descriptor == STDIN_FILENO))
  }

  /// Fills `info` with what the system tells about a descriptor, and says whether it did.
  private mutating func read<Info>(
    _ descriptor: Int32, of pid: Int32, as flavor: Int32, into info: inout Info
  ) -> Bool {
    let (isFull, error) = withUnsafeMutableBytes(of: &info) { buffer in
      let size = Int32(buffer.count)
      return (proc_pidfdinfo(pid, descriptor, flavor, buffer.baseAddress, size) == size, errno)
    }
    if isFull { return true }
    // Anything but closed in the meantime, or closed and its number given to something else, or
    // gone with its process.
    if error != EBADF, error != ENOTSOCK, error != ESRCH { unreadable.insert(pid) }
    return false
  }

  /// Fills `descriptors` and returns how many there are: none when the process is gone, and nil
  /// when it is there but does not let itself be read.
  private mutating func listDescriptors(of pid: Int32) -> Int? {
    while true {
      let (length, error) = descriptors.withUnsafeMutableBytes { buffer in
        // A process without a single descriptor gives no error, and leaves the last one here.
        errno = 0
        return (
          proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count)), errno
        )
      }
      guard length > 0 else { return error == 0 || error == ESRCH ? 0 : nil }
      let count = Int(length) / MemoryLayout<proc_fdinfo>.stride
      if count < descriptors.count { return count }
      // The system fills the room there is and does not say that there would have been more.
      descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 2 * count)
    }
  }

  private mutating func add(_ socket: socket_info, of pid: Int32) {
    switch Int(socket.soi_kind) {
    case SOCKINFO_TCP:
      add(socket.soi_proto.pri_tcp, of: pid)
    case SOCKINFO_IN where socket.soi_protocol == IPPROTO_UDP:
      let info = socket.soi_proto.pri_in
      if UInt16(truncatingIfNeeded: info.insi_fport) != 0 {
        let (local, remote) = info.sides
        datagramConnections.append(Connection(pid: pid, from: local, to: remote))
      } else if info.localPort != 0 {
        datagramPorts.append(DatagramPort(pid: pid, port: info.localPort))
      }
    case SOCKINFO_UN:
      if Int32(socket.soi_options) & SO_ACCEPTCONN != 0 {
        unixListeners.insert(pid)
      }
      let unix = socket.soi_proto.pri_un
      if unix.unsi_conn_so != 0 {
        links.append(
          SocketLink(
            pid: pid, socket: socket.soi_so, peer: unix.unsi_conn_so,
            // What comes of a connection at the server goes by the address of the socket that
            // was connected to. The client's own end has no address.
            isAccepted: unix.unsi_addr.ua_sun.sun_path.0 != 0))
      }
    default:
      break
    }
  }

  private mutating func add(_ tcp: tcp_sockinfo, of pid: Int32) {
    switch tcp.tcpsi_state {
    case TSI_S_LISTEN:
      let local = tcp.tcpsi_ini.local
      listeners.append(
        Listener(pid: pid, port: local.port, reach: Reach(address: local.address)))
    case TSI_S_ESTABLISHED:
      let (local, remote) = tcp.tcpsi_ini.sides
      connections.append(Connection(pid: pid, from: local, to: remote))
    default:
      break
    }
  }
}

/// One side of a connection over the internet protocol. A side that is open has zeros for what
/// is not settled.
private struct Side {
  let address: [UInt8]
  let port: UInt16

  init<Union>(_ address: Union, isShort: Bool, port: Int32) {
    self.address = withUnsafeBytes(of: address) { isShort ? Array($0.suffix(4)) : Array($0) }
    self.port = UInt16(bigEndian: UInt16(truncatingIfNeeded: port))
  }
}

extension Connection {
  fileprivate init(pid: Int32, from local: Side, to remote: Side) {
    self.init(
      pid: pid, localPort: local.port, remotePort: remote.port,
      // Whoever connects to an address the Mac has in a network does so from that address.
      peerIsThisMac: remote.address == local.address || Reach(address: remote.address) == .thisMac,
      peerAddress: remote.address)
  }
}

extension in_sockinfo {
  // An IPv6 socket may hold an IPv4 address in its last four bytes.
  private var isShort: Bool { Int32(insi_vflag) & INI_IPV4 != 0 }

  fileprivate var localPort: UInt16 { UInt16(bigEndian: UInt16(truncatingIfNeeded: insi_lport)) }

  fileprivate var local: Side { Side(insi_laddr, isShort: isShort, port: insi_lport) }

  fileprivate var sides: (local: Side, remote: Side) {
    (local, Side(insi_faddr, isShort: isShort, port: insi_fport))
  }
}
