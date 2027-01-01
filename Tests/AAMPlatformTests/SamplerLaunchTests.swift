import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct SamplerLaunchTests {
  /// What the Sampler knows after each of these answers.
  func known(after answers: [LaunchState?]) async -> [LaunchState?] {
    let source = ScriptedSource([.of()])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      launchItems: ScriptedLaunchItems(answers), store: nil)
    var known = [await sampler.launch]
    for _ in answers {
      await sampler.readLaunchItems()
      known.append(await sampler.launch)
    }
    return known
  }

  @Test func `when launchd gives no answer the last one stays`() async {
    let first = LaunchState(readAt: epoch, person: .init(labelByPID: [501: "com.example.sync"]))
    let later = LaunchState(readAt: epoch.addingTimeInterval(60))

    #expect(
      await known(after: [first, nil, nil, later, nil]) == [nil, first, first, first, later, later])
  }

  @Test func `as long as launchd has given none nothing is known`() async {
    #expect(await known(after: [nil, nil]) == [nil, nil, nil])
  }

  // MARK: From the files to the Verdict

  static let hour: TimeInterval = 3600

  /// The Verdict on a server in a Project after three hours in which nobody has used it, while a
  /// Session there rests.
  ///
  /// - Parameters:
  ///   - labels: What launchd runs for the whole Mac.
  ///   - files: The property lists of this Mac, by their folders.
  func verdict(running labels: [Int32: String], files: [String: String]) async throws -> Verdict? {
    let disk = try TemporaryDirectory()
    for (folder, more) in files {
      try disk.file(
        folder + "/api.plist",
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Label</key><string>com.example.api</string>
        <key>ProgramArguments</key><array><string>/bin/zsh</string><string>-lc</string>
        <string>cd /work/alpha; node scripts/dev.mjs</string></array>\(more)</dict></plist>
        """)
    }
    let launchItems = LaunchdItems(
      root: disk.url, home: disk.url.appending(path: "Users/me"), user: "me",
      tool: ToolRunner(
        URL(fileURLWithPath: "/usr/bin/printf"),
        arguments: ["PID\\tStatus\\tLabel\\n-\\t0\\tcom.example.other\\n"]),
      systemJobs: { LaunchState.Domain(labelByPID: labels) })
    // launchd is asked right now, so this has to be about the last hours.
    let start = Date.now.addingTimeInterval(-4 * Self.hour)
    let before = start.timeIntervalSince(epoch) - Self.hour
    let processes = [
      ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: before),
      .make(
        200, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], startedAfter: before,
        terminal: false),
    ]
    let source = ScriptedSource(
      stride(from: 0, through: 3 * Self.hour, by: 300).map {
        Snapshot(
          takenAt: start.addingTimeInterval($0), processes: processes, awake: .seconds($0))
      })
    let sampler = Sampler(
      source: source,
      observer: Observer(
        source: source,
        adapters: [ClaudeLike(lastActivityAt: start.addingTimeInterval(-5 * Self.hour))],
        projects: DirectoryAsProject()),
      launchItems: launchItems, sockets: DeclaredSockets(),
      stillness: DeclaredStillness(keepAwake: []), machineRights: DeclaredMachineRights(),
      store: nil, ownUser: 501)
    for _ in 0..<36 { _ = await sampler.tick() }
    await sampler.settle()
    return await sampler.tick([.profiles, .sockets]).profiles.last?.verdict
  }

  @Test func `a daemon of a person is not offered, and nobody hides behind its label`() async throws
  {
    let daemon = ["Library/LaunchDaemons": "<key>UserName</key><string>me</string>"]
    let agent = ["Users/me/Library/LaunchAgents": "<key>RunAtLoad</key><true/>"]

    let resting = try await verdict(running: [:], files: daemon)
    #expect(resting?.kind == .canGo)

    let running = try await verdict(
      running: [200: "com.example.api"], files: daemon.merging(agent) { $1 })
    #expect(running?.kind == .yourCall)
    #expect(
      running?.reason
        == "It belongs to a background item, which may start it again: com.example.api.")
    #expect(running?.command?.hasPrefix("sudo launchctl bootout system/") == true)
  }
}
