import AAMCore
import Foundation
import Testing

private func id(_ number: Int) -> SessionID {
  SessionID(harness: .claudeCode, value: "past-\(number)")
}

/// Memory of so many Sessions that ended. Each worked in a Project of its own and marked its
/// processes.
private func memory(sessions count: Int) -> Memory {
  var memory = Memory.empty
  for number in 0..<count {
    memory.sessions[id(number)] = Memory.PastSession(
      project: Project(root: "/work/project-\(number)"), title: nil,
      markers: ["ID": ["past-\(number)"]], lastSeenAt: epoch, endedAt: epoch)
  }
  return memory
}

struct AttributionIndexTests {
  // MARK: The Project of a directory

  /// The index of memory that knows a Session in each of these Projects.
  private func index(of roots: String...) -> AttributionIndex {
    var memory = Memory.empty
    for (number, root) in roots.enumerated() {
      memory.sessions[id(number)] = Memory.PastSession(
        project: Project(root: root), title: nil, markers: [:], lastSeenAt: epoch, endedAt: epoch)
    }
    return AttributionIndex(memory: memory)
  }

  @Test(arguments: [
    ("/work/alpha", "/work/alpha"),
    ("/work/alpha/web/src", "/work/alpha"),
    ("/work/alpha/vendor", "/work/alpha"),
    ("/work/alpha/vendor/beta", "/work/alpha/vendor/beta"),
    ("/work/alpha/vendor/beta/src", "/work/alpha/vendor/beta"),
    ("/work/alpha/vendor/beta-two", "/work/alpha"),
  ])
  func `a directory belongs to the innermost Project around it`(directory: String, root: String) {
    let index = index(of: "/work/alpha", "/work/alpha/vendor/beta")

    #expect(index.project(containing: directory) == Project(root: root))
  }

  @Test(arguments: ["/work/alphabet", "/work/alpha-two/web", "/work/alph", "/work", "/other/alpha"])
  func `a directory that only starts like a Project does not belong to it`(directory: String) {
    #expect(index(of: "/work/alpha").project(containing: directory) == nil)
  }

  @Test(arguments: ["/Library/Service", "/Library", "/", "", "somewhere/else", "//"])
  func `the search ends at the root of the disk, though a Session worked there`(directory: String) {
    #expect(index(of: "/", "", "/work/alpha").project(containing: directory) == nil)
  }

  // MARK: The Session of a marker

  @Test func `a marker belongs to the Session that ended with it, not to one that gave it up`() {
    var memory = Memory.empty
    var (running, processes): ([Session], [ProcessRecord]) = ([], [])
    // The order in which Sessions are remembered is up to chance, so one marker proves nothing.
    for number in 0..<50 {
      let root = ProcessRecord.make(Int32(100 + number), path: "/opt/bin/claude")
      let session = Session.make("running-\(number)", root: root, project: "/work/alpha")
      let owners: [(SessionID, endedAt: Date?)] = [(session.id, nil), (id(number), epoch)]
      for (owner, endedAt) in owners {
        memory.sessions[owner] = Memory.PastSession(
          project: session.project, title: nil, markers: ["ID": ["\(number)"]], lastSeenAt: epoch,
          endedAt: endedAt)
      }
      running.append(session)
      processes += [root, .make(Int32(200 + number), markers: ["ID": "\(number)"])]
    }

    let inventory = Attributor().inventory(
      of: Snapshot(takenAt: epoch, processes: processes), sessions: running, memory: memory)

    #expect(inventory.projects.flatMap(\.loose).map(\.formerSession) == (0..<50).map(id))
  }

  // MARK: Cost

  @Test func `twelve thousand remembered Sessions do not make a look take twice as long`() {
    let source = busyMac()
    let observer = Observer(source: source, adapters: [Claude()])
    // Somebody has looked once, so the Sessions that run now are remembered as well.
    var memories = [Memory.empty, memory(sessions: 12_000)].map { memory in
      var memory = memory
      memory.absorb(observer.observe(remembering: memory))
      return memory
    }
    let indexes = memories.map(AttributionIndex.init)

    // In turns, so that whatever slows the Mac down slows down both.
    var times: [[UInt64]] = [[], []]
    var findings: [StaleFinding] = []
    for look in 0..<30 {
      let which = look % 2
      // The app still shows what the last look found while it takes the next one.
      let shown = memories[which]
      times[which].append(
        cpuTime {
          let reading = observer.observe(source.taken, remembering: shown, index: indexes[which])
          memories[which].absorb(reading)
          findings = StalenessRules(ownUser: 501).findings(
            in: reading, memory: memories[which],
            launch: LaunchState(readAt: source.taken.takenAt), now: source.taken.takenAt)
        })
      withExtendedLifetime(shown) {}
    }

    // A simulator is forgotten when the last Session of its Project ended long ago, so the rules
    // had to find that out for ten Projects.
    #expect(findings.count { $0.kind == .forgottenInducedLoad } == 10)
    let (few, many) = (median(times[0]), median(times[1]))
    #expect(many < 2 * few)
  }

  /// A Mac with a thousand processes: ten Sessions with twenty processes each, a hundred that ten
  /// others left behind when they ended three hours ago, a simulator in each of their Projects, and
  /// the system.
  private func busyMac() -> Still {
    let simulator = "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd"
    var processes: [ProcessRecord] = []
    for number in Int32(0)..<10 {
      let (root, former) = (1_000 + 20 * number, 1_000 * number)
      processes.append(.make(root, path: "/opt/bin/claude", cwd: "/work/live", terminal: true))
      processes += (1..<20).map { .make(root + $0, parent: root + $0 / 4, cwd: "/work/live") }
      processes += (0..<10).map {
        .make(2_000 + 10 * number + $0, cwd: "/work/other", markers: ["ID": "past-\(former)"])
      }
      processes.append(
        .make(3_000 + number, path: simulator, cwd: "/work/project-\(former)/web/src"))
    }
    processes += (0..<690).map { .make(4_000 + $0, cwd: "/Library/Services/service-\($0)") }
    return Still(
      taken: Snapshot(takenAt: epoch.addingTimeInterval(3 * 3600), processes: processes))
  }
}

/// Always the same snapshot.
private struct Still: ProcessSource {
  let taken: Snapshot

  func snapshot() -> Snapshot { taken }
}

/// Every process named `claude` is the root of a Session.
private struct Claude: HarnessAdapter {
  let harness = HarnessID.claudeCode
  let markerNames: Set<String> = ["ID"]

  func sessions(in snapshot: Snapshot) -> [Session] {
    snapshot.processes.filter { $0.name == "claude" }.map {
      Session.make(
        "s-\($0.pid)", root: $0, project: $0.workingDirectory ?? "/", markers: ["ID": ["\($0.pid)"]]
      )
    }
  }
}
