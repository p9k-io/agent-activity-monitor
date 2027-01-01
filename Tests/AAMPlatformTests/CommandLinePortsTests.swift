import AAMPlatform
import Darwin
import Foundation
import Testing

/// Asks the built `aam` about ports on the machine the tests run on.
@Suite(.timeLimit(.minutes(1)))
struct CommandLinePortsTests: CommandLineSuite {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.directory("home")
  }

  /// A port nobody listens on. The system has just given it to this process, and gives it to nobody
  /// else for a while.
  func unusedPort() throws -> UInt16 {
    let socket = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(socket) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    let result = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(socket, $0, size) == 0 ? getsockname(socket, $0, &size) : -1
      }
    }
    try #require(result == 0)
    return UInt16(bigEndian: address.sin_port)
  }

  @Test func `a port somebody holds ends with 0 and tells who that is`() throws {
    let server = try WorkingHelper("listen", "127.0.0.1")
    defer { server.letGo() }
    let port = try server.work()[0]

    let result = try run(["ports", port], withoutNettop: true)

    #expect(result.status == 0)
    let text = String(decoding: result.output, as: UTF8.self)
    #expect(text.hasPrefix("PORT"))
    #expect(text.contains("aam-test-helper"))
    #expect(text.contains(String(server.pid)))
  }

  @Test func `a program gets the same as JSON, and whether other users were asked`() throws {
    let server = try WorkingHelper("listen", "0.0.0.0")
    defer { server.letGo() }
    let port = try server.work()[0]

    let result = try run(["ports", port, "--json"], withoutNettop: true)

    #expect(result.status == 0)
    let report = try JSONDecoder().decode(JSONValue.self, from: result.output)
    #expect(report["foreignPortsRead"] == .bool(false))
    #expect(report["takenAt"]?.string != nil)
    #expect(report["ports"]?.array?.count == 1)
    let row = report["ports"]?.array?.first
    #expect(row?["port"] == UInt16(port).map { .integer(Int64($0)) })
    #expect(row?["pid"] == .integer(Int64(server.pid)))
    #expect(row?["program"] == .string("aam-test-helper"))
    #expect(row?["reach"] == .string("network"))
    #expect(row?["clients"] == .integer(1))
  }

  /// `ssh -f` leaves its port to a copy of itself and ends, and a server may outlive the process
  /// that has opened its port for it. `nettop` goes on naming the one that is gone.
  @Test func `a port that was handed on is listed for whoever holds it, and for nobody else`()
    throws
  {
    let helper = try WorkingHelper("hand-over", "127.0.0.1")
    defer { helper.letGo() }
    let printed = try helper.work()
    let holder = try #require(Int64(printed[1]))

    let result = try run("ports", printed[0], "--json")

    let report = try JSONDecoder().decode(JSONValue.self, from: result.output)
    #expect(report["ports"]?.array?.map { $0["pid"] } == [.integer(holder)])
    // On a Mac with a lot to do the ports of other users may not be there in time.
    #expect(!toolsMustAnswer || report["foreignPortsRead"] == .bool(true))
  }

  @Test func `a free port ends with 1`() throws {
    let port = try unusedPort()

    let result = try run("ports", String(port))

    let text = String(decoding: result.output, as: UTF8.self)
    if result.status == 1 {
      #expect(text == "Port \(port) is free.\n")
    } else {
      // On a Mac with a lot to do the ports of other users may not be there in time.
      #expect(!toolsMustAnswer && result.status == 2)
    }
  }

  @Test func `a port ends with 2 when nobody can tell whether another user holds it`() throws {
    let port = try unusedPort()

    let result = try run(["ports", String(port)], withoutNettop: true)

    #expect(result.status == 2)
    #expect(
      String(decoding: result.output, as: UTF8.self)
        == "No process of yours holds port \(port). "
        + "Whether another user does cannot be told right now.\n")
  }

  @Test(arguments: ["0", "65536", "-1", "http"])
  func `what is no port is refused, and not taken for a free one`(port: String) throws {
    #expect(try run("ports", port).status == EX_USAGE)
  }

  @Test func `an agent gets the same`() throws {
    let server = try WorkingHelper("listen", "127.0.0.1")
    defer { server.letGo() }
    let port = try server.work()[0]

    let replies = try converse(
      [
        #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_ports","arguments":{"port":\#(port)}}}"#,
        #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_ports","arguments":{"port":70000}}}"#,
      ], withoutNettop: true)

    let report = try toolResult(try #require(replies.first))
    #expect(report["ports"]?.array?.map { $0["pid"] } == [.integer(Int64(server.pid))])
    #expect(report["ports"]?.array?.first?["program"] == .string("aam-test-helper"))
    #expect(replies.last?["result"]?["isError"] == .bool(true))
  }
}
