import Foundation

/// What the section Cleanup lists after one look: what can go, what is up to the person, and what
/// they have chosen to keep.
public struct CleanupList: Sendable, Equatable {
  /// A finding, the way it is on show.
  public struct Row: Sendable, Equatable, Identifiable {
    public let finding: StaleFinding
    /// What stands below its name: what it is, whose it is, why it is here, and for a server the
    /// port people know it by.
    public let detail: String

    public var id: StaleFinding.ID { finding.id }
    public var memory: String { Format.memory(finding.memoryBytes) }
  }

  /// What a person has chosen to keep with one click, with everything that runs in it. That marks
  /// processes, and the finding they were in may have come apart since, or be none any more.
  public struct KeptThing: Sendable, Equatable, Identifiable {
    public let name: String
    public let detail: String
    public let memory: String
    /// Those that were marked.
    public let processes: [ProcessRecord.Key]
    public let since: Date

    public var id: Date { since }
  }

  /// What nothing speaks against.
  public let canGo: [Row]
  /// Everything else that was found, unless it is kept.
  public let yourCall: [Row]
  /// What was kept last comes first, so that none of it changes places with every look.
  public let kept: [KeptThing]

  /// - Parameters:
  ///   - canGo: The findings that can go, as every other part of the app has them.
  ///   - kept: The processes a person has chosen to keep.
  ///   - tree: Everything that ran at that look.
  public init(
    of findings: [StaleFinding], canGo: [StaleFinding], profiles: [ProcessProfile], kept: [Kept],
    tree: ProcessTree, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) {
    let running = kept.filter { tree.process($0.key.pid)?.key == $0.key }
    let wanted = Set(findings.flatMap(\.processes) + running.map(\.key))
    let known = Dictionary(
      profiles.lazy.filter { wanted.contains($0.id) }.map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    let wording = Wording(profiles: known, now: now)

    let marks = KeptProcesses(running, in: tree)
    let (free, going) = (
      findings.filter { marks.reasons(for: $0).isEmpty }, Set(canGo.map(\.id))
    )
    self.canGo = free.filter { going.contains($0.id) }.largestFirst { $0 }.map {
      Row(finding: $0, detail: wording.detail(of: $0))
    }
    yourCall = free.filter { !going.contains($0.id) }.largestFirst { $0 }.map {
      Row(finding: $0, detail: wording.detail(of: $0, objection: wording.objection(to: $0)))
    }
    self.kept = Dictionary(grouping: running, by: \.since)
      .map { since, together in
        let held = findings.filter { marks.reasons(for: $0).contains { $0.since == since } }
        return KeptThing(
          together, holding: held.largestFirst { $0 }, tree: tree, wording: wording,
          calendar: calendar, locale: locale)
      }
      .sorted { $0.since > $1.since }
  }
}

extension Sequence {
  /// The largest finding first. What reads the same goes by its name, so that no row moves away from
  /// under the pointer for a few bytes.
  func largestFirst(by finding: (Element) -> StaleFinding) -> [Element] {
    map { element in
      let finding = finding(element)
      return (element: element, finding: finding, memory: Format.memory(finding.memoryBytes))
    }
    .sorted { one, other in
      one.memory == other.memory
        ? (one.finding.title, one.finding.id) < (other.finding.title, other.finding.id)
        : one.finding.memoryBytes > other.finding.memoryBytes
    }
    .map(\.element)
  }
}

extension CleanupList.KeptThing {
  /// - Parameters:
  ///   - together: What was marked with that click and still runs.
  ///   - held: The findings that stay because of it, the largest first.
  fileprivate init(
    _ together: [Kept], holding held: [StaleFinding], tree: ProcessTree, wording: Wording,
    calendar: Calendar, locale: Locale
  ) {
    processes = together.map(\.key)
    since = together[0].since
    // It goes by what is on top. Whatever runs below that is a part of it.
    let marked = Set(processes.map(\.pid))
    let tops = Set(
      processes.filter { key in
        !tree.starters(of: key.pid).contains { marked.contains($0.pid) }
      })
    let findings = held.filter { !tops.isDisjoint(with: $0.processes) }
    let others = tops.subtracting(findings.flatMap(\.processes))
      .compactMap { tree.process($0.pid) }
      .sorted { ($1.memoryBytes, $0.pid) < ($0.memoryBytes, $1.pid) }
    name = Format.names(findings.map(\.title) + others.map(wording.name))
    let all = Set(processes + held.flatMap(\.processes))
    memory = Format.memory(all.compactMap { tree.process($0.pid)?.memoryBytes }.reduce(0, +))
    let what =
      switch findings.count {
      case 0: "Not Stale right now"
      case 1: wording.detail(of: findings[0])
      default: wording.kinds(of: findings)
      }
    let moment = Format.dayAndTime(since, now: wording.now, calendar: calendar, locale: locale)
    detail = "\(what) · kept since \(moment)"
  }
}

/// Puts into words what a look knows about a finding.
private struct Wording {
  /// Programs that people know by their port. What else listens on one has mostly chosen it itself.
  private static let servers: Set<ProcessKind> = [.devServer, .database]

