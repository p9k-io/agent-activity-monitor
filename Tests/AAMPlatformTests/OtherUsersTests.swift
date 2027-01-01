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
    let facts = try #require(PsRunner().facts(of: [helper.pid])?[helper.pid])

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

  /// It was there when the processes were listed, and has ended before `ps` looked.
  @Test func `one that is gone keeps nothing about the others from being known`() throws {
    let gone = Process()
    gone.executableURL = URL(filePath: "/usr/bin/true")
    try gone.run()
    gone.waitUntilExit()

    let facts = try #require(PsRunner().facts(of: [gone.processIdentifier, 1]))

    #expect(facts.keys.sorted() == [1])
    #expect(facts[1]?.executablePath == "/sbin/launchd")
  }

  // MARK: No answer

  /// The processes of this Mac, where `ps` is a script. It runs in the scratch directory, leaves a
  /// line in the file `starts` each time, and in the end knows only launchd.
  func source(_ script: String, limit: Duration = .seconds(4)) throws -> SystemProcessSource {
    let tool = try scratch.file(
      "ps",
      """
      #!/bin/sh
      cd "$(dirname "$0")"
      echo started >> starts
      \(script)
      echo '1 2048 1:40.00'
      """)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    return SystemProcessSource(markerNames: [], ps: PsRunner(tool: tool, limit: limit))
  }

  var starts: Int {
    let lines = try? String(contentsOf: scratch.url.appending(path: "starts"), encoding: .utf8)
    return lines?.split(separator: "\n").count ?? 0
  }

  @Test func `without an answer the last one holds, and the snapshot says so`() throws {
    let source = try source("[ ! -e broken ] || exit 1")

    let answered = source.snapshot()
    try scratch.file("broken", "")
    let failed = source.snapshot()
    let notAsked = source.snapshot(refreshingOtherUsers: false)

    #expect([answered, failed, notAsked].map(\.hasReadOtherUsers) == [true, false, false])
    for snapshot in [answered, failed, notAsked] {
      let launchd = try #require(snapshot.processes.first { $0.pid == 1 })
      #expect(launchd.executablePath == "/sbin/launchd")
      #expect(launchd.cpuTime == .seconds(100))
      #expect(launchd.residentBytes == 2 << 20)
    }
  }

  @Test func `one that hangs holds up a single snapshot, and no second one runs next to it`() throws
  {
    let hang = try scratch.file("hang", "")
    // If this test is interrupted it gives up after a few seconds.
    let source = try source(
      "for _ in $(seq 100); do [ ! -e hang ] || sleep 0.05; done", limit: .seconds(1))

    #expect(!source.snapshot().hasReadOtherUsers)
    #expect(eventually { starts == 1 })
    #expect(!source.snapshot().hasReadOtherUsers)
    #expect(starts == 1)

    try FileManager.default.removeItem(at: hang)
    #expect(eventually { source.snapshot().hasReadOtherUsers })
  }
}
