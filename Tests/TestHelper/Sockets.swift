import Darwin

/// Runs one of the modes that are about sockets. False when it is none of them.
func runSocketMode(_ mode: String, _ argument: String) -> Bool {
  switch mode {
  case "listen":
    workWhenAsked { listen(on: argument) }
  case "connect":
    waitForEnd(of: connect(SOCK_STREAM, to: argument))
  case "listen-outside":
    workWhenAsked { listen(visitedTimes: Int32(argument) ?? 0) }
  case "hand-over":
    workWhenAsked { waitpid(start("open-and-end", argument), nil, 0) }
  case "open-and-end":
    leavePort(on: argument)
  case "stay":
    waitForByte()
  case "listen-unix":
    workWhenAsked { listen(at: argument) }
  case "connect-unix":
    let client = must(socket(AF_UNIX, SOCK_STREAM, 0))
    must(withUnixAddress(argument) { connect(client, $0, $1) })
    waitForEnd(of: client)
  case "open-udp":
    workWhenAsked { openUDPPorts(on: argument) }
  case "connect-udp":
    // Nobody notices when a UDP socket gets connected, so it has to say something.
    must(Int32(send(connect(SOCK_DGRAM, to: argument), "!", 1, 0)))
    waitForByte()
  case "answer":
    waitForByte()
    answer(on: argument)
  case "ask":
    workWhenAsked { ask(argument) }
  case "open-many":
    workWhenAsked { openDescriptors(UInt64(argument) ?? 0) }
  default:
    return false
  }
  return true
}

/// Listens on a port of the address, with a copy of this process connected to it.
///
/// Somebody else on this Mac may listen on the same port, but only on 127.0.0.1. Whoever connects
/// there gets to them and never comes here, so then it is tried with another port.
private func listen(on address: String) {
  for _ in 0..<4 {
    let (server, place) = makeSocket(SOCK_STREAM, for: address)
    must(bind(server, place.ai_addr, place.ai_addrlen))
    must(listen(server, 1))
    keepFromCopies(server)
    let port = port(of: server)
    let client = start("connect", "\(address == "::1" ? address : "127.0.0.1") \(port)")
    var arrival = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
    if must(poll(&arrival, 1, 1000)) == 1 {
      print(port)
      print(client)
      // A program that uses a connection for its input and its output holds it twice.
      must(dup(must(accept(server, nil, nil))))
      return
    }
    kill(client, SIGKILL)
    waitpid(client, nil, 0)
    close(server)
  }
  exit(77)
}

/// Listens for everybody, with that many connections from another address than the one they go to.
/// Somebody outside this Mac looks like that to a server, and this way it takes no network.
private func listen(visitedTimes count: Int32) {
  let (server, place) = makeSocket(SOCK_STREAM, for: "::")
  must(bind(server, place.ai_addr, place.ai_addrlen))
  must(listen(server, count))
  let port = port(of: server)
  for _ in 0..<count {
    _ = connect(SOCK_STREAM, to: "::1 \(port)", from: "fe80::1%lo0")
    must(accept(server, nil, nil))
  }
  print(port)
}

/// Opens a port of the address and leaves it to a copy of this process, which holds it until
/// standard input closes.
private func leavePort(on address: String) {
  let (server, place) = makeSocket(SOCK_STREAM, for: address)
  must(bind(server, place.ai_addr, place.ai_addrlen))
  must(listen(server, 1))
  print(port(of: server))
  print(start("stay", address))
}

/// Listens on a port of the address and gives everybody who connects back what they have sent,
/// until standard input closes.
private func answer(on address: String) {
  let (server, place) = makeSocket(SOCK_STREAM, for: address)
  must(bind(server, place.ai_addr, place.ai_addrlen))
  must(listen(server, 1))
  print(port(of: server))
  print("done")
  fflush(stdout)
  var watched = [STDIN_FILENO, server].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
  while poll(&watched, 2, -1) > 0, watched[0].revents == 0 {
    let client = must(accept(server, nil, nil))
    var byte: UInt8 = 0
    must(Int32(read(client, &byte, 1)))
    must(Int32(write(client, &byte, 1)))
    must(close(client))
  }
}

