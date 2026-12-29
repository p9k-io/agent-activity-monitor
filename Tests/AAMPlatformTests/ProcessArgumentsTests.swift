import AAMPlatform
import Testing

struct ProcessArgumentsTests {
  /// Builds a buffer in the layout `sysctl KERN_PROCARGS2` returns: the argument count, the
  /// executable path, padding, the arguments, then the environment.
  func buffer(
    path: String,
    arguments: [String],
    environment: [String],
    padding: Int = 3
  ) -> [UInt8] {
    var bytes = withUnsafeBytes(of: Int32(arguments.count)) { Array($0) }
    bytes += Array(path.utf8) + [UInt8](repeating: 0, count: 1 + padding)
    for string in arguments + environment {
      bytes += Array(string.utf8) + [0]
    }
    bytes += [0]
    return bytes
  }

  /// The same after the program has written a title over its command line, the way libuv does it:
  /// what does not fit is cut off, and what is left over is filled with zeros.
  func buffer(
    path: String, arguments: [String], title: String, environment: [String]
  ) -> [UInt8] {
    let room = arguments.reduce(0) { $0 + $1.utf8.count + 1 }
    let text = Array(title.utf8.prefix(room - 1))
    let start = MemoryLayout<Int32>.size + path.utf8.count + 4
    var bytes = buffer(path: path, arguments: arguments, environment: environment)
    bytes.replaceSubrange(
      start..<(start + room), with: text + [UInt8](repeating: 0, count: room - text.count))
    return bytes
  }

  @Test func `the executable path and the arguments are read`() throws {
    let bytes = buffer(
      path: "/opt/bin/node", arguments: ["node", "server.js", "--port", "3000"], environment: [])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: []))

    #expect(parsed.executablePath == "/opt/bin/node")
    #expect(parsed.arguments == ["node", "server.js", "--port", "3000"])
  }

  @Test func `only environment variables on the marker list are kept`() throws {
    let bytes = buffer(
      path: "/opt/bin/node",
      arguments: ["node"],
      environment: ["HOME=/Users/someone", "SESSION_ID=abc", "API_TOKEN=do-not-read"])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.markers == ["SESSION_ID": "abc"])
  }

  @Test func `an empty argument does not shift the ones after it`() throws {
    let bytes = buffer(
      path: "/bin/tool", arguments: ["tool", "", "last"], environment: ["SESSION_ID=abc"])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.arguments == ["tool", "", "last"])
    #expect(parsed.markers == ["SESSION_ID": "abc"])
  }

  @Test func `a marker value may itself contain an equals sign`() throws {
    let bytes = buffer(path: "/bin/tool", arguments: ["tool"], environment: ["SESSION_ID=a=b"])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.markers == ["SESSION_ID": "a=b"])
  }

  // MARK: Titles

  @Test(arguments: [
    ["python3", "jobs.py", "SESSION_ID=example"],
    ["python", "SESSION_ID=example"],
    ["other", "", "SESSION_ID=example"],
    ["other", "SESSION_ID=example"],
  ])
  func `assignments before the argument count never supply markers`(arguments: [String]) throws {
    let bytes = buffer(
      path: "/opt/bin/python3.13", arguments: arguments, environment: ["LANG=C", "SECOND=yes"])
    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID", "SECOND"]))
    #expect(parsed.markers == ["SECOND": "yes"])
    if arguments.contains("jobs.py") { #expect(parsed.arguments == arguments) }
  }

  static let environment = ["HOME=/Users/someone", "API_TOKEN=abc", "SESSION_ID=abc", "LANG=C"]

  @Test(arguments: [
    // npm always does that, and it leaves a lot of room.
    (["node", "/opt/bin/npm", "run", "dev"], "npm run dev", 0),
    (["node", "/work/storefront/server.js", "--port", "3000"], "example", 0),
    (["node", "server.js"], "node", 0),
    // All of it, and all but one or two characters.
    (["node", "server.js"], "next-server (v16.1.0)", 1),
    (["node", "server.js", "3000"], "next-server (v16.1", 1),
    (["node", "server.js", "3000"], "next-server (v16.1.", 2),
    (["node", "a", "b", "c", "d", "e", "f"], "next-server (v16.1.0)", 6),
    (["node", "server.js", "3000"], "", 3),
  ])
  func `a title keeps the environment private and only unambiguous markers count`(
    arguments: [String], title: String, ambiguousEntries: Int
  ) throws {
    for place in Self.environment.indices {
      var environment = Self.environment
      environment.swapAt(place, 2)
      let bytes = buffer(
        path: "/opt/bin/node", arguments: arguments, title: title, environment: environment)

      let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

      #expect(parsed.markers == (place < ambiguousEntries ? [:] : ["SESSION_ID": "abc"]))
      #expect(parsed.arguments.allSatisfy { !$0.contains("=") })
      #expect(parsed.arguments.first.map(title.hasPrefix) ?? title.isEmpty)
    }
  }

  @Test func `an entry with an unusual name hides none of those before it`() throws {
    let bytes = buffer(
      path: "/opt/bin/node", arguments: ["node", "a", "b", "c", "d"], title: "example-1",
      environment: ["API_TOKEN=abc", "npm_package_bin_my-tool=x", "SESSION_ID=abc", "LANG=C"])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.markers == ["SESSION_ID": "abc"])
    #expect(parsed.arguments.filter { !$0.isEmpty } == ["example-1"])
  }

  @Test(arguments: [
    ("/usr/bin/env", ["env", "SESSION_ID=abc", "example", "MODE=fast"]),
    ("/usr/bin/make", ["/usr/bin/make", "CC=clang", "SESSION_ID=abc"]),
    ("/bin/zsh", ["-zsh", "SESSION_ID=abc"]),
    // Whoever started it called it by another name.
    ("/opt/example/node", ["example-agent", "--mode=fast", "/opt/example/index.js"]),
    ("/opt/example/node", ["example-agent", "run", "https://example.com/?a=b"]),
  ])
  func `a program without a title keeps all its arguments`(path: String, arguments: [String]) throws
  {
    let bytes = buffer(path: path, arguments: arguments, environment: ["LANG=C"])

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.arguments == arguments)
    #expect(parsed.markers == [:])
  }

  /// Programs written in Ruby or Python use the room of the environment as well.
  @Test func `a title that was written over the environment, too, leaves nothing to read`() throws {
    var bytes = buffer(
      path: "/opt/bin/ruby", arguments: ["ruby", "a", "b"], environment: ["SESSION_ID=abc"])
    let start = MemoryLayout<Int32>.size + "/opt/bin/ruby".utf8.count + 4
    let title = Array("example worker 1".utf8)
    bytes.replaceSubrange(
      start..., with: title + [UInt8](repeating: 0, count: bytes.count - start - title.count))

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: ["SESSION_ID"]))

    #expect(parsed.arguments == ["example worker 1", "", ""])
    #expect(parsed.markers == [:])
  }

  @Test func `a buffer too short to hold the argument count is rejected`() {
    #expect(ProcessArguments.parse([1, 0], markerNames: []) == nil)
  }

  @Test func `a truncated buffer yields the arguments that are complete`() throws {
    var bytes = buffer(path: "/bin/tool", arguments: ["tool", "one", "two"], environment: [])
    // Cuts the final terminator and the whole of "two" with its terminator.
    bytes.removeLast(5)

    let parsed = try #require(ProcessArguments.parse(bytes, markerNames: []))

    #expect(parsed.arguments == ["tool", "one"])
  }
}
