import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// A Mac that has had many Sessions pays for the ones that run, and not for all it remembers.
struct SamplerMemoryCostTests {
  private static let marker = "CLAUDE_CODE_SESSION_ID"

  private let scratch: TemporaryDirectory
  private let home: OpenCodeHome

  init() throws {
    scratch = try TemporaryDirectory()
    home = try OpenCodeHome()
  }

  @Test func `twelve thousand remembered Sessions do not make a look take twice as long`()
    async throws
  {
    for number in 0..<10 {
      try home.add("ses_\(number)", in: "/work/live", busy: 0, idle: 5)
      // Nothing is left behind for certain while a Session has not told which one it is.
      try home.scratch.file(
        ".claude/sessions/\(1_000 + 10 * number).json",
        #"{"pid":\#(1_000 + 10 * number),"sessionId":"live-\#(number)","status":"idle"}"#)
    }
    // Ten of them have left something behind, so that both have the same to watch.
    let samplers = [
      try sampler(remembering: (0..<10).map { 999 * $0 }),
      try sampler(remembering: Array(0..<12_000)),
    ]

    // In turns, so that whatever slows the Mac down slows down both.
    var times: [[UInt64]] = [[], []]
    // The app still shows what the last look found while it takes the next one.
    var shown: [Sample?] = [nil, nil]
    for look in 0..<12 {
      for (which, sampler) in samplers.enumerated() {
        let (sample, time) = await sampler.timeLook()
        shown[which] = sample
        // The first look builds up what the others go by.
        if look > 1 { times[which].append(time) }
        await sampler.settle()
      }
    }

    // It is a look at which there is something to do for everybody.
    for sample in try shown.map({ try #require($0) }) {
      #expect(sample.observation.sessions.count == 20)
      #expect(sample.observation.engines.count == 1)
      #expect(!sample.groups.isEmpty)
    }
    for sampler in samplers { #expect(await sampler.cleanup.watching.count == 100) }
    let (few, many) = (Self.median(times[0]), Self.median(times[1]))
    #expect(many < 2 * few)
  }

  /// A Sampler with everything it has in the app. What it is told of the Mac is made up.
  private func sampler(remembering numbers: [Int]) throws -> Sampler {
    let store = try Store(url: scratch.url.appendingPathComponent("\(numbers.count).sqlite"))
    var memory = Memory.empty
    for number in numbers {
      let harness = [HarnessID.claudeCode, .codex, .openCode][number % 3]
      memory.sessions[SessionID(harness: harness, value: "past-\(number)")] = Memory.PastSession(
        project: Project(root: "/work/project-\(number)"), title: nil,
        markers: [Self.marker: ["past-\(number)"]], lastSeenAt: epoch, endedAt: epoch)
    }
    try store.save(memory, now: epoch)
    let source = BusyMac()
    let projects = DirectoryIsProject()
    return Sampler(
      source: source,
      observer: Observer(
        source: source,
        adapters: [
          OpenCodeAdapter(home: home.url, projects: projects, wokeAt: { nil }),
          ClaudeCodeAdapter(home: home.url, projects: projects),
          CodexAdapter(home: home.url, projects: projects, openFiles: DeclaredOpenFiles()),
        ],
        linkers: [SimulatorLinker(), WebContentLinker()], projects: projects,
        home: home.url.path),
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch.addingTimeInterval(3 * 3600))]),
      sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: []),
      signatures: DeclaredSignatures(), machineRights: DeclaredMachineRights(), store: store,
      settings: Sampler.Settings(
        cleanupRules: CleanupRules(enabled: [.leftovers, .idleDevServers])), ownUser: 501)
  }

  private static func median(_ times: [UInt64]) -> UInt64 { times.sorted()[times.count / 2] }
}

extension Sampler {
  /// Takes one look, and tells how long the processor worked on it.
  fileprivate func timeLook() -> (Sample, UInt64) {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    let sample = tick()
    return (sample, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
  }
}

/// A Mac with a thousand processes that is looked at every ten seconds: ten Sessions of Claude Code
/// and ten of OpenCode with ten processes each, a hundred processes that ten others left behind when
/// they ended three hours ago, a simulator in each of their Projects, and the system.
private final class BusyMac: SamplingSource, @unchecked Sendable {
  private let lock = NSLock()
  private var looks = 0

  func snapshot() -> Snapshot { snapshot(refreshingOtherUsers: true) }

  func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let look = lock.withLock {
      looks += 1
      return looks
    }
    let later = 3 * 3600 + Double(look) * 10
    return Snapshot(
      takenAt: epoch.addingTimeInterval(later), processes: Self.processes(at: look),
      awake: .seconds(later))
  }

  private static func processes(at look: Int) -> [ProcessRecord] {
    let simulator = "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd"
    var processes: [ProcessRecord] = [
      .make(900, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--service"])
    ]
    for number in Int32(0)..<10 {
      let (claude, openCode) = (1_000 + 10 * number, 2_000 + 10 * number)
      processes.append(
        .make(claude, path: "/opt/bin/claude", arguments: ["claude"], cwd: "/work/live"))
      processes.append(
        .make(
          openCode, path: "/opt/bin/opencode",
          arguments: ["opencode", "--session", "ses_\(number)"], cwd: "/work/live"))
      for root in [claude, openCode] {
        processes += (1..<10).map {
          .make(
            root + $0, parent: root + $0 / 4, path: "/opt/bin/node",
            arguments: ["node", "tool-\($0).mjs"], cwd: "/work/live",
            // Some of them work.
            cpu: .milliseconds(Int($0) * look), terminal: false)
        }
      }
      processes += (0..<10).map {
        .make(
          3_000 + 10 * number + $0, path: "/opt/bin/node", arguments: ["node", "left-\($0).mjs"],
          cwd: "/work/other", terminal: false,
          markers: ["CLAUDE_CODE_SESSION_ID": "past-\(999 * number)"])
      }
      processes.append(
        .make(
          4_000 + number, path: simulator, cwd: "/work/project-\(999 * number)/web/src",
          terminal: false))
    }
    processes += (0..<690).map {
      .make(5_000 + $0, path: "/usr/libexec/service-\($0)", cwd: "/", user: $0 % 2 == 0 ? 0 : 501)
    }
    return processes
  }
}
