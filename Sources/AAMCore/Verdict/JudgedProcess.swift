import Foundation

/// One process with everything that would end with it, as the rules of the Verdict see it.
///
/// Most processes are settled by one of the first rules, so each answer is worked out only when
/// a rule asks for it.
final class JudgedProcess {
  let process: ProcessRecord
  let look: LookIndex
  let findings: JudgedFindings
  /// Where the Attribution has put it.
  let place: LookIndex.Place?

  init(_ process: ProcessRecord, in look: LookIndex, findings: JudgedFindings) {
    self.process = process
    self.look = look
    self.findings = findings
    place = look.place(of: process)
  }

  /// What its path and its command line tell.
  private(set) lazy var facts = look.names.catalog.facts(about: process)
  private(set) lazy var kind = look.kind(of: process)
  private(set) lazy var program = look.names.program(of: process)
  var note: ProgramNote? { facts.note }
  private(set) lazy var belonging = look.belonging(of: process)
  /// What the program is for. Nil when nothing says so.
  private(set) lazy var summary = look.names.catalog.sentence(
    for: process, belonging: belonging, project: nil
  ) { [look, process] path, project in look.isPart(path, of: project, for: process) }

  /// The process and what it has started, as far as a Cleanup would end that.
  private(set) lazy var members = look.planner.reach(of: process, in: look.tree)
  private(set) lazy var work = look.work(of: members)
  private(set) lazy var clients = look.clients(of: Set(members.map(\.pid)))
  /// The other Sessions that would end.
  private(set) lazy var sessionsBelow = look.sessions(below: process)

  /// The background item it does the work of.
  private(set) lazy var job = look.background.job(of: process)
  var isMainProcessOfItem: Bool { job?.process.pid == process.pid }

  /// What a process manager does when it ends.
  private(set) lazy var managed = look.managed([process])

  /// The item a person has to switch off to be rid of it.
  ///
  /// What a Session has started is there because of that Session, even when launchd runs the
  /// engine around it. It is another matter when launchd starts the Session itself, as it does
  /// with work on a schedule.
  var item: LaunchItem? {
    job?.item.flatMap {
      isMainProcessOfItem || place?.session == nil || $0.isScheduled ? $0 : nil
    }
  }

  /// Whether the Harness of its Session relies on it, busy or not: on itself, on an MCP server,
  /// and on what either of them hangs below or an MCP server has started.
  private(set) lazy var isNeededByHarness: Bool = {
    let harness = place?.session.flatMap { look.tree.process($0.root.pid) }
      .map { look.names.program(of: $0).name }
    return members.contains {
      [.harness, .mcpServer].contains(look.kind(of: $0))
        || look.names.program(of: $0).name == harness
    }
      || look.tree.ancestors(of: process.pid).contains { look.kind(of: $0) == .mcpServer }
  }()

  /// What would be gone, in sentences. Sessions come first: whatever else the program would lose
  /// is nothing next to them.
  var lost: String? {
    var sentences: [String] = []
    if let session = place?.session, session.root == process.key {
      sentences.append("The Session closes.")
      if session.resumeCommand != nil { sentences.append("Its Resume command reopens it.") }
      sentences.append(Session.lostWhenClosed)
    }
    let isSure = Dictionary(grouping: sessionsBelow) { look.hasWindow($0, below: process) }
    sentences += [
      text(about: isSure[true] ?? [], "ends", many: "end"),
      text(about: isSure[false] ?? [], "may end", many: "may end"),
    ].compactMap(\.self)
    return sentences.isEmpty ? note?.lost : sentences.joined(separator: " ")
  }

  /// What becomes of other Sessions. Nil when there are none.
  private func text(about sessions: [Session], _ one: String, many: String) -> String? {
    switch sessions.count {
    case 0: nil
    case 1: "The Session \"\(sessions[0].displayTitle)\" runs in it and \(one) with it."
    default: "\(sessions.count) Sessions run in it and \(many) with it."
    }
  }

  /// What takes care of it better than ending it does. What launchd runs has to be switched off,
  /// and what a process manager runs has to be stopped by that, because it would come back even
  /// after its own tool has stopped it.
  var command: String? {
    let own = look.load(heldBy: process)?.stopCommand ?? note?.stopCommand
    if let managed { return managed.command(insteadOf: own) }
    return item.map(\.stopCommand) ?? own
  }
}