  /// Of every process that is in a finding or kept.
  let profiles: [ProcessRecord.Key: ProcessProfile]
  let now: Date

  func name(of process: ProcessRecord) -> String {
    profiles[process.key]?.program.name ?? process.name
  }

  /// Several kinds in one line, each of them once: `Ownerless leftover, idle helper`.
  func kinds(of findings: [StaleFinding]) -> String {
    StaleFinding.Kind.allCases.filter { kind in findings.contains { $0.kind == kind } }
      .map { $0.label.lowercased() }.joined(separator: ", ").startingLine
  }

  /// `Idle dev server · docs-site, no work for 9h 5m, but Example Browser is connected to it ·
  /// port 4321`
  ///
  /// - Parameter objection: What speaks against ending it, as the sentence of its Verdict.
  func detail(of finding: StaleFinding, objection: String? = nil) -> String {
    let why = objection.map { reason(for: finding, against: $0) } ?? reason(for: finding)
    let whereAndWhy = [place(of: finding), why].compactMap(\.self).joined(separator: ", ")
    return [finding.kind.label, whereAndWhy, ports(of: finding)].compactMap(\.self)
      .joined(separator: " · ")
  }

  /// All processes of a finding have the same Verdict, but for one that has to stay itself.
  func objection(to finding: StaleFinding) -> String? {
    let verdicts = finding.processes.compactMap { profiles[$0]?.verdict }
    return (verdicts.first { $0.kind == .yourCall } ?? verdicts.first)?.reason
  }

  /// Whose it is. The name of a Session does not tell which Harness runs it.
  private func place(of finding: StaleFinding) -> String? {
    guard let project = finding.project?.name else { return nil }
    guard finding.kind == .idleSession, let session = finding.session else { return project }
    return "\(session.harness.label) in \(project)"
  }

  private func ports(of finding: StaleFinding) -> String? {
    let holders = finding.processes.compactMap { profiles[$0] }
      .filter { finding.kind == .idleDevServer || Self.servers.contains($0.kind) }
    let ports = Set(holders.flatMap(\.ports).map(\.port)).sorted()
    guard !ports.isEmpty else { return nil }
    return "\(ports.count == 1 ? "port" : "ports") \(Format.names(ports.map(String.init)))"
  }

  // MARK: Why it is here

  private func reason(for finding: StaleFinding) -> String {
    // The identifier of the other one would tell nobody anything.
    if case .olderDuplicate = finding.reason {
      return "a newer copy of it runs in the same Session"
    }
    return finding.reason.text(now: now)
  }

  /// Both in one: why it was found, and what speaks against ending it. The Verdict mostly has both
  /// already, and nothing is told twice.
  private func reason(for finding: StaleFinding, against objection: String) -> String {
    let clause = objection.asClause
    // In quotation marks is what a person has called something.
    let own = clause.prefix { $0 != "\"" }
    let isWhole =
      !finding.canCleanUp || own.contains(", but ") || time(of: finding).map(own.contains) == true
    return isWhole ? clause : "\(reason(for: finding)), but \(clause)"
  }

  /// For how long nothing has happened, as the Verdict says it too.
  private func time(of finding: StaleFinding) -> String? {
    guard case .sessionIdle(let since) = finding.reason else { return nil }
    return Format.span(from: since, to: now)
  }
}

extension String {
  /// Words that begin a sentence and are no name, so that they lose their capital letter where the
  /// sentence goes on after a comma.
  private static let openings: Set<Substring> = [
    "It", "Its", "The", "A", "An", "No", "Nobody", "Nothing", "You",
  ]

  /// A sentence as a clause: "it has been waiting for your answer for 1d 2h".
  fileprivate var asClause: String {
    let text = hasSuffix(".") ? dropLast() : self[...]
    return Self.openings.contains(text.prefix { $0 != " " })
      ? text.prefix(1).lowercased() + text.dropFirst() : String(text)
  }
}
