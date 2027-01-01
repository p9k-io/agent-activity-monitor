#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation

  // Who sorts what runs on the made-up Mac.

  /// Finds the made-up Sessions of one Harness, and its engines.
  nonisolated struct DemoHarness: HarnessAdapter {
    let harness: HarnessID
    let mac: DemoMac
    let markerNames: Set<String> = []

    func sessions(in snapshot: Snapshot) -> [Session] {
      let keys = Dictionary(uniqueKeysWithValues: snapshot.processes.map { ($0.pid, $0.key) })
      let states = mac.inside { $0.sessions }
      return mac.scene.sessions.filter { $0.id.harness == harness }.compactMap {
        session($0, state: states[$0.id], keys: keys, at: snapshot.takenAt)
      }
    }

    func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
      let keys = Dictionary(uniqueKeysWithValues: snapshot.processes.map { ($0.pid, $0.key) })
      let engines = mac.scene.engines.compactMap { engine in
        keys[engine.root].map {
          Engine(root: $0, harness: .openCode, comesBack: engine.comesBack)
        }
      }
      return HarnessReading(
        sessions: sessions(in: snapshot), engines: harness == .openCode ? engines : [],
        unknownMarkers: harness == .openCode ? mac.scene.unknownMarkers : [:])
    }

    /// - Parameter changed: What it does since a step of the scene.
    private func session(
      _ made: DemoSession, state changed: SessionState?, keys: [Int32: ProcessRecord.Key],
      at now: Date
    ) -> Session? {
      let state = changed ?? made.state
      let window = made.window.flatMap { keys[$0] }
      let engine = made.engine.flatMap { keys[$0] }
      let branches = engine == nil ? [] : made.branches.compactMap { keys[$0] }
      // Without its window a Session goes on for as long as an engine works for it.
      let goesOn =
        window != nil || made.window == nil || state == .working || !branches.isEmpty
      guard goesOn, let root = window ?? engine else { return nil }
      return Session(
        id: made.id, root: root, project: made.project, workingDirectory: made.project.root,
        title: made.title, state: state,
        lastActivityAt: state == .working
          ? now : made.idle.map { DemoHistory.now - ($0 * 3600).rounded() },
        resumeCommand: made.isKnown ? Self.command(opening: made.id) : nil, markers: made.markers,
        ownsRoot: window != nil, branches: branches, engines: [engine].compactMap(\.self),
        isOpenInApp: made.isOpenInApp, mayShow: made.mayShow)
    }

    static func command(opening session: SessionID) -> String {
      switch session.harness {
      case .codex: "codex resume \(session.value)"
      case .openCode: "opencode --session \(session.value)"
      default: "claude --resume \(session.value)"
      }
    }
  }

  nonisolated struct DemoLinker: InducedLoadLinker {
    let loads: [DemoLoad]

    func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
      let keys = Dictionary(uniqueKeysWithValues: snapshot.processes.map { ($0.pid, $0.key) })
      return loads.compactMap { load in
        let processes = load.processes.compactMap { keys[$0] }
        guard !processes.isEmpty else { return nil }
        return InducedLoad(
          id: load.id, kind: load.kind, title: load.title, program: load.program,
          processes: processes, holder: load.holder.flatMap { keys[$0] },
          stopCommand: load.stopCommand)
      }
    }

    func parents(in snapshot: Snapshot) -> [Int32: Int32] {
      let pids = Set(snapshot.processes.map(\.pid))
      return loads.reduce(into: [:]) { parents, load in
        guard let holder = load.holder, pids.contains(holder) else { return }
        for pid in load.processes where pids.contains(pid) { parents[pid] = holder }
      }
    }
  }

  /// Knows where in the made-up terminal each Session is.
  nonisolated struct DemoHost: HostAdapter {
    let sessions: [DemoSession]

    func refine(
      _ places: [SessionID: HostPlace], sessions _: [Session]
    ) -> [SessionID: HostPlace] {
      var refined = places
      for session in sessions {
        guard let place = places[session.id], let location = session.location else { continue }
        refined[session.id] = HostPlace(
          host: place.host, hostPID: place.hostPID, location: location, reference: [:])
      }
      return refined
    }

    func show(_ place: HostPlace) -> Bool { true }
  }

  /// Every folder next to each other in the made-up `work` is a Project.
  nonisolated struct DemoProjects: ProjectResolver {
    func project(for directory: String) -> Project {
      let parts = directory.split(separator: "/")
      guard parts.starts(with: ["Users", "demo", "work"]), parts.count > 3 else {
        return Project(root: directory)
      }
      return Project(root: "/" + parts.prefix(4).joined(separator: "/"))
    }
  }

  // MARK: All of it together

  /// The made-up Mac with a store and a Sampler of its own.
  nonisolated struct DemoParts: Sendable {
    let scene: DemoScene
    let mac: DemoMac
    /// Nil when it cannot be opened.
    let store: Store?
    let sampler: Sampler

    init(_ scene: DemoScene) {
      self.scene = scene
      let mac = DemoMac(scene)
      self.mac = mac
      store = scene.storeProblem == nil ? Self.store(with: scene) : nil
      sampler = Sampler(
        source: mac,
        observer: Observer(
          source: mac,
          adapters: [HarnessID.openCode, .claudeCode, .codex].map {
            DemoHarness(harness: $0, mac: mac)
          },
          linkers: [DemoLinker(loads: scene.loads)], hosts: [DemoHost(sessions: scene.sessions)],
          projects: DemoProjects(), home: DemoData.home),
        machine: mac, launchItems: mac, sockets: mac, stillness: mac, signatures: mac,
        machineRights: mac, store: store)
    }

    /// Has the Sampler look at the minutes before the demo begins.
    func begin() async { await mac.begin(with: sampler, store: store) }

    /// macOS clears the folder it is in by itself.
    private static func store(with scene: DemoScene) -> Store? {
      let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("aam-demo-\(UUID().uuidString)/aam.sqlite")
      let store = try? Store(url: url, upgrading: true)
      do {
        if let store { try scene.write(to: store) }
      } catch {
        DemoTerminal.say("The demo could not write down what it is about: \(error)")
      }
      return store
    }
  }

  /// Where the demo says what goes on in it.
  nonisolated enum DemoTerminal {
    /// Everything that is printed into a file waits until there is enough of it, and whoever takes
    /// the pictures reads along.
    static func say(_ text: String) {
      print(text)
      fflush(nil)
    }
  }
#endif
