import Foundation

/// One thing there is to know about a process, by the name the app and the command line tool give
/// it.
public struct ProcessFact: Sendable, Equatable {
  /// What there is to say where only macOS could.
  static let notTold = "macOS does not say"

  public let label: String
  public let text: String
  /// What a person should know about it, as a sentence. Nil for nearly all of them.
  public let note: String?
  /// What finds everything it is about in the list of processes. Nil for nearly all of them.
  public let search: String?
  /// Whether it is about amounts and times, and not about names.
  public let isAmount: Bool

  public init(
    _ label: String, _ text: String, note: String? = nil, search: String? = nil,
    isAmount: Bool = false
  ) {
    self.label = label
    self.text = text
    self.note = note
    self.search = search
    self.isAmount = isAmount
  }

  /// The text for a narrow place, where it takes more than one line.
  public var wrappingText: String {
    isAmount ? Format.keepingAmountsWhole(text) : Format.beginningLinesWithPaths(text)
  }
}

extension ProcessProfile {
  private static let mayLeak =
    "A program that keeps growing may have a leak. Restarting it frees the memory."
  /// From this many bytes on it is worth telling that a process shares memory or can give it back.
  private static let muchShared: UInt64 = 1 << 30

  /// What there is to know about the process besides its Verdict and what it is for, always in the
  /// same order. What nobody knows is either left out or said to be unknown, and never passes for
  /// nothing. Nothing of its command line is in there.
  ///
  /// - Parameters:
  ///   - profiles: Every process of the same look, to name whoever it is connected with.
  ///   - tree: Knows what it has started.
  ///   - home: The home folder of the person. Paths in it begin with `~` then.
  ///   - isReadingSignatures: Whether the signature may still come. It is said then that it is being
  ///     read, because a person would take it for nobody's when it was left out.
  public func facts(
    among profiles: [ProcessProfile], in tree: ProcessTree, now: Date, home: String? = nil,
    isReadingSignatures: Bool = false, calendar: Calendar = .current, locale: Locale = .current
  ) -> [ProcessFact] {
    var facts = [ProcessFact("Belongs to", belonging.text, search: belonging.search)]
    // Whoever has started it may have ended since. So with nobody left it is not launchd's doing.
    if !startedBy.isEmpty {
      facts.append(ProcessFact("Started by", startedBy.joined(separator: ", ")))
    }
    facts += [
      ProcessFact(
        "Started", startText(now: now, calendar: calendar, locale: locale), isAmount: true),
      ProcessFact("Idle", idleText(among: profiles, in: tree, now: now), isAmount: true),
      ProcessFact("CPU", cpuText(locale), isAmount: true),
      ProcessFact(
        "Memory", memoryText(in: tree, now: now), note: growth == nil ? nil : Self.mayLeak,
        isAmount: true),
      ProcessFact(
        "Disk", process.disk == nil ? ProcessFact.notTold : usage.diskText(locale) ?? "–",
        isAmount: true),
      ProcessFact("Ports", portsText),
      ProcessFact("Connected to", peersText(among: profiles)),
    ]
    if !commands.isEmpty {
      facts.append(
        ProcessFact("Used right now by", commands.map(\.text).joined(separator: ", ")))
    }
    // Of a process that has ended only the name is left, and that is not where its file is.
    let hasFile = process.executablePath.hasPrefix("/")
    if let signature {
      facts.append(ProcessFact("Signed by", signature.signer.label))
    } else if hasFile, isReadingSignatures {
      facts.append(ProcessFact("Signed by", "Being read…"))
    }
    if hasFile {
      facts.append(ProcessFact("File", Format.path(process.executablePath, home: home)))
    }
    if let folder = process.workingDirectory {
      facts.append(ProcessFact("Working directory", Format.path(folder, home: home)))
    }
    if let launchItem {
      let file = Format.path(launchItem.file, home: home)
      facts.append(ProcessFact("Starts by itself", "\(launchItem.label), \(file)"))
    }
    return facts
  }

  /// What it is for, or that nobody knows. Who has made it says at least something then.
  public var whatItIs: String {
    if let summary { return summary }
    let unknown = "Nothing is known about this program."
    return switch signature?.signer {
    case .apple, .developer: "\(unknown) \(signature?.signer.label ?? "") signed it."
    case .localOnly, .unsigned, .invalid, .unreadable, nil: unknown
    }
  }

  /// `Today 8:02, 5h 20m ago`
  private func startText(now: Date, calendar: Calendar, locale: Locale) -> String {
    let day = Format.day(process.startedAt, now: now, calendar: calendar).startingLine
    let time = Format.timeOfDay(process.startedAt, calendar: calendar, locale: locale)
    return "\(day) \(time), \(Format.span(from: process.startedAt, to: now)) ago"
  }

  /// How long it has done nothing, and how long with what it started when that is less.
  ///
  /// The line of the table and the Verdict go by the latter. Without a word about that, one of them
  /// would say that it works and this that it is idle.
  private func idleText(
    among profiles: [ProcessProfile], in tree: ProcessTree, now: Date
  ) -> String {
    let own = idle.factText(now: now)
    let below = Set(started(in: tree).map(\.key))
    let all = profiles.lazy.filter { below.contains($0.id) }.reduce(idle) { $0.shorter($1.idle) }
      .factText(now: now)
    return all == own ? own : "\(own), \(all) with what it started"
  }

  /// Everything it has started that still runs.
  private func started(in tree: ProcessTree) -> [ProcessRecord] {
    // Whatever has lost its parent hangs below launchd, which has not started it.
    process.pid > 1 ? tree.descendants(of: process.pid) : []
  }

