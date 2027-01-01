import AAMPlatform
import Foundation
import Testing

/// Asks the built `aam` about processes on the machine the tests run on.
@Suite(.timeLimit(.minutes(1)))
struct CommandLineWhyTests: CommandLineSuite {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.directory("home")
  }

  /// Helpers with an argument nobody else has. It is the name of a socket, so it is harmless.
  func startWithSecret(from program: URL = Helper.url) throws -> WorkingHelper {
    let helper = try WorkingHelper("listen-unix", "secret-argument", in: scratch.url, from: program)
    _ = try helper.work()
    return helper
  }

  /// What `aam why` prints about a helper that runs.
  func explain(_ helper: WorkingHelper, _ options: String...) throws -> String {
    let result = try run(["why", String(helper.pid)] + options)
    #expect(result.status == 0)
    return String(decoding: result.output, as: UTF8.self)
  }

  @Test func `a running process is explained, and what it was started with is not told`() throws {
    let helper = try startWithSecret()
    defer { helper.letGo() }

    let text = try explain(helper)

    #expect(text.hasPrefix("aam-test-helper (\(helper.pid))\n"))
    #expect(text.contains("\nBelongs to  "))
    #expect(!text.contains("secret-argument"))
  }

  @Test func `a program gets the same as JSON, without what the process was started with`() throws {
    let helper = try startWithSecret()
    defer { helper.letGo() }

    let printed = try explain(helper, "--json")

    #expect(!printed.contains("secret-argument"))
    let row = try JSONDecoder().decode(JSONValue.self, from: Data(printed.utf8))
    #expect(row["pid"] == .integer(Int64(helper.pid)))
    #expect(row["name"] == .string("aam-test-helper"))
    #expect(row["executablePath"] == .string(Helper.url.path))
    #expect(row["verdict"]?.string != nil)
    #expect(row["reason"]?.string != nil)
    #expect(row["signedBy"]?["kind"] == .string("localOnly"))
    // Its client is a copy of it, connected through the socket.
    #expect(
      row["connectedTo"]?["processes"]?.array?.map { $0["name"] } == [.string("aam-test-helper")])
  }

  @Test func `a process of somebody else is explained as far as anybody can tell`() throws {
    let row = try json("why", "1", "--json")

    #expect(row["name"] as? String == "launchd")
    #expect(row["verdict"] as? String == "leaveIt")
    #expect(row["reason"] as? String == "It belongs to macOS, not to you.")
    #expect(row["connectedTo"] == nil)
    #expect(row["activity"] as? String == "notWatched")
  }

  @Test func `a process that does not run ends with 1 and nothing is printed`() throws {
    let helper = try Helper.sleeping(seconds: 0)
    helper.waitUntilExit()

    let result = try run("why", String(helper.processIdentifier))

    #expect(result.status == 1)
    #expect(result.output.isEmpty)
  }

  /// A name that would turn the text red, ring the bell and go on in a line of its own.
  static let harmful = "ex\u{1B}[31mam\u{7}ple\nname"

  @Test(arguments: [[], ["--json"]])
  func `a name cannot control the terminal it is printed in`(options: [String]) throws {
    let program = scratch.url.appending(path: Self.harmful)
    try FileManager.default.copyItem(at: Helper.url, to: program)
    let helper = try startWithSecret(from: program)
    defer { helper.letGo() }

    let result = try run(["why", String(helper.pid)] + options)

    let printed = String(decoding: result.output, as: UTF8.self)
    #expect(printed.unicodeScalars.allSatisfy { $0 == "\n" || $0.value >= 0x20 })
    if options.isEmpty {
      #expect(printed.hasPrefix("example name (\(helper.pid))\n"))
    } else {
      // Whoever reads the JSON gets the name as it is.
      let row = try JSONDecoder().decode(JSONValue.self, from: result.output)
      #expect(row["name"] == .string(Self.harmful))
    }
  }

  @Test func `an agent gets the same`() throws {
    let helper = try startWithSecret()
    defer { helper.letGo() }

    let replies = try converse([
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"explain_process","arguments":{"pid":\#(helper.pid)}}}"#,
      #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"explain_process","arguments":{"pid":"all"}}}"#,
      #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"explain_process","arguments":{}}}"#,
    ])

    let row = try toolResult(try #require(replies.first))
    #expect(row["pid"] == .integer(Int64(helper.pid)))
    #expect(row["name"] == .string("aam-test-helper"))
    #expect(row["verdict"]?.string != nil)
    #expect(row["signedBy"]?["kind"] == .string("localOnly"))
    #expect(replies.dropFirst().map { $0["result"]?["isError"] } == [.bool(true), .bool(true)])
  }
}
