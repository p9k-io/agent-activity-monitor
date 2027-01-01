import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Top: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Show what this Mac is busy with: CPU, memory and disk, and who takes how much of it.",
    discussion: """
      A row is a Session, an application or a program with all its processes. CPU use is in \
      percent of one core, so 400 is four cores that do nothing else. What no program accounts for \
      has a row of its own: programs that started and ended while it measured, and macOS itself.

      JSON has every process as well. This command does not read who signed the programs, because \
      that takes seconds, so what is odd about a signature is missing there. aam why tells it \
      about one process.
      """)

  @OptionGroup var output: OutputOptions

  @Option(
    name: .long,
    help: "Seconds to measure over. It takes up to two more when macOS has no new figures by then.")
  var interval = 1.0

  @Option(name: .long, help: "What to sort by: cpu, memory or disk.")
  var by = Resource.cpu

  @Option(name: .long, help: "How many rows the table has. JSON always has all.")
  var limit = 10

  func validate() throws {
    guard interval > 0, interval.isFinite else {
      throw ValidationError("--interval must be greater than zero.")
    }
    guard limit > 0 else { throw ValidationError("--limit must be greater than zero.") }
  }

  func run() throws {
    guard let report = TopReport(in: .system(), by: by, over: interval) else {
      throw failure(TopReport.nothingToTell)
    }
    if output.json {
      try printJSON(report)
    } else {
      printText(report.text(limit: limit))
    }
  }
}

extension Resource: ExpressibleByArgument {}

/// The shape `aam top --json` prints.
struct TopReport: Encodable {
  /// What it says instead when the system does not tell what the whole Mac does. Programs without
  /// the rest would pass for a Mac at rest.
  static let nothingToTell = "macOS does not tell how busy this Mac is."

  struct Machine: Encodable {
    /// Of all cores together, from 0 to 100.
    let cpuPercent: Double
    let cores: Int
    /// What is used.
    let memoryBytes: UInt64
    /// What programs and the system hold, with what was compressed or moved to the disk as large
    /// as it was. The groups and the rest add up to this.
    let heldBytes: UInt64
    /// What programs have freed and the system has not taken back yet.
    let freedBytes: UInt64?
    let physicalBytes: UInt64
    let swapBytes: UInt64
    /// `normal`, `warning`, or `critical`.
    let memoryPressure: String
    let readPerSecond: Int
    let writtenPerSecond: Int
  }

  struct Group: Encodable {
    let title: String
    /// `session`, `engine`, `application`, `program`, `simulator`, `pages`, or `virtualMachine`.
    let kind: String
    /// Only for a Session.
    let session: String?
    /// Left out for what belongs to no Project.
    let project: String?
    /// In percent of one core.
    let cpuPercent: Double
    let memoryBytes: UInt64
    let readPerSecond: Int
    let writtenPerSecond: Int
    let verdict: Verdict.Kind
    let pids: [Int32]
  }

  /// What none of the groups accounts for.
  struct Rest: Encodable {
    /// In percent of one core.
    let cpuPercent: Double
    let memoryBytes: UInt64
    let bytesPerSecond: Int
  }

  let takenAt: Date
  /// How long was really measured.
  let intervalSeconds: Double
  let machine: Machine
  /// From the one that takes the most.
  private(set) var groups: [Group]
  let untraced: Rest
  private(set) var processes: [ProfileRow]?

  private let load: MachineLoad
  private let overload: Overload?

  private enum CodingKeys: CodingKey {
    case takenAt, intervalSeconds, machine, groups, untraced, processes
  }

  /// Nil when the system does not tell what the whole Mac does.
  ///
  /// - Parameter interval: How long to measure, in seconds.
  init?(in monitor: Monitor, by resource: Resource, over interval: TimeInterval = 1) {
    // A Verdict is the one the app shows only when it is known who is connected with whom.
    let sample = monitor.sample(
      over: interval, waitingForMachine: 2, detail: [.sockets, .profiles])
    guard let load = sample.machine else { return nil }
    self.load = load
    overload = sample.overload
    takenAt = sample.takenAt
    intervalSeconds = (load.awake / .seconds(1) * 1000).rounded() / 1000
    machine = Machine(load)
    let verdicts = GroupVerdicts(
      profiles: sample.profiles, sessions: sample.observation.sessions)
    groups = sample.groups.sorted(by: resource).map { Group($0, verdict: verdicts.verdict(on: $0)) }
    untraced = Rest(
      cpuPercent: tenths(sample.untracedCPU), memoryBytes: UInt64(sample.untracedMemory),
      bytesPerSecond: whole(sample.untracedDisk))
    let names = ProfileRow.names(of: sample.profiles)
    processes = sample.profiles.map { ProfileRow($0, names: names) }
  }

