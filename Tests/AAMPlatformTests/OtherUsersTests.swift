import AAMCore
import Darwin
import Foundation
import Testing

@testable import AAMPlatform

/// What can be known about the processes of other users, of which macOS tells little.
struct OtherUsersTests {
  let scratch: TemporaryDirectory

  init() throws { scratch = try TemporaryDirectory() }

  /// The helper, which calls itself by `title` from its first moment on.
  func helper(called title: String) throws -> WorkingHelper {
    let script = try scratch.file(
      "start", "#!/bin/zsh -f\nexec -a '\(title)' '\(Helper.url.path)' \"$@\"\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    return try WorkingHelper("allocate", 1, from: script)
  }

  /// A process can call itself anything, and many programs write into that what they were started
  /// with. `ps` tells it to everybody.
  @Test(arguments: [
    "exampled: worker --token=secret-argument", "example serve secret-argument",
    "/opt/bin/example --token=secret-argument",
  ])
  func `a process is known by its file, and never by what it calls itself`(title: String) throws {
    let helper = try helper(called: title)
    defer { helper.letGo() }
    _ = try helper.work()

    // `ps` says the same about anybody's process, and this one may be started here.
    let facts = try #require(PsRunner.facts(ofUsers: [getuid()])[helper.pid])

    #expect(facts.executablePath?.hasSuffix("/aam-test-helper") == true)
    #expect(facts.residentBytes > 1 << 20)
  }

  /// Every tab of a terminal has a `login` that a person started and that runs as root.
  @Test func `a program that runs as somebody else than whoever started it is known as well`()
    throws
  {
    let top = Process()
    let output = Pipe()
    top.executableURL = URL(filePath: "/usr/bin/top")
    // It ends by itself after a second or two, or once nobody reads what it prints.
    top.arguments = ["-l", "2", "-s", "1"]
    top.standardOutput = output
    try top.run()

    let snapshot = SystemProcessSource(markerNames: []).snapshot()

    let record = try #require(snapshot.processes.first { $0.pid == top.processIdentifier })
    #expect(record.userID == 0)
    #expect(record.executablePath == "/usr/bin/top")
    #expect(record.residentBytes > 0)
  }
}
