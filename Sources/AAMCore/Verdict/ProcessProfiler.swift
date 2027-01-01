import Foundation

/// Puts together what one look found out about each process.
///
/// The app, the command line tool and the MCP server all ask this one, so that they say the same
/// about a process.
public struct ProcessProfiler {
  private let look: LookIndex
  private let findings: JudgedFindings
  private let usage: Usage

  /// - Parameters:
  ///   - findings: What is Stale by the thresholds a person chose.
  ///   - planner: Knows what a Cleanup would end and what it must leave running.
  ///   - projects: Decides which Project the folder of a script or a program belongs to.
  ///   - places: What it has decided before, from whoever looks again and again.
  public init(
    reading: Reading, usage: Usage, memory: Memory, findings: [StaleFinding], facts: MachineFacts,
    planner: CleanupPlanner, now: Date, catalog: ProgramCatalog = .standard,
    projects: any ProjectResolver = DirectoryAsProject(), places: ProjectPlaces = ProjectPlaces()
  ) {
    look = LookIndex(
      reading: reading, memory: memory, facts: facts, planner: planner, now: now,
      catalog: catalog, projects: projects, places: places)
    self.findings = JudgedFindings(findings, in: look)
    self.usage = usage
  }

  /// Every process there is, from the oldest.
  public func profiles() -> [ProcessProfile] {
    look.reading.snapshot.processes.map(profile)
  }

  /// Nil when no such process runs.
  public func profile(of pid: Int32) -> ProcessProfile? {
    look.tree.process(pid).map(profile)
  }

  /// What the app offers a person to clean up at this look: the findings nothing speaks against. A
  /// Cleanup rule ends nothing else, and a reminder counts nothing else.
  public var canGo: [StaleFinding] {
    findings.findings(with: look.reading.snapshot.processes).filter { finding in
      finding.processes.allSatisfy { findings.canGo($0.pid) }
    }
  }

  private func profile(of process: ProcessRecord) -> ProcessProfile {
    let judged = JudgedProcess(process, in: look, findings: findings)
    let facts = look.facts
    let item = facts.launch?.item(of: process)?.id
    return ProcessProfile(
      process: process,
      program: judged.program,
      note: judged.note,
      summary: judged.summary,
      kind: judged.kind,
      belonging: judged.belonging,
      evidence: judged.place?.attributed.evidence,
      startedBy: starters(of: process),
      usage: usage[process.key],
      idle: look.memory.idleTime(of: process.key, now: look.now),
      growth: look.memory.growth(of: process),
      ports: look.ports[process.pid] ?? [],
      peers: peers(of: process),
      verdict: VerdictRules.verdict(on: judged),
      signature: facts.signatures[process.executablePath],
      launchItem: judged.item,
      isSlowed: facts.slowed.contains(process.key),
      isKept: look.kept.contains(process.key),
      oddities: facts.oddities.filter {
        $0.process == process.key || $0.item != nil && $0.item == item
      },
      commands: commands(in: process))
  }

  /// The names of what started a process, without launchd, which is above everything.
  private func starters(of process: ProcessRecord) -> [String] {
    var names: [String] = []
    for starter in look.tree.starters(of: process.pid) where starter.pid > 1 {
      let name = look.names.program(of: starter).name
      if names.last != name { names.append(name) }
    }
    return names
  }

  private func peers(of process: ProcessRecord) -> Peers? {
    guard let sockets = look.facts.sockets, process.userID == look.planner.ownUser,
      !sockets.unreadable.contains(process.pid)
    else { return nil }
    return sockets.peers(of: [process.pid])
  }

  /// The commands that use a virtual machine, the one that has run for longest first. One that
  /// another one started is a part of that, and what a tool runs for itself says nothing.
  private func commands(in machine: ProcessRecord) -> [ContainerCommand] {
    guard let load = look.names.load(of: machine), case .virtualMachine(let tool) = load.kind,
      tool.map({ VirtualMachineTool.named($0).isForContainers })
        ?? VirtualMachineProgram(machine)?.isForContainers ?? true
    else { return [] }
    return look.reading.snapshot.processes.filter { process in
      guard !process.isZombie else { return false }
      if process.name == "limactl" {
        guard isShell(process, of: load) else { return false }
      } else {
        guard look.kind(of: process) == .container else { return false }
        if let tool, !Self.canReach(tool, with: process.name) { return false }
      }
      guard let parent = look.tree.process(process.parentPID) else { return true }
      return look.kind(of: parent) != .container
        && !VirtualMachineTool.named(look.names.program(of: parent).name).isApplication
    }
    .sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
    .map {
      ContainerCommand(
        program: look.names.program(of: $0), belonging: look.belonging(of: $0), since: $0.startedAt)
    }
  }

  /// A shell names the machine, but its home is not known. Two matching homes rule it out.
  private func isShell(_ process: ProcessRecord, of load: InducedLoad) -> Bool {
    guard load.kind == .virtualMachine(tool: VirtualMachineTool.lima.name),
      load.stopCommand != nil, let name = Self.limaShellInstance(in: process.arguments.dropFirst())
    else { return false }
    func matches(_ candidate: InducedLoad) -> Bool {
      guard candidate.kind == load.kind else { return false }
      if let instance = candidate.limaInstance { return instance == name }
      // Loads supplied through the public initializer may only have a command.
      guard let stop = candidate.stopCommand, ShellText.isPlainWord(name.replacing(".", with: "")),
        let quoted = ShellText.quoted(name)
      else { return false }
      let command = "limactl stop \(quoted)"
      return stop == command || stop.hasSuffix(" " + command)
    }
    return matches(load) && !look.facts.inducedLoad.contains { $0.id != load.id && matches($0) }
  }

  /// Read only up to the instance. Everything after it can be a guest command, and an
  /// unfamiliar option before it might take the very word that looks like an instance.
  private static func limaShellInstance(in arguments: ArraySlice<String>) -> String? {
    var words = arguments
    var shell = false
    while let word = words.popFirst() {
      if word == "--" { return shell ? words.first : nil }
      if !word.hasPrefix("-") {
        if shell { return word }
        guard word == "shell" else { return nil }
        shell = true
        continue
      }
      let flag = word.prefix { $0 != "=" }
      switch flag {
      case "--preserve-env", "--reconnect", "--start", "--debug", "--tty", "-y", "--yes":
        if flag.endIndex != word.endIndex {
          let value = word[flag.endIndex...].dropFirst().lowercased()
          guard ["true", "false", "1", "0", "t", "f"].contains(value) else { return nil }
        }
      case "--allow-env", "--block-env", "--shell", "--sync", "--sync-exclude", "--workdir",
        "--log-format", "--log-level":
        if flag.endIndex == word.endIndex, words.popFirst() == nil { return nil }
      default: return nil
      }
    }
    return nil
  }

  /// Whether a command can have to do with the containers of a tool. `docker` and others speak to
  /// whatever answers them, and that is every tool but Apple's.
  private static func canReach(_ tool: String, with command: String) -> Bool {
    switch command {
    case "podman": tool == VirtualMachineTool.podman.name
    case "container": tool == VirtualMachineTool.container.name
    default: tool != VirtualMachineTool.container.name
    }
  }
}
