import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Small scripts stand in for `nettop` here, except in the last test.
struct NettopRunnerTests {
  private let scratch: TemporaryDirectory
  private let listeners = [ForeignListener(pid: 40, name: "tool", port: 3000, reach: .network)]

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.file(
      "output",
      """
      time,,interface,state,bytes_in,bytes_out,
      10:00:00.000001,tool.40,,,0,0,
      10:00:00.000002,tcp4 *:3000<->*:*,,Listen,,,
      10:00:00.000003,other.41,,,0,0,
      10:00:00.000004,tcp4 *:4000<->*:*,,Listen,,,

      """)
  }

  /// The sockets of a Mac where `nettop` is a script. It runs in the scratch directory and
  /// leaves a line in the file `starts` each time.
  private func sockets(_ script: String, limit: Duration = .seconds(4)) throws -> SystemSockets {
    let tool = try scratch.file(
      "nettop",
      """
      #!/bin/sh
      cd "$(dirname "$0")"
      echo started >> starts
      \(script)
      """)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    return SystemSockets(nettop: NettopRunner(tool: tool, limit: limit))
  }

  private var starts: Int {
    let lines = try? String(contentsOf: scratch.url.appending(path: "starts"), encoding: .utf8)
    return lines?.split(separator: "\n").count ?? 0
  }

  /// Tries again and again until it holds, or until it is plain that it never will.
  private func eventually(_ condition: () throws -> Bool) rethrows -> Bool {
    let deadline = ContinuousClock.now + .seconds(3)
    while ContinuousClock.now < deadline {
      if try condition() { return true }
      usleep(20_000)
    }
    return false
  }

  @Test func `what it prints is read, without the processes that are known already`() throws {
    // What it prints must not depend on the language of whoever runs it.
    let sockets = try sockets("[ \"$LC_ALL\" = C ] && cat output")

    #expect(sockets.foreignListeners(besides: [41]) == listeners)
  }

  @Test func `more than fits into a pipe is read to the end`() throws {
    let rows = (1...4000).map { "10:00:00.000003,tcp4 127.0.0.1:\($0)<->*:*,lo0,Listen,,,\n" }
    try scratch.file(
      "output", "time,,interface,state,,,\n10:00:00.000001,tool.40,,,0,0,\n" + rows.joined())

    let found = try sockets("cat output").foreignListeners(besides: [])

    #expect(found?.map(\.port) == Array(1...4000))
  }

  @Test func `when it fails there is no answer, whatever it has printed`() throws {
    try scratch.file("broken", "")
    let sockets = try sockets("cat output; [ ! -e broken ]")

    #expect(sockets.foreignListeners(besides: [41]) == nil)

    // That is no reason not to ask again.
    try FileManager.default.removeItem(at: scratch.url.appending(path: "broken"))
    #expect(sockets.foreignListeners(besides: [41]) == listeners)
  }

  @Test func `when it cannot be started there is no answer`() throws {
    let missing = scratch.url.appending(path: "nettop")
    let sockets = SystemSockets(nettop: NettopRunner(tool: missing))

    #expect(sockets.foreignListeners(besides: []) == nil)

    _ = try self.sockets("cat output")
    #expect(sockets.foreignListeners(besides: [41]) == listeners)
  }

  /// Hangs for as long as there is a file of that name. If these tests are interrupted nobody
  /// takes it away, so it gives up after a few seconds.
  private static let hanging = "for _ in $(seq 100); do [ ! -e hang ] || sleep 0.05; done"

  @Test(arguments: [
    "\(hanging); cat output",
    // This one says all it has to say, and stays.
    "cat output; exec >&-; \(hanging)",
  ])
  func `when it does not finish in time there is no answer, and no second one runs next to it`(
    script: String
  ) throws {
    let hang = try scratch.file("hang", "")
    let sockets = try sockets(script, limit: .seconds(1))

    #expect(sockets.foreignListeners(besides: []) == nil)
    #expect(eventually { starts == 1 })
    #expect(sockets.foreignListeners(besides: []) == nil)
    #expect(starts == 1)

    // Nobody ends it. Once it has done so by itself, there may be another one.
    try FileManager.default.removeItem(at: hang)
    #expect(eventually { sockets.foreignListeners(besides: [41]) == listeners })
  }

  @Test func `when its time is over nobody listens to it any more, and that ends it`() throws {
    let sockets = try sockets("while echo more; do :; done", limit: .milliseconds(300))

    #expect(sockets.foreignListeners(besides: []) == nil)

    // As long as it runs there is no second one.
    let isStartedAgain = eventually {
      _ = sockets.foreignListeners(besides: [])
      return starts > 1
    }
    #expect(isStartedAgain)
  }

  @Test func `the real one knows the ports of processes, whatever they are called`() throws {
    let odd = scratch.url.appending(path: "two\nlines,,<->")
    try FileManager.default.copyItem(at: Helper.url, to: odd)
    let server = try WorkingHelper("listen", "127.0.0.1")
    defer { server.letGo() }
    let oddServer = try WorkingHelper("listen", "127.0.0.1", from: odd)
    defer { oddServer.letGo() }
    let listeners = try [(server, Helper.url), (oddServer, odd)].map { server, program in
      ForeignListener(
        pid: server.pid, name: program.lastPathComponent,
        port: try #require(UInt16(try server.work()[0])), reach: .thisMac)
    }
    let limit = Duration.seconds(4)
    let sockets = SystemSockets(nettop: NettopRunner(limit: limit))

    let started = ContinuousClock.now
    let found = sockets.foreignListeners(besides: [])

    if let found {
      #expect(found.filter(listeners.contains).count == listeners.count)
    } else {
      // A Mac with a lot to do may not get there in time.
      #expect(!toolsMustAnswer && ContinuousClock.now - started >= limit)
    }
  }
}
