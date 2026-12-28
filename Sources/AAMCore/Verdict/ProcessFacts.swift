import Foundation

/// One thing there is to know about a process, by the name the app and the command line tool give
/// it.
public struct ProcessFact: Sendable, Equatable {
  public let label: String
  public let text: String

  public init(_ label: String, _ text: String) {
    self.label = label
    self.text = text
  }
}

extension ProcessProfile {
  /// From this many bytes on it is worth telling that a process shares memory or can give it back.
  private static let muchShared: UInt64 = 1 << 30
  private static let notTold = "macOS does not say"

  /// What there is to know about the process besides its Verdict and what it is for, always in the
  /// same order. What nobody knows is either left out or said to be unknown, and never passes for
  /// nothing. Nothing of its command line is in there.
  ///
  /// - Parameters:
  ///   - profiles: Every process of the same look, to name whoever it is connected with.
  ///   - tree: Knows what it has started.
  public func facts(
    among profiles: [ProcessProfile], in tree: ProcessTree, now: Date, locale: Locale = .current
  ) -> [ProcessFact] {
    var facts = [ProcessFact("Belongs to", belonging.text)]
    // Whoever has started it may have ended since. So with nobody left it is not launchd's doing.
    if !startedBy.isEmpty {
      facts.append(ProcessFact("Started by", startedBy.joined(separator: ", ")))
    }
    facts += [
      ProcessFact("Started", "\(Format.span(from: process.startedAt, to: now)) ago"),
      ProcessFact("Idle", idle.factText(now: now)),
      ProcessFact("CPU", cpuText(locale)),
      ProcessFact("Memory", memoryText(in: tree, now: now)),
      ProcessFact("Disk", process.disk == nil ? Self.notTold : usage.diskText(locale) ?? "–"),
      ProcessFact("Ports", portsText),
      ProcessFact("Connected to", peersText(among: profiles)),
    ]
    if !commands.isEmpty {
      facts.append(
        ProcessFact("Used right now by", commands.map(\.text).joined(separator: ", ")))
    }
    if let signature { facts.append(ProcessFact("Signed by", signature.signer.label)) }
    // Of a process that has ended only the name is left, and that is not where its file is.
    if process.executablePath.hasPrefix("/") {
      facts.append(ProcessFact("File", process.executablePath))
    }
    if let folder = process.workingDirectory {
      facts.append(ProcessFact("Working directory", folder))
    }
    if let launchItem {
      facts.append(ProcessFact("Starts by itself", "\(launchItem.label), \(launchItem.file)"))
    }
    return facts + oddities.map { ProcessFact("Worth a look", $0.explanation) }
  }

  /// Whether anybody could tell what it takes. Whatever runs holds some memory and has used some
  /// CPU time.
  private var isMeasured: Bool {
    process.isZombie || process.memoryBytes > 0 || process.cpuTime > .zero
  }

  private func cpuText(_ locale: Locale) -> String {
    guard isMeasured else { return Self.notTold }
    let own = Format.cpu(usage.ownPercent, locale: locale)
    let children = Format.cpu(usage.collectedPercent, locale: locale)
    return children == Format.cpu(0, locale: locale)
      ? own : "\(own), and \(children) by children that have finished"
  }

  private func memoryText(in tree: ProcessTree, now: Date) -> String {
    guard isMeasured else { return Self.notTold }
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
    // Whatever has lost its parent hangs below launchd, which has not started it.
    let started = process.pid > 1 ? tree.descendants(of: process.pid) : []
    let more = started.reduce(0) { $0 + $1.memoryBytes }
    if more > 0 { text += ", \(Format.memory(held + more)) with what it started" }
    return text
  }

  /// Whether what is known about its ports and connections is all there is.
  public var knowsSockets: Bool { peers != nil }

  private var portsText: String {
    guard !ports.isEmpty else { return knowsSockets ? "–" : Self.notTold }
    return ports.map { use in
      let clients = use.clients.flatMap { $0 > 0 ? ", \($0) connected" : nil } ?? ""
      return "\(use.port) (\(use.reach.label)\(clients))"
    }
    .joined(separator: ", ")
  }

  private func peersText(among profiles: [ProcessProfile]) -> String {
    guard let peers else { return Self.notTold }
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