  private func cpuText(_ locale: Locale) -> String {
    guard process.isMeasured else { return ProcessFact.notTold }
    let own = Format.cpu(usage.ownPercent, locale: locale)
    let children = Format.cpu(usage.collectedPercent, locale: locale)
    return children == Format.cpu(0, locale: locale)
      ? own : "\(own), and \(children) by children that have finished"
  }

  private func memoryText(in tree: ProcessTree, now: Date) -> String {
    guard process.isMeasured else { return ProcessFact.notTold }
    let held = process.memoryBytes
    var text = Format.memory(held)
    if process.footprintBytes == nil {
      text += ", with what it shares"
    } else if process.residentBytes > held, process.residentBytes - held > Self.muchShared {
      text += " and \(Format.memory(process.residentBytes - held)) it shares or can give back"
    }
    if let growth {
      text +=
        ", up from \(Format.memory(growth.from)) "
        + "\(Format.span(from: growth.since, to: now)) ago"
    }
    let more = started(in: tree).reduce(0) { $0 + $1.memoryBytes }
    if more > 0 { text += ", \(Format.memory(held + more)) with what it started" }
    return text
  }

  /// Whether what is known about its ports and connections is all there is.
  public var knowsSockets: Bool { peers != nil }

  private var portsText: String {
    guard !ports.isEmpty else { return knowsSockets ? "–" : ProcessFact.notTold }
    return ports.map { use in
      let clients = use.clients.flatMap { $0 > 0 ? ", \($0) connected" : nil } ?? ""
      return "\(use.port) (\(use.reach.label)\(clients))"
    }
    .joined(separator: ", ")
  }

  private func peersText(among profiles: [ProcessProfile]) -> String {
    guard let peers else { return ProcessFact.notTold }
    var names: [String] = []
    var isSomebodyUnknown = peers.unknown > 0
    let known = Dictionary(
      profiles.lazy.map { ($0.process.pid, $0.program.name) }, uniquingKeysWith: { $1 })
    for pid in peers.pids.sorted() {
      if let name = known[pid] {
        if !names.contains(name) { names.append(name) }
      } else {
        isSomebodyUnknown = true
      }
    }
    if isSomebodyUnknown { names.append("something on this Mac") }
    if peers.outsideThisMac > 0 { names.append("something outside this Mac") }
    return names.isEmpty ? "Nobody" : names.joined(separator: ", ")
  }
}

extension Format {
  /// The same text, in which no line ends between a number and its unit, within a unit or within a
  /// span of time.
  fileprivate static func keepingAmountsWhole(_ text: String) -> String {
    text
      .replacing(#/(\d) ([KMGT]B|bytes|%)/#) { "\($0.output.1)\u{a0}\($0.output.2)" }
      .replacing(#/(\d[dhm]) (\d+[hms])/#) { "\($0.output.1)\u{a0}\($0.output.2)" }
      .replacing("≥ ", with: "≥\u{a0}")
      .replacing("B/s", with: "B/\u{2060}s")
  }

  /// The same text, in which a path after other words begins a line. Otherwise the line before
  /// could end right after its first slash. Nothing gets into the path itself, because people copy
  /// it.
  fileprivate static func beginningLinesWithPaths(_ text: String) -> String {
    text.replacing(#/, (~?/)/#) { ",\n\($0.output.1)" }
  }

  /// A path the way a person writes it: `~/code/storefront` for what is in their home folder.
  fileprivate static func path(_ path: String, home: String?) -> String {
    guard let home, home.hasPrefix("/") else { return path }
    let folder = home.hasSuffix("/") ? String(home.dropLast()) : home
    guard !folder.isEmpty, path == folder || path.hasPrefix(folder + "/") else { return path }
    return "~" + path.dropFirst(folder.count)
  }
}

extension IdleTime {
  /// How long a process has done nothing, where there is room for more than a dash.
  fileprivate func factText(now: Date) -> String {
    switch self {
    case .notWatched: "Nobody has watched it"
    case .busy(let since?): "busy for \(Format.span(from: since, to: now))"
    default: shortText(now: now)
    }
  }
}

extension ProcessUsage {
  /// What moves from and to the disk. Nil when that is next to nothing.
  public func diskText(_ locale: Locale = .current) -> String? {
    guard Format.isMuch(diskPerSecond) else { return nil }
    return "\(Format.rate(readPerSecond, locale: locale)) read, "
      + "\(Format.rate(writtenPerSecond, locale: locale)) written"
  }
}

extension Belonging {
  /// What finds everything that belongs to the same. Nil where that would be no single thing.
  fileprivate var search: String? {
    switch self {
    case .session, .engine, .project, .application, .backgroundItem: label
    case .macOS, .otherUser, .unknown: nil
    }
  }

  /// Whom something belongs to, with what kind of thing that is: `Session "Fix the login" in
  /// storefront`.
  public var text: String {
    switch self {
    case .session(_, let title, let project): "Session \"\(title)\" in \(project.name)"
    case .engine: "\(label), for several Sessions"
    case .project: "Project \(label)"
    case .backgroundItem: "Background item \(label)"
    default: label
    }
  }
}

extension ContainerCommand {
  /// What it does and for whom: `docker build in storefront`. The part of the program is the
  /// command it was given, so the two read as one.
  public var text: String {
    let command = [program.name, program.part].compactMap(\.self).joined(separator: " ")
    return belonging.project.map { "\(command) in \($0.name)" } ?? command
  }
}

extension CodeSigner {
  public var label: String {
    switch self {
    case .apple: "Apple"
    case .developer(let name, _): name
    case .localOnly: "Whoever built it. Nobody vouches for who that was"
    case .unsigned: "Nobody"
    case .invalid: "Not valid: the file is not what was signed"
    case .unreadable: "Its file is gone or may not be read"
    }
  }
}
