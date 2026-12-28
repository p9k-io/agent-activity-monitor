import Foundation

/// A Culprit with the time since which it has been one without a break.
public struct TrackedCulprit: Sendable, Equatable, Identifiable {
  public let culprit: LoadGroup
  public let hotSince: Date

  public init(culprit: LoadGroup, hotSince: Date) {
    self.culprit = culprit
    self.hotSince = hotSince
  }

  public var id: String { culprit.id }
}

/// Remembers since when each Culprit has been one, from one look to the next.
public struct CulpritTracker: Sendable {
  private var since: [String: Date] = [:]

  public init() {}

  public mutating func track(_ culprits: [LoadGroup], at now: Date) -> [TrackedCulprit] {
    var current: [String: Date] = [:]
    let tracked = culprits.map { culprit in
      let hotSince = since[culprit.id] ?? now
      current[culprit.id] = hotSince
      return TrackedCulprit(culprit: culprit, hotSince: hotSince)
    }
    // A Culprit that is gone starts over when it comes back.
    since = current
    return tracked
  }
}

/// Sorts everything that runs into the things a person knows, and finds the Culprits among them.
public struct CulpritRanker: Sendable {
  /// CPU use, in percent of one core, from which something counts as a Culprit.
  public var threshold: Double

  public init(threshold: Double = 25) {
    self.threshold = threshold
  }

  // MARK: Groups

  /// Every process in the group it is part of. The groups come in no particular order, because
  /// there are hundreds of them and mostly nobody is looking: see `sorted(by:)`.
  ///
  /// Outside the Sessions a program is one group in each Project, because a person wants to end
  /// the dev server of one Project and not of all.
  ///
  /// - Parameters:
  ///   - memory: What is known about the growth of processes.
  ///   - catalog: Knows what programs are called.
  public func groups(
    in inventory: Inventory, usage: Usage, inducedLoad: [InducedLoad] = [],
    memory: Memory = .empty, catalog: ProgramCatalog = .standard
  ) -> [LoadGroup] {
    let names = ProcessNames(inducedLoad: inducedLoad, catalog: catalog)
    let counter = Counter(usage: usage, memory: memory, names: names)
    var groups: [LoadGroup] = []
    for project in inventory.projects {
      for group in project.sessions {
        groups.append(
          counter.total(of: group.processes.lazy.map(\.process)).group(
            id: "session:\(group.session.id)", title: group.session.displayTitle,
            kind: .session(group.session.id), project: project.project,
            isWindowless: !group.session.ownsRoot))
      }
      groups += counter.groups(of: project.loose.lazy.map(\.process), in: project.project)
    }
    for group in inventory.engines {
      let root = group.engine.root
      groups.append(
        counter.total(of: group.processes.lazy.map(\.process)).group(
          id: "engine:\(root.pid):\(root.startedAt.timeIntervalSince1970)",
          title: group.engine.title, kind: .engine(group.engine.harness), project: nil))
    }
    return groups + counter.groups(of: inventory.unattributed, in: nil)
  }

  /// The Culprits, from the heaviest. The parameters are those of `groups`.
  public func culprits(
    in inventory: Inventory, usage: Usage, inducedLoad: [InducedLoad] = [],
    memory: Memory = .empty, catalog: ProgramCatalog = .standard
  ) -> [LoadGroup] {
    culprits(
      among: groups(
        in: inventory, usage: usage, inducedLoad: inducedLoad, memory: memory, catalog: catalog))
  }

  /// The groups that use enough CPU to be Culprits, from the heaviest.
  public func culprits(among groups: [LoadGroup]) -> [LoadGroup] {
    groups.filter { $0.cpuPercent >= threshold }.sorted(by: .cpu)
  }

  // MARK: Programs

  /// What each program takes on the whole Mac, in no particular order.
  ///
  /// Unlike a group it leaves out whom a process belongs to, because this is about what the Mac is
  /// busy with, be it in ten Sessions at once.
  public func programs(
    in inventory: Inventory, usage: Usage, inducedLoad: [InducedLoad] = [],
    catalog: ProgramCatalog = .standard
  ) -> [ProgramShare] {
    let names = ProcessNames(inducedLoad: inducedLoad, catalog: catalog)
    let attributed =
      inventory.projects.flatMap { $0.sessions.flatMap(\.processes) + $0.loose }
      + inventory.engines.flatMap(\.processes)
    var shares: [String: Share] = [:]
    for process in attributed.map(\.process) + inventory.unattributed {
      let program = names.program(countedFor: process)
      shares[program.name, default: Share(recordedName: program.recordedName)]
        .add(process, usage[process.key], as: program)
    }
    return shares.map { name, share in
      ProgramShare(
        program: Program(name: name, recordedName: share.recordedName), usage: share.usage,
        memoryBytes: share.memoryBytes)
    }
  }
}

