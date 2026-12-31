/// Identity checks made only when opening application totals.
public struct WebKitEvidence: Sendable {
  public var bundles: [ProcessRecord.Key: String]
  public var storage: [ProcessRecord.Key: String]

  public init(
    bundles: [ProcessRecord.Key: String] = [:], storage: [ProcessRecord.Key: String] = [:]
  ) {
    self.bundles = bundles
    self.storage = storage
  }
}

/// Read-only accounting for one look. These rows have no Group ID or Cleanup subject.
public struct ApplicationTotals: Sendable {
  public struct Member: Identifiable, Sendable {
    public let id: ProcessRecord.Key
    public let name: String
    public let evidence: String
    fileprivate let measurement: Usage.Measurement?
    fileprivate let hasDisk: Bool
    public var cpuText: String {
      guard let measurement, measurement.hasCPU else { return "Unavailable" }
      return Format.cpu(measurement.rates.cpuPercent)
    }
    public var diskText: String {
      guard hasDisk, let measurement, measurement.hasDisk else { return "Unavailable" }
      return Format.rate(measurement.rates.diskPerSecond)
    }
    public let memoryBytes: UInt64
  }

  public struct Application: Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
      public let path: String
      public let user: UInt32
    }
    public let id: ID
    public let name: String
    public fileprivate(set) var members: [Member] = []
    public fileprivate(set) var usage = ProcessUsage()
    public fileprivate(set) var memoryBytes: UInt64 = 0
    private var measuredCPU = 0
    private var measuredDisk = 0

    public var cpuText: String {
      if measuredCPU == 0 { return "Unavailable" }
      return measuredCPU == members.count ? Format.cpu(usage.cpuPercent) : "Incomplete"
    }

    public var diskText: String {
      if measuredDisk == 0 { return "Unavailable" }
      return measuredDisk == members.count ? Format.rate(usage.diskPerSecond) : "Incomplete"
    }

    fileprivate init(id: ID, name: String) {
      self.id = id
      self.name = name
    }

    fileprivate mutating func add(_ member: Member) {
      members.append(member)
      memoryBytes += member.memoryBytes
      if let measurement = member.measurement {
        if measurement.hasCPU { measuredCPU += 1 }
        if member.hasDisk && measurement.hasDisk { measuredDisk += 1 }
        usage.add(measurement.rates)
      }
    }
  }

  public let applications: [Application]
  public let separate: [Member]

  public init(
    profiles: [ProcessProfile], inducedLoad: [InducedLoad],
    catalog: ProgramCatalog = .standard, usage: Usage = Usage([:]),
    webKit: WebKitEvidence = WebKitEvidence()
  ) {
    var links: [ProcessRecord.Key: [InducedLoad]] = [:]
    for load in inducedLoad {
      for key in load.processes { links[key, default: []].append(load) }
    }
    var installed: [ProcessRecord.Key: Application.ID] = [:]
    let byPID = Dictionary(
      profiles.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
    var candidates: [String: Set<Application.ID>] = [:]
    let tree = ProcessTree(profiles.map(\.process))
    var bundled: [ProcessRecord.Key: Application.ID] = [:]
    var primary: Set<ProcessRecord.Key> = []
    var identified: [String: Set<Application.ID>] = [:]
    let holders = Set(inducedLoad.compactMap(\.holder))
    for profile in profiles {
      guard links[profile.id] == nil, case .application(let name) = profile.belonging,
        let path = catalog.application(of: profile.process),
        catalog.name(ofApplication: path) == name,
        !Self.shared.contains(profile.kind),
        profile.process.isInDock || profile.ports.isEmpty
      else { continue }
      let id = Application.ID(path: path, user: profile.process.userID)
      bundled[profile.id] = id
      // launchd also starts background services directly from Contents/MacOS. A file in
      // that directory alone cannot identify the primary process.
      let main =
        profile.process.isInDock || profile.process.name == name
        || webKit.bundles[profile.id] != nil
        || (holders.contains(profile.id) && profile.peers?.isEmpty == true)
      if main
        && SystemPlaces.application(startedAs: profile.process, in: tree, catalog: catalog) == path
      {
        primary.insert(profile.id)
        candidates[name, default: []].insert(id)
        if let identifier = webKit.bundles[profile.id] {
          identified[identifier, default: []].insert(id)
        }
      }
    }
    for profile in profiles {
      guard let app = bundled[profile.id] else { continue }
      if !primary.contains(profile.id) {
        guard let peers = profile.peers, peers.unknown == 0, peers.outsideThisMac == 0,
          peers.pids.allSatisfy({ pid in byPID[pid].flatMap { bundled[$0.id] } == app })
        else { continue }
        let parent = byPID[profile.process.parentPID]
        let privateParent =
          parent.map {
            bundled[$0.id] == app && $0.id.startedAt <= profile.id.startedAt
          } ?? false
        let privateClient = peers.pids.contains { pid in
          byPID[pid].map { primary.contains($0.id) } == true
        }
        guard privateParent || privateClient else { continue }
      }
      installed[profile.id] = app
    }

    func match(_ profile: ProcessProfile) -> (Application.ID, String)? {
      if let app = installed[profile.id] { return (app, "Application files") }
      guard case .application(let name) = profile.belonging else { return nil }
      guard let loads = links[profile.id] else {
        // A terminal, an independent service or an interpreter shared with another client can
        // have the very same parent. Only take a private child of a known application process.
        guard !profile.process.hasTerminal, !profile.process.isListedAsApplication,
          profile.launchItem == nil, profile.ports.isEmpty, !Self.shared.contains(profile.kind),
          catalog.application(of: profile.process) == nil,
          let parent = byPID[profile.process.parentPID],
          parent.id.startedAt <= profile.id.startedAt,
          let app = installed[parent.id], app.user == profile.process.userID,
          candidates[name]?.contains(app) == true, let peers = profile.peers, peers.unknown == 0,
          peers.outsideThisMac == 0,
          peers.pids.allSatisfy({ pid in byPID[pid].flatMap { installed[$0.id] } == app })
        else { return nil }
        return (app, "Started by PID \(parent.id.pid)")
      }
      guard loads.count == 1, let load = loads.first,
        load.program.name == name
      else { return nil }
      switch load.kind {
      case .webContent(let identifier):
        guard !identifier.isEmpty, webKit.storage[profile.id] == identifier,
          let paths = identified[identifier], paths.count == 1, let app = paths.first,
          candidates[name]?.contains(app) == true,
          app.user == profile.process.userID
        else { return nil }
        return (app, "WebKit storage · \(identifier)")
      case .virtualMachine(let tool):
        guard tool == name, let holder = load.holder, let app = installed[holder],
          app.user == profile.process.userID, candidates[name]?.contains(app) == true,
          profile.commands.isEmpty
        else { return nil }
        return (app, "Virtual machine held by PID \(holder.pid)")
      case .simulator: return nil
      }
    }

    var totals: [Application.ID: Application] = [:]
    var others: [Member] = []
    var seen: Set<ProcessRecord.Key> = []
    for profile in profiles where seen.insert(profile.id).inserted {
      let chosen = match(profile)
      let member = Member(
        id: profile.id, name: profile.program.label,
        evidence: chosen?.1 ?? "Separate", measurement: usage.measured(profile.id),
        hasDisk: profile.process.disk != nil,
        memoryBytes: profile.process.memoryBytes)
      guard let (app, _) = chosen else {
        others.append(member)
        continue
      }
      if totals[app] == nil {
        totals[app] = Application(id: app, name: catalog.name(ofApplication: app.path))
      }
      totals[app]?.add(member)
    }
    applications = totals.values.sorted {
      if $0.memoryBytes != $1.memoryBytes { return $0.memoryBytes > $1.memoryBytes }
      return ($0.id.path, $0.id.user) < ($1.id.path, $1.id.user)
    }
    separate = others
  }

  private static let shared: Set<ProcessKind> = [
    .database, .buildServer, .devServer, .languageServer, .mcpServer, .container, .harness,
  ]
}
