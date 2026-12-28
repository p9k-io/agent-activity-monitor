import AAMPlatform
import Foundation
import Testing

/// Runs the built `aam` against the machine the tests run on. Everything it does to the machine
/// is read-only, what it remembers goes to a scratch store, and the home directory it is given
/// is an empty one, so that it reads nothing of whoever runs the tests.
protocol CommandLineSuite {
  /// Has an empty folder called `home`.
  var scratch: TemporaryDirectory { get }
}

extension CommandLineSuite {
  var store: URL { scratch.url.appendingPathComponent("aam.sqlite") }
  /// Where the built `aam` is.
  var command: URL { Helper.url.deletingLastPathComponent().appendingPathComponent("aam") }

  /// What `aam` is started with: the scratch store, and the scratch home in place of the
  /// real one.
  var environment: [String: String] {
    [
      "AAM_STORE": store.path,
      "CFFIXED_USER_HOME": scratch.url.appendingPathComponent("home").path,
    ]
  }

  /// `aam`, ready to be started.
  ///
  /// - Parameter withoutNettop: Whether macOS keeps it from starting `nettop`, so that nobody tells
  ///   it about the ports of other users. On a busy Mac that takes seconds, too.
  private func aam(_ arguments: [String], withoutNettop: Bool) -> Process {
    let aam = Process()
    if withoutNettop {
      let rules = #"(version 1)(allow default)(deny process-exec* (literal "/usr/bin/nettop"))"#
      aam.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
      aam.arguments = ["-p", rules, command.path] + arguments
    } else {
      aam.executableURL = command
      aam.arguments = arguments
    }
    aam.environment = environment
    aam.standardError = FileHandle.nullDevice
    return aam
  }

  func run(_ arguments: String...) throws -> (status: Int32, output: Data) {
    try run(arguments)
  }

  func run(
    _ arguments: [String], withoutNettop: Bool = false
  ) throws -> (status: Int32, output: Data) {
    let aam = aam(arguments, withoutNettop: withoutNettop)
    let output = Pipe()
    aam.standardOutput = output
    try aam.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    aam.waitUntilExit()
    return (aam.terminationStatus, data)
  }

  /// What `aam` tells whoever has started it, apart from its output.
  func complaints(_ arguments: [String]) throws -> (status: Int32, text: String) {
    let aam = aam(arguments, withoutNettop: false)
    let errors = Pipe()
    aam.standardError = errors
    aam.standardOutput = FileHandle.nullDevice
    try aam.run()
    let data = errors.fileHandleForReading.readDataToEndOfFile()
    aam.waitUntilExit()
    return (aam.terminationStatus, String(decoding: data, as: UTF8.self))
  }

  func json(_ arguments: String...) throws -> [String: Any] {
    let result = try run(arguments)
    #expect(result.status == 0)
    return try #require(JSONSerialization.jsonObject(with: result.output) as? [String: Any])
  }

  /// Starts `aam mcp`, sends the messages one per line and returns the replies.
  func converse(_ messages: [String], withoutNettop: Bool = false) throws -> [JSONValue] {
    let aam = aam(["mcp"], withoutNettop: withoutNettop)
    let input = Pipe()
    let output = Pipe()
    aam.standardInput = input
    aam.standardOutput = output
    try aam.run()
    input.fileHandleForWriting.write(Data((messages.joined(separator: "\n") + "\n").utf8))
    try input.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    aam.waitUntilExit()
    #expect(aam.terminationStatus == 0)
    return try data.split(separator: UInt8(ascii: "\n")).map {
      try JSONDecoder().decode(JSONValue.self, from: Data($0))
    }
  }

  /// The JSON a tool call answered with.
  func toolResult(_ reply: JSONValue) throws -> JSONValue {
    let text = try #require(reply["result"]?["content"]?.array?.first?["text"]?.string)
    return try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
  }
}