/// What the processes of one program take together.
private struct Share {
  var recordedName: String
  var usage = ProcessUsage()
  var memoryBytes: UInt64 = 0

  mutating func add(_ process: ProcessRecord, _ used: ProcessUsage, as program: Program) {
    // Scripts of one name may run in different interpreters. Whatever order they come in, the
    // same one of them gives the name that is stored.
    recordedName = min(recordedName, program.recordedName)
    usage.add(used)
    memoryBytes += process.memoryBytes
  }
}

/// What processes are called, with those the system runs for an application.
private struct ProcessNames {
  private let loadOf: [ProcessRecord.Key: InducedLoad]
  let catalog: ProgramCatalog

  init(inducedLoad: [InducedLoad], catalog: ProgramCatalog) {
    loadOf = Dictionary(
      inducedLoad.flatMap { load in load.processes.map { ($0, load) } },
      uniquingKeysWith: { first, _ in first })
    self.catalog = catalog
  }

  func load(of process: ProcessRecord) -> InducedLoad? { loadOf[process.key] }

  /// The program that has to answer for a process.
  func program(countedFor process: ProcessRecord) -> Program {
    load(of: process)?.program ?? catalog.program(of: process)
  }

  /// What the process itself is called. A virtual machine or a page has no name a person knows
  /// but that of its application. Inside a simulator every process has its own.
  func program(of process: ProcessRecord) -> Program {
    if let load = load(of: process) {
      if case .simulator = load.kind { return catalog.program(of: process) }
      return load.program
    }
    return catalog.program(of: process)
  }
}

/// Adds up what processes use and hold.
private struct Counter {
  let usage: Usage
  let memory: Memory
  let names: ProcessNames

  /// What some processes take together.
  struct Total {
    var usage = ProcessUsage()
    var memoryBytes: UInt64 = 0
    var processes: [ProcessRecord.Key] = []
    var growth: LoadGroup.Growth?
    /// Whether one of them is part of an application. Known only for what is grouped by program.
    var isApplication = false

    func group(
      id: String, title: String, kind: LoadGroup.Kind, project: Project?,
      isWindowless: Bool = false
    ) -> LoadGroup {
      LoadGroup(
        id: id, title: title, kind: kind, project: project, cpuPercent: usage.cpuPercent,
        memoryBytes: memoryBytes, readPerSecond: usage.readPerSecond,
        writtenPerSecond: usage.writtenPerSecond, processes: processes, growth: growth,
        isWindowless: isWindowless)
    }
  }

  func total(of processes: some Sequence<ProcessRecord>) -> Total {
    var total = Total()
    for process in processes { add(process, to: &total) }
    return total
  }

  /// Processes outside every Session: one group for each load the system runs for somebody, and
  /// one for each other program.
  func groups(of processes: some Sequence<ProcessRecord>, in project: Project?) -> [LoadGroup] {
    var loads: [String: (load: InducedLoad, total: Total)] = [:]
    var programs: [String: Total] = [:]
    for process in processes {
      if let load = names.load(of: process) {
        add(process, to: &loads[load.id, default: (load, Total())].total)
      } else {
        let name = names.catalog.program(of: process).name
        addProgram(process, to: &programs[name, default: Total()])
      }
    }
    let scope = project.map { "project:\($0.root)" } ?? "machine"
    return loads.values.map { load, total in
      total.group(
        id: "\(scope):\(load.id)", title: load.title, kind: LoadGroup.Kind(load.kind),
        project: project)
    }
      + programs.map { name, total in
        total.group(
          id: "\(scope):name:\(name)", title: name,
          kind: total.isApplication ? .application : .program, project: project)
      }
  }

  private func addProgram(_ process: ProcessRecord, to total: inout Total) {
    add(process, to: &total)
    total.isApplication =
      total.isApplication || SystemPlaces.application(of: process.executablePath) != nil
  }

  private func add(_ process: ProcessRecord, to total: inout Total) {
    total.usage.add(usage[process.key])
    total.memoryBytes += process.memoryBytes
    total.processes.append(process.key)
    guard let growth = memory.growth(of: process) else { return }
    if growth.bytes > total.growth?.memory.bytes ?? 0 {
      total.growth = LoadGroup.Growth(program: names.program(of: process), memory: growth)
    }
  }
}

extension LoadGroup.Kind {
  fileprivate init(_ kind: InducedLoad.Kind) {
    self =
      switch kind {
      case .simulator(let device): .simulator(device: device)
      case .webContent(let application): .pages(application: application)
      case .virtualMachine(let tool): .virtualMachine(tool: tool)
      }
  }
}

extension MemoryGrowth {
  /// How much came on top.
  fileprivate var bytes: UInt64 { to - from }
}
