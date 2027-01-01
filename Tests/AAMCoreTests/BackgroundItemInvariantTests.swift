import AAMCore
import Foundation
import Testing

/// What a Session has started below a background item may be found. What nobody but launchd has
/// started never is, however long the way down to it.
///
/// A thousand made-up chains are searched for one where that does not hold. They are the same in
/// every run, and who has started what is told by who has made them, not by the code that is tested.
struct BackgroundItemInvariantTests {
  typealias Scene = VerdictScene

  /// launchd runs the first process, and each has started the next one.
  struct Chain {
    /// Who it is that launchd runs the first one for, and whether it says so.
    enum Domain: CaseIterable { case person, wholeMac, wholeMacUnsaid }

    private static let programs: [(path: String, arguments: [String])] = [
      ("/bin/zsh", ["zsh", "run.sh"]), ("/opt/bin/hivemind", ["hivemind", "Procfile"]),
      ("/opt/bin/node", ["node", "scripts/dev.mjs"]), ("/opt/bin/node", ["node", "/opt/bin/vite"]),
      ("/opt/bin/node", ["node", "jobs/import.mjs"]),
      ("/opt/bin/adb", ["adb", "fork-server", "server"]), ("/opt/bin/claude", []),
    ]

    let domain: Domain
    private(set) var processes: [ProcessRecord] = []
    private(set) var windows: [Session] = []
    /// What a Session has started, and its window.
    private(set) var ofSessions: Set<Int32> = []
    /// What was seen in a Session that has ended since.
    private(set) var remembered: Set<ProcessRecord.Key> = []

    init(seed: UInt64) {
      var random = FixedRandom(seed: seed)
      domain = Domain.allCases.randomElement(using: &random)!
      // sudo is how a daemon of root gets to work under the account of a person.
      let isOfRoot = domain != .person && random.hits(30)
      let last = 200 + Int32.random(in: 0...5, using: &random)
      for pid in 200...last {
        let isFirst = pid == 200
        let program = Self.programs.randomElement(using: &random)!
        let isWindow = program.path == "/opt/bin/claude" && random.hits(70)
        // launchd gives nothing the marker of a Session. Whatever has one was started by that
        // Session, and so was all below it, although not all of it shows the marker.
        let isLeftBehind = !isFirst && random.hits(12)
        if isWindow || isLeftBehind || ofSessions.contains(pid - 1) { ofSessions.insert(pid) }
        let isMarked = isLeftBehind && random.hits(70)
        let process = ProcessRecord.make(
          pid, parent: isFirst ? 1 : pid - 1,
          path: isFirst && isOfRoot ? "/usr/bin/sudo" : program.path,
          arguments: program.arguments, cwd: random.hits(90) ? Scene.storefront : "/work/elsewhere",
          user: isFirst && isOfRoot ? 0 : 501,
          // Some give what they start a terminal of its own, others start it without any.
          terminal: !isFirst && random.hits(35), markers: isMarked ? Scene.markerOfGone : [:])
        processes.append(process)
        if isLeftBehind && !isMarked { remembered.insert(process.key) }
        if isWindow {
          windows.append(
            .make(
              "\(pid)", root: process, project: Scene.storefront,
              state: random.hits(70) ? .idle : .working,
              lastActivity: Scene.ago(hours: random.hits(50) ? 5 : 30)))
        }
      }
    }

    /// A Mac on which nothing has worked for hours, with a Session in the same Project.
    var scene: Scene {
      Scene.session(.idle, active: 5).with { scene in
        scene.processes += processes
        scene.sessions += windows
        scene.remember("gone", endedAt: Scene.ago(hours: 5))
        for key in remembered {
          scene.memory.lineage[key] = Memory.Lineage(
            session: Scene.gone, project: Project(root: Scene.storefront))
        }
        let labels = LaunchState.Domain(labelByPID: [200: "com.example.web"])
        scene.launch =
          switch domain {
          case .person: LaunchState(readAt: Scene.now, person: labels)
          case .wholeMac: LaunchState(readAt: Scene.now, system: labels)
          case .wholeMacUnsaid:
            LaunchState(readAt: Scene.now, system: nil, hasDaemonOfPerson: true)
          }
      }
    }

    /// Whether something hangs below a terminal and has none itself, and nobody but launchd is
    /// known to have started it.
    var reachesBehindTerminal: Bool {
      processes.indices.dropFirst(2).contains { index in
        !ofSessions.contains(processes[index].pid) && !processes[index].hasTerminal
          && processes[1..<index].contains(where: \.hasTerminal)
      }
    }
  }

  @Test func `what nobody but launchd has started is never found`() {
    var faults: [String] = []
    var found = 0
    var behindTerminals = 0
    for seed in UInt64(0)..<1000 {
      let chain = Chain(seed: seed)
      let stale = Set(chain.scene.findings.flatMap(\.processes).map(\.pid))
        .intersection(chain.processes.map(\.pid))
      for pid in stale.subtracting(chain.ofSessions).sorted() {
        faults.append("seed \(seed), \(chain.domain): \(pid) was started by nobody but launchd")
      }
      if !stale.isEmpty { found += 1 }
      if chain.reachesBehindTerminal { behindTerminals += 1 }
    }

    #expect(faults.isEmpty, "\(faults.count): \(faults.prefix(5).joined(separator: "\n"))")
    // It has met what the rule is about.
    #expect(found > 100)
    #expect(behindTerminals > 100)
  }
}
