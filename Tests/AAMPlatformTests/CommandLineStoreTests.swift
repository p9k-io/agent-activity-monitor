import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What `aam` does with a store it cannot use, above all with one that an older version of the app
/// has written. Homebrew replaces the app while it runs, so that version may still be writing to it.
@Suite(.timeLimit(.minutes(1)))
struct CommandLineStoreTests: CommandLineSuite {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.directory("home")
    try Database(url: store).execute(
      StoreMigrationTests.firstSchema + StoreMigrationTests.firstRows)
  }

  /// What a person and an agent are told.
  var reason: String {
    "The store at \(store.path) cannot be used: \(StoreMigrationTests.tooOld)."
  }

  func version() throws -> Int64? {
    try Database(url: store, access: .readOnly).rows("PRAGMA user_version") { $0.integer(0) }.first
  }

  @Test(arguments: [
    ["report"], ["report", "--programs"], ["requests"], ["request-cleanup", "4242"],
  ])
  func `a command that needs it says why it cannot have it`(arguments: [String]) throws {
    let result = try complaints(arguments)

    #expect(result.status == 1)
    #expect(result.text.contains("aam: \(reason)\n"))
    #expect(try version() == 1)
  }

  @Test func `a command that can do without it says so and goes on`() throws {
    let result = try complaints(["sessions", "--json"])

    #expect(result.status == 0)
    #expect(
      result.text.contains(
        "aam: \(reason) What follows goes without what the app remembers.\n"))
    #expect(try json("sessions", "--json")["sessions"] is [Any])
    #expect(try version() == 1)
  }

  @Test func `an agent is told why its request cannot be filed or found`() throws {
    let replies = try converse([
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"request_cleanup","arguments":{"pids":[4242]}}}"#,
      #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_request","arguments":{"id":"waiting"}}}"#,
      #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_sessions","arguments":{}}}"#,
    ])

    #expect(
      replies.map { $0["result"]?["isError"] } == [.bool(true), .bool(true), .bool(false)])
    let texts = replies.prefix(2).map { $0["result"]?["content"]?.array?.first?["text"]?.string }
    #expect(texts == [reason, reason])
    #expect(try version() == 1)
  }

  /// It can be opened then, and only the answer is missing.
  @Test(arguments: [
    (["requests"], "requests"), (["request-cleanup", "4242"], "requests"),
    (["report"], "history"), (["report", "--programs"], "program_load"),
  ])
  func `a store that is damaged is named as well`(arguments: [String], table: String) throws {
    try damage(table)

    let result = try complaints(arguments)

    #expect(result.status == 1)
    #expect(result.text.contains("aam: \(damaged(table))\n"))
  }

  @Test func `an agent is told which store is damaged`() throws {
    try damage("requests")

    let replies = try converse([
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"request_cleanup","arguments":{"pids":[4242]}}}"#,
      #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_request","arguments":{"id":"waiting"}}}"#,
    ])

    let texts = replies.map { $0["result"]?["content"]?.array?.first?["text"]?.string }
    #expect(texts == [damaged("requests"), damaged("requests")])
  }

  func damage(_ table: String) throws {
    _ = try Store(url: store, upgrading: true)
    try Database(url: store).execute("DROP TABLE \(table)")
  }

  func damaged(_ table: String) -> String {
    "The store at \(store.path) cannot be used: no such table: \(table)."
  }

  @Test func `everything in it is there once the app has brought it up to date`() throws {
    _ = try Store(url: store, upgrading: true)

    let rows = try #require(try json("requests", "--json")["requests"] as? [[String: Any]])

    #expect(rows.map { $0["id"] as? String } == ["waiting", "decided"])
  }
}
