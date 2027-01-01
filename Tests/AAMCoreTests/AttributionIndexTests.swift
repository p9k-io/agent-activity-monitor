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

  /// Nobody can tell whose it is. Whoever has looked for hours must not say something else than
  /// whoever has just begun.
  @Test func `a marker that several live Sessions have claimed always goes to the same one`() {
    let roots = (100..<110).map { ProcessRecord.make($0, path: "/opt/bin/claude") }
    let tagged = ProcessRecord.make(200, cwd: "/elsewhere", markers: ["ID": "shared"])
    let source = Still(taken: Snapshot(takenAt: epoch, processes: roots + [tagged]))
    let observer = Observer(source: source, adapters: [Claude()])
    var memory = Memory.empty
    var kept = AttributionIndex(memory: memory)
    var random = FixedRandom(seed: 1)
    for root in roots.shuffled(using: &random) {
      let session = SessionID(harness: .claudeCode, value: "s-\(root.pid)")
      memory.sessions[session] = Memory.PastSession(
        project: Project(root: "/work/alpha"), title: nil, markers: ["ID": ["shared"]],
        lastSeenAt: epoch, endedAt: nil)
      kept.follow(memory)
    }

    let owners = [kept, AttributionIndex(memory: memory)].map { index in
      observer.observe(source.taken, remembering: memory, index: index).inventory.projects
        .flatMap(\.sessions).first { $0.processes.contains { $0.process.pid == 200 } }?
        .session.id.value
    }

    #expect(owners == ["s-109", "s-109"])
  }

  // MARK: Following memory

  /// Whoever looks again and again keeps an index and has it follow what the looks find.
  @Test(arguments: 0..<20)
  func `an index that follows memory answers like one that is built from it`(seed: UInt64) {
    var random = FixedRandom(seed: seed)
    var memory = Memory.empty
    var kept = AttributionIndex(memory: memory)
    let values = (0..<12).map { "value-\($0)" }
    let roots = ["/work/alpha", "/work/alpha/web", "/work/beta", "/work"]
    func markers() -> [String: Set<String>] {
      Dictionary(
        uniqueKeysWithValues: ["ID", "MORE"].filter { _ in Bool.random(using: &random) }.map {
          ($0, Set(values.filter { _ in Int.random(in: 0..<4, using: &random) == 0 }))
        })
    }

    for _ in 0..<40 {
      for _ in 0..<Int.random(in: 0..<6, using: &random) {
        let session = id(.random(in: 0..<10, using: &random))
        switch Int.random(in: 0..<5, using: &random) {
        case 0: memory.sessions[session] = nil
        case 1: memory.sessions[session]?.markers = markers()
        case 2:
          memory.sessions[session]?.project = Project(root: roots.randomElement(using: &random)!)
        case 3: memory.sessions[session]?.endedAt = epoch
        default:
          memory.sessions[session] = Memory.PastSession(
            project: Project(root: roots.randomElement(using: &random)!), title: nil,
            markers: markers(), lastSeenAt: epoch, endedAt: nil)
        }
      }
      kept.follow(memory)

      let new = AttributionIndex(memory: memory)
      #expect(kept.revision == new.revision)
      for value in values {
        let claimants = memory.sessions.byID.filter { _, session in
          session.markers.values.contains { $0.contains(value) }
        }
        #expect(kept.sessions(claiming: value) == Set(claimants.keys))
        #expect(new.sessions(claiming: value) == Set(claimants.keys))
      }
      for directory in roots + ["/work/alpha/web/src", "/work/gamma", "/other"] {
        #expect(kept.project(containing: directory) == new.project(containing: directory))
      }
    }
  }

  /// Two that began as one and went different ways do not know of each other's changes.
  @Test func `an index can be made to follow any memory`() {
    let common = memory(sessions: 3)
    var (one, other) = (common, common)
    one.sessions[id(0)] = nil
    other.sessions[id(1)] = nil
    var index = AttributionIndex(memory: common)

    index.follow(one)
    index.follow(other)

    #expect(index.sessions(claiming: "past-0") == [id(0)])
    #expect(index.sessions(claiming: "past-1") == [])
    #expect(index.project(containing: "/work/project-1") == nil)
    // More has changed than anybody keeps in mind.
    index.follow(memory(sessions: 5_000))
    #expect(index.sessions(claiming: "past-4999") == [id(4_999)])
    index.follow(.empty)
    #expect(index.sessions(claiming: "past-4999") == [])
  }

  @Test func `the Sessions that have claimed a value are found under whatever name they had it`() {
    var memory = memory(sessions: 3)
    memory.sessions[id(1)]?.markers = ["OTHER": ["past-0"], "ID": ["past-1"]]
    let index = AttributionIndex(memory: memory)

    #expect(index.sessions(claiming: "past-0") == [id(0), id(1)])
    #expect(index.sessions(claiming: "never") == [])
  }

  // MARK: Cost

  /// A Session that begins or claims another marker is an everyday thing while agents work.
  @Test func `an index follows one Session in a fraction of the time it takes to build`() {
    var memory = memory(sessions: 12_000)
    var index = AttributionIndex(memory: memory)
    var (following, building): ([UInt64], [UInt64]) = ([], [])
    for look in 0..<9 {
      memory.sessions[id(look)]?.markers = ["ID": ["past-\(look)", "agent-\(look)"]]
      following.append(cpuTime { index.follow(memory) })
      building.append(cpuTime { withExtendedLifetime(AttributionIndex(memory: memory)) {} })
    }

    #expect(index.sessions(claiming: "agent-8") == [id(8)])
    #expect(ratio(of: building, to: following) > 20)
  }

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
    #expect(ratio(of: times[1], to: times[0]) < 2)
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