/// Sends one request to a server, and waits until it was answered.
private func ask(_ target: String) {
  let server = connect(SOCK_STREAM, to: target)
  must(Int32(send(server, "?", 1, 0)))
  waitForEnd(of: server)
}

/// The same with a Unix socket. The path is short enough only when it starts in this directory.
private func listen(at path: String) {
  let server = must(socket(AF_UNIX, SOCK_STREAM, 0))
  must(withUnixAddress(path) { bind(server, $0, $1) })
  must(listen(server, 1))
  keepFromCopies(server)
  print(start("connect-unix", path))
  must(accept(server, nil, nil))
}

/// Opens a UDP port for everybody, with a copy of this process connected to it. This process is
/// connected to it as well, and has a socket without a port.
private func openUDPPorts(on address: String) {
  let (open, place) = makeSocket(SOCK_DGRAM, for: address)
  must(bind(open, place.ai_addr, place.ai_addrlen))
  keepFromCopies(open)
  let target = "\(address) \(port(of: open))"
  print(port(of: open))
  print(start("connect-udp", target))
  var byte: UInt8 = 0
  must(Int32(recv(open, &byte, 1, 0)))
  _ = connect(SOCK_DGRAM, to: target)
  _ = makeSocket(SOCK_DGRAM, for: address)
}

/// Holds that many descriptors, and after them a UDP port.
private func openDescriptors(_ count: UInt64) {
  var limit = rlimit()
  must(getrlimit(RLIMIT_NOFILE, &limit))
  limit.rlim_cur = min(count + 100, limit.rlim_max)
  must(setrlimit(RLIMIT_NOFILE, &limit))
  for _ in 0..<count {
    must(dup(STDIN_FILENO))
  }
  let (last, place) = makeSocket(SOCK_DGRAM, for: "127.0.0.1")
  must(bind(last, place.ai_addr, place.ai_addrlen))
  print(port(of: last))
}

// MARK: Calls

/// Gives up when the system said no.
@discardableResult
private func must(_ result: Int32) -> Int32 {
  guard result >= 0 else {
    perror("aam-test-helper")
    exit(75)
  }
  return result
}

/// An address the way the system takes it.
private func resolve(_ address: String, port: String = "0", for kind: Int32) -> addrinfo {
  var wanted = addrinfo()
  wanted.ai_flags = AI_NUMERICHOST
  wanted.ai_socktype = kind
  var found: UnsafeMutablePointer<addrinfo>?
  guard getaddrinfo(address, port, &wanted, &found) == 0, let found else { exit(68) }
  return found.pointee
}

/// A socket that fits the address, and the address the way the system takes it.
private func makeSocket(
  _ kind: Int32, for address: String, port: String = "0"
) -> (socket: Int32, address: addrinfo) {
  let place = resolve(address, port: port, for: kind)
  return (must(socket(place.ai_family, kind, 0)), place)
}

/// A socket that is connected to an address and a port, which are written with a space between.
///
/// - Parameter own: The address it connects from. Without one the system picks it.
private func connect(_ kind: Int32, to target: String, from own: String? = nil) -> Int32 {
  let parts = target.split(separator: " ").map(String.init)
  let (client, server) = makeSocket(kind, for: parts[0], port: parts[1])
  if let place = own.map({ resolve($0, for: kind) }) {
    must(bind(client, place.ai_addr, place.ai_addrlen))
  }
  must(connect(client, server.ai_addr, server.ai_addrlen))
  return client
}

private func port(of socket: Int32) -> UInt16 {
  // The older version of the internet protocol has the port in the same place.
  var address = sockaddr_in6()
  var size = socklen_t(MemoryLayout<sockaddr_in6>.size)
  must(
    withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &size) }
    })
  return UInt16(bigEndian: address.sin6_port)
}

private func withUnixAddress(
  _ path: String, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32
) -> Int32 {
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
  return withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      call($0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
  }
}

/// Without this a copy of this process would hold the socket too, and listen as well.
private func keepFromCopies(_ socket: Int32) {
  must(fcntl(socket, F_SETFD, FD_CLOEXEC))
}

/// Returns when the other side is gone.
private func waitForEnd(of connection: Int32) {
  var byte: UInt8 = 0
  while read(connection, &byte, 1) > 0 {}
}