  /// The same with the groups that take the most and without single processes, for whoever pays for
  /// every word.
  func shortened(to count: Int) -> TopReport {
    var report = self
    report.groups = Array(groups.prefix(count))
    report.processes = nil
    return report
  }

  // MARK: For a person

  /// - Parameter limit: How many groups get a row of their own.
  func text(limit: Int) -> String {
    let summary = [
      ["CPU", Format.cpu(load.cpuPercent), load.coresText()],
      ["Memory", memory(load.memory.used), load.memory.text],
      ["Disk", Format.rate(load.readPerSecond + load.writtenPerSecond), load.diskText()],
    ]
    let notes = [
      load.memory.packedText.map { "Programs and macOS hold \(memory(load.memory.held)). \($0)" },
      load.memory.freedText,
    ].compactMap(\.self)
    let sections = [
      // It names programs, and stays one line whatever they are called.
      overload.map {
        ShellText.printable("\(LoadAlerts.title(for: $0)). \(LoadAlerts.text(for: $0))")
      },
      columns(summary[0], Array(summary.dropFirst())), table(limit: limit),
      notes.isEmpty ? nil : notes.joined(separator: "\n"),
    ]
    return sections.compactMap(\.self).joined(separator: "\n\n")
  }

  /// Every group has its share in here, so that the columns add up to what the whole Mac does.
  private func table(limit: Int) -> String {
    var rows = groups.prefix(limit).map { group in
      Self.figures(
        group.cpuPercent, group.memoryBytes, Double(group.readPerSecond + group.writtenPerSecond))
        + [
          String(group.pids.count), group.verdict.label,
          group.project.map { Project(root: $0).name } ?? "–", group.title,
        ]
    }
    let others = groups.dropFirst(limit)
    if !others.isEmpty {
      rows.append(
        Self.figures(
          others.reduce(0) { $0 + $1.cpuPercent }, others.reduce(0) { $0 + $1.memoryBytes },
          Double(others.reduce(0) { $0 + $1.readPerSecond + $1.writtenPerSecond }))
          + [
            String(others.reduce(0) { $0 + $1.pids.count }), "", "",
            "\(others.count) more \(others.count == 1 ? "program" : "programs")",
          ])
    }
    rows.append(
      Self.figures(untraced.cpuPercent, untraced.memoryBytes, Double(untraced.bytesPerSecond))
        + ["", "", "", "Not traced to a program"])
    return columns(["CPU", "MEMORY", "DISK", "PROCS", "VERDICT", "PROJECT", "WHAT"], rows)
  }

  private static func figures(
    _ cpuPercent: Double, _ bytes: UInt64, _ bytesPerSecond: Double
  ) -> [String] {
    [
      Format.cpu(cpuPercent), bytes > 0 ? memory(bytes) : "–",
      Format.shortRate(bytesPerSecond),
    ]
  }
}

extension TopReport.Machine {
  init(_ load: MachineLoad) {
    self.init(
      cpuPercent: tenths(load.cpuPercent), cores: load.cores, memoryBytes: load.memory.used,
      heldBytes: load.memory.held, freedBytes: load.memory.freed,
      physicalBytes: load.memory.physical, swapBytes: load.memory.swapUsed,
      memoryPressure: load.memory.pressure.label, readPerSecond: whole(load.readPerSecond),
      writtenPerSecond: whole(load.writtenPerSecond))
  }
}

extension TopReport.Group {
  init(_ group: LoadGroup, verdict: Verdict.Kind) {
    var session: SessionID?
    if case .session(let id) = group.kind { session = id }
    self.init(
      title: group.title, kind: group.kind.key, session: session?.description,
      project: group.project?.root, cpuPercent: tenths(group.cpuPercent),
      memoryBytes: group.memoryBytes, readPerSecond: whole(group.readPerSecond),
      writtenPerSecond: whole(group.writtenPerSecond), verdict: verdict,
      pids: group.processes.map(\.pid))
  }
}

extension LoadGroup.Kind {
  /// What it is called in JSON.
  fileprivate var key: String {
    switch self {
    case .session: "session"
    case .engine: "engine"
    case .application: "application"
    case .program: "program"
    case .simulator: "simulator"
    case .pages: "pages"
    case .virtualMachine: "virtualMachine"
    }
  }
}
