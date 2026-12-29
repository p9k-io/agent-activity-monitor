import AAMCore
import Darwin
import Foundation
import Testing

@testable import AAMPlatform

/// What a look costs on the Mac the tests run on, as busy as it is. The app takes one every few
/// seconds for as long as the Mac runs. CI has no such Mac, so somebody has to ask for this.
@Suite(
  .serialized,
  .enabled(if: ProcessInfo.processInfo.environment["AAM_MEASURE"] == "1", "needs a Mac in use"))
struct SamplerCostTests {
  /// The CPU time a look may take while no window is open, in milliseconds. With one it is only
  /// printed: then the app looks because a person wants to see something.
  private static let limit = 25.0
  private static let looks = 20
  /// Without a window the app looks every ten seconds.
  private static let gap: TimeInterval = 10
  private static let command = "AAM_MEASURE=1 swift test -c release --filter SamplerCostTests"

  private static var isOptimized: Bool {
    #if DEBUG
      false
    #else
      true
    #endif
  }

  /// What a look does depends on what the app has to do. These are the cases that differ.
  enum Situation: String, CaseIterable, CustomTestStringConvertible {
    case noRule = "no rule on and no window"
    case nothingToWatch = "both rules on and nothing to watch"
    case watching = "both rules on and something to watch"
    case window = "a window is open"

    var testDescription: String { rawValue }
    var rules: Set<CleanupRule> {
      [.nothingToWatch, .watching].contains(self) ? [.leftovers, .idleDevServers] : []
    }
    var detail: SampleDetail { self == .window ? [.profiles, .sockets] : [] }
  }

  private let scratch: TemporaryDirectory

  init() throws { scratch = try TemporaryDirectory() }

  @Test(arguments: Situation.allCases)
  func `without a window a look takes less than 25 ms of CPU time`(
    situation: Situation
  ) async throws {
    guard Self.isOptimized else {
      Issue.record(
        "Without optimization a look takes several times as long. Run \(Self.command) instead.")
      return
    }
    let store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
    try store.save(Self.memory(sessions: 12_000), now: Date())
    let watch = Stopwatch()
    let sampler = Sampler.timed(by: watch, gap: Self.gap, store: store)
    await sampler.update(Sampler.Settings(cleanupRules: CleanupRules(enabled: situation.rules)))
    let leftovers = situation == .watching ? try Leftovers(count: 3) : nil
    defer { leftovers?.end() }

    var costs: [LookCost] = []
    var asksOthers: [Bool] = []
    // The app still shows what the last look found while it takes the next one.
    var shown: Sample?
    for look in 0..<Self.looks {
      // In the app something happens on the main thread all the time, and AppKit goes by that.
      await MainActor.run { _ = RunLoop.main.run(mode: .default, before: Date()) }
      let (sample, cost) = await sampler.measureLook(situation.detail, by: watch)
      shown = sample
      costs.append(cost)
      asksOthers.append(look % 6 == 0)
      // What goes on beside the looks is not a part of them.
      await sampler.settle()
      try await Task.sleep(for: .milliseconds(500))
    }

    withExtendedLifetime(shown) {}

    let watched = Set(await sampler.cleanup.watching)
    #expect(watched.isSuperset(of: leftovers?.pids ?? []))
    // `ps` runs in a process of its own, and nobody asks it at the looks between.
    let median = LookCost.median(of: zip(costs, asksOthers).filter { !$1 }.map(\.0))
    print("\(situation.rawValue): \(median)")
    if situation != .window {
      #expect(median.milliseconds < Self.limit, "\(median) The limit is \(Self.limit) ms.")
    }
  }

  /// Memory of so many Sessions that ended an hour ago, each in a Project of its own.
  private static func memory(sessions count: Int) -> Memory {
    var memory = Memory.empty
    let ended = Date(timeIntervalSinceNow: -3600)
    let harnesses = [HarnessID.claudeCode, .codex, .openCode]
    for number in 0..<count {
      let id = SessionID(harness: harnesses[number % harnesses.count], value: "past-\(number)")
      memory.sessions[id] = Memory.PastSession(
        project: Project(root: "/work/project-\(number)"), title: nil,
        markers: [Leftovers.marker: ["past-\(number)"]], lastSeenAt: ended, endedAt: ended)
    }
    return memory
  }
}

/// Helpers that hang below launchd and carry the marker of a Session that has ended. That is what a
/// Cleanup rule watches.
private struct Leftovers {
  static let marker = "CLAUDE_CODE_SESSION_ID"

  private let running: [KernelProcess]

  var pids: [Int32] { running.map(\.pid) }

  /// The shell between them and the tests ends at once.
  init(count: Int) throws {
    running = try (0..<count).map { number in
      let shell = Process()
      let output = Pipe()
      shell.executableURL = URL(filePath: "/bin/sh")
      shell.arguments = [
        "-c", #""$0" sleep 60 </dev/null >/dev/null 2>&1 & echo $!"#, Helper.url.path,
      ]
      shell.environment = [Self.marker: "past-\(3 * number)"]
      shell.standardOutput = output
      try shell.run()
      let printed = String(
        decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      let pid = try #require(Int32(printed.trimmingCharacters(in: .whitespacesAndNewlines)))
      return try #require(KernelProcessTable.process(pid))
    }
  }

  func end() {
    for process in running
    where KernelProcessTable.process(process.pid)?.startedAt == process.startedAt {
      kill(process.pid, SIGKILL)
    }
  }
}

/// What a look cost.
private struct LookCost: CustomStringConvertible {
  var milliseconds: Double
  var instructions: Double
  var processes: Int
  /// In milliseconds. What is left over is the work of the Sampler itself.
  var parts: [String: Double]

  static func median(of costs: [LookCost]) -> LookCost {
    func median(_ figure: (LookCost) -> Double) -> Double {
      costs.map(figure).sorted()[costs.count / 2]
    }
    let parts = Set(costs.flatMap(\.parts.keys))
    return LookCost(
      milliseconds: median(\.milliseconds), instructions: median(\.instructions),
      processes: Int(median { Double($0.processes) }),
      parts: Dictionary(
        uniqueKeysWithValues: parts.map { part in (part, median { $0.parts[part] ?? 0 }) }))
  }

  var description: String {
    let rest = milliseconds - parts.values.reduce(0, +)
    let shares = (parts.sorted { $0.value > $1.value } + [("everything else", rest)])
      .map { String(format: "%@ %.1f", $0.0, $0.1) }.joined(separator: ", ")
    return String(
      format: "In the median a look at %d processes took %.1f ms and %.0f million instructions. "
        + "Of that, in ms: %@.", processes, milliseconds, instructions / 1e6, shares)
  }
}

extension Sampler {
  /// Takes one look, and tells what that cost the thread it was taken on. Nothing else of this
  /// process works meanwhile.
  fileprivate func measureLook(
    _ detail: SampleDetail, by watch: Stopwatch
  ) -> (sample: Sample, cost: LookCost) {
    _ = watch.take()
    let (instructions, start) = (
      Self.instructions(), clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    )
    let sample = tick(detail)
    let took = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    let cost = LookCost(
      milliseconds: Double(took) / 1e6, instructions: Double(Self.instructions() - instructions),
      processes: sample.observation.snapshot.processes.count,
      parts: watch.take().mapValues { Double($0) / 1e6 })
    return (sample, cost)
  }

  private static func instructions() -> UInt64 {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
      }
    }
    return info.ri_instructions
  }
}
