import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Reads the sockets of processes that these tests have started.
struct SystemSocketsTests {
  let source = SystemSockets()

  @Test(arguments: [
    ("127.0.0.1", Reach.thisMac), ("0.0.0.0", .network), ("::1", .thisMac), ("::", .network),
    // This is how Java opens a port on 127.0.0.1.
    ("::ffff:127.0.0.1", .thisMac),
  ])
  func `a listening port is found with its reach and with who is connected to it`(
    address: String, reach: Reach
  ) throws {
    let server = try WorkingHelper("listen", address)
    defer { server.letGo() }
    let printed = try server.work()
    let port = try #require(UInt16(printed[0]))
    let client = try #require(Int32(printed[1]))

    let table = source.table(of: [server.pid, client])

    let listener = Listener(pid: server.pid, port: port, reach: reach)
    #expect(table.listeners == [listener])
    #expect(table.clients(of: listener) == 1)
    #expect(table.clients(of: [server.pid]) == Peers(pids: [client]))
    #expect(table.clients(of: [client]).isEmpty)
    #expect(table.peers(of: [client]) == Peers(pids: [server.pid]))
    // The server holds its end under two descriptors. It is one connection all the same.
    #expect(table.connections.map(\.pid) == [server.pid, client])
  }

  @Test func `a client whose process was not asked about is somebody nobody finds`() throws {
    let server = try WorkingHelper("listen", "127.0.0.1")
    defer { server.letGo() }
    _ = try server.work()

    #expect(source.table(of: [server.pid]).clients(of: [server.pid]) == Peers(unknown: 1))
  }

  @Test func `somebody who connects from another address more than once is one client`() throws {
    let server = try WorkingHelper("listen-outside", 3)
    defer { server.letGo() }
    let port = try #require(UInt16(try server.work()[0]))

    let table = source.table(of: [server.pid])

    let listener = Listener(pid: server.pid, port: port, reach: .network)
    #expect(table.listeners == [listener])
    #expect(table.clients(of: [server.pid]) == Peers(outsideThisMac: 3))
    #expect(table.clients(of: listener) == 1)
  }

  @Test func `a Unix socket is found with who offers it and with who is connected to it`() throws {
    let scratch = try TemporaryDirectory()
    let server = try WorkingHelper("listen-unix", "socket", in: scratch.url)
    defer { server.letGo() }
    let client = try #require(Int32(try server.work()[0]))

    let table = source.table(of: [server.pid, client])

    #expect(table.unixListeners == [server.pid])
    #expect(table.clients(of: [server.pid]) == Peers(pids: [client]))
    #expect(table.clients(of: [client]).isEmpty)
    #expect(table.peers(of: [client]) == Peers(pids: [server.pid]))
  }

  @Test(arguments: ["127.0.0.1", "::1"])
  func `a UDP port is found when everybody may send to it`(address: String) throws {
    let helper = try WorkingHelper("open-udp", address)
    defer { helper.letGo() }
    let port = try #require(UInt16(try helper.work()[0]))

    let table = source.table(of: [helper.pid])

    #expect(table.datagramPorts == [DatagramPort(pid: helper.pid, port: port)])
  }

  @Test(arguments: ["127.0.0.1", "::1"])
  func `whoever is connected to an open UDP port is found as well`(address: String) throws {
    let server = try WorkingHelper("open-udp", address)
    defer { server.letGo() }
    let printed = try server.work()
    let port = try #require(UInt16(printed[0]))
    let client = try #require(Int32(printed[1]))

    let table = source.table(of: [server.pid, client])

    #expect(table.clients(of: [server.pid]) == Peers(pids: [client]))
    #expect(table.clients(of: [client]).isEmpty)
    #expect(table.peers(of: [client]) == Peers(pids: [server.pid]))
    // The server is connected to its own port, too.
    #expect(table.datagramConnections.map(\.pid) == [server.pid, client])
    #expect(table.datagramConnections.map(\.remotePort) == [port, port])
  }

  @Test func `the other end of a pipe is found, and which of the two writes`() throws {
    // The helper reads from this process, and writes to it.
    let helper = try WorkingHelper("allocate", 1)
    defer { helper.letGo() }
    _ = try helper.work()

    let table = source.table(of: [helper.pid, getpid()])

    #expect(table.peers(of: [helper.pid], countingPipes: true).pids == [getpid()])
    #expect(table.writers(to: [helper.pid]) == Peers(pids: [getpid()]))
    #expect(table.writers(to: [getpid()]).pids.contains(helper.pid))
    // This process has an input of its own, whatever that is.
    #expect(table.inputWriters(to: [helper.pid]) == Peers(pids: [getpid()]))
    #expect(!table.inputWriters(to: [getpid()]).pids.contains(helper.pid))
    #expect(table.unreadable.isEmpty)
  }

  @Test func `an end to write into is no input, wherever a program holds it`() throws {
    // As with `server 0>&1 | tee log`.
    let (output, helper) = (Pipe(), Process())
    helper.executableURL = Helper.url
    helper.arguments = ["sleep", "30"]
    helper.standardInput = output.fileHandleForWriting
    helper.standardOutput = output
    helper.standardError = FileHandle.nullDevice
    try helper.run()
    defer { helper.terminate() }

    let pipes = source.table(of: [helper.processIdentifier]).pipes

    #expect(pipes.map(\.isWriting) == [true])
    #expect(pipes.map(\.isInput) == [false])
  }

  @Test func `a pipe that nobody holds the other end of any more connects with nobody`()
    async throws
  {
    let (input, output, helper) = (Pipe(), Pipe(), Process())
    helper.executableURL = Helper.url
    helper.arguments = ["sleep", "30"]
    helper.standardInput = input
    helper.standardOutput = output
    helper.standardError = output
    try helper.run()
    defer { helper.terminate() }

    // What it prints and what it complains about goes into the same pipe.
    let pipes = source.table(of: [helper.processIdentifier]).pipes
    #expect(pipes.map(\.isWriting) == [false, true])
    #expect(pipes.map(\.isInput) == [true, false])
    try input.fileHandleForWriting.close()
    try output.fileHandleForReading.close()
    // What another test is starting right now holds everything this process does for a moment.
    for _ in 0..<100 where !source.table(of: [helper.processIdentifier]).pipes.isEmpty {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(source.table(of: [helper.processIdentifier]).pipes.isEmpty)
  }

  @Test func `a process that may not be read is told from one that has nothing or is gone`() throws
  {
    let idle = try Helper.sleeping()
    defer { idle.terminate() }
    let gone = try Helper.sleeping(seconds: 0)
    gone.waitUntilExit()
    let parent = try WorkingHelper("abandon", 0)
    defer { parent.letGo() }
    let zombie = try #require(Int32(try parent.work()[0]))

    // The first process belongs to the administrator.
    let table = source.table(of: [1, idle.processIdentifier, gone.processIdentifier, zombie])

    #expect(table.unreadable == [1])
  }

  @Test func `nothing is missed in a process that holds thousands of descriptors`() throws {
    let helper = try WorkingHelper("open-many", 9_000)
    defer { helper.letGo() }
    let port = try #require(UInt16(try helper.work()[0]))

    let table = source.table(of: [helper.pid])

    #expect(table.datagramPorts == [DatagramPort(pid: helper.pid, port: port)])
  }
}
