/// Virtual machines and who they end with.
///
/// A machine ignores a request to exit, and ending it by force is a power cut for what works in
/// it. Its application or its tool can stop it in order.
extension LookIndex {
  /// Whether a process is a virtual machine itself, and not only what looks after one.
  func isMachine(_ process: ProcessRecord) -> Bool {
    if let load = names.load(of: process), case .virtualMachine = load.kind { return true }
    return kind(of: process) == .virtualMachine && !ProcessClassifier.keepsMachine(process)
  }

  /// Whether a machine stops at once when a process gets a signal: the machine, or what holds it.
  func stopsMachine(_ process: ProcessRecord) -> Bool {
    isMachine(process) || kind(of: process) == .virtualMachine
  }

  /// Whether a machine may run in a process, although nothing else tells of one.
  func mayRunMachine(_ process: ProcessRecord) -> Bool {
    facts.mayRunMachines?.contains(process.pid) == true
  }

  /// The machine that stops with a process, as far as it is known.
  func machineLoad(heldBy process: ProcessRecord) -> InducedLoad? {
    load(heldBy: process).flatMap { load in
      if case .virtualMachine = load.kind { load } else { nil }
    }
  }

  /// The tool that has the machine a process is or holds. Nil when nobody can tell.
  private func tool(of process: ProcessRecord) -> VirtualMachineTool? {
    guard let load = machineLoad(heldBy: process), case .virtualMachine(let tool) = load.kind
    else { return VirtualMachineProgram(process)?.tool }
    return tool.map(VirtualMachineTool.named)
  }

  /// Whether there may be containers in the machine a process is or holds.
  func isForContainers(_ process: ProcessRecord) -> Bool {
    tool(of: process)?.isForContainers ?? VirtualMachineProgram(process)?.isForContainers ?? false
  }

  /// The main process of the application a machine belongs to. Nil when it belongs to none, and
  /// when that does not run.
  ///
  /// Who has started a machine does not tell: the system does that for most applications, and a
  /// person does it in a terminal. An application that brings along what its machine runs in, or
  /// what holds that, has it in its bundle. Of all others the name of the tool tells.
  func application(of machine: ProcessRecord) -> ProcessRecord? {
    guard isMachine(machine) else { return nil }
    let bundle = [machine, tree.holder(of: machine)].lazy.compactMap(\.self).compactMap {
      self.names.catalog.facts(about: $0).application
    }.first
    if let bundle, let main = mainProcess(above: machine, where: { $0.application == bundle }) {
      return main
    }
    guard let tool = tool(of: machine), tool.isApplication else { return nil }
    return mainProcess(above: machine) { $0.program.name == tool.name }
  }

  /// The machines that stop when an application quits.
  func machines(of application: ProcessRecord) -> [ProcessRecord] {
    guard isMain(application) else { return [] }
    return reading.snapshot.processes.filter {
      !$0.isZombie && self.application(of: $0) == application
    }
  }

  /// Whether an application stops containers before it quits.
  func stopsContainers(_ application: ProcessRecord) -> Bool {
    machines(of: application).contains(where: isForContainers)
  }

  /// What a person quits to be rid of an application. Nil when it does not run.
  ///
  /// - Parameters:
  ///   - machine: Of an application that runs twice it is the one that has started this.
  ///   - isPart: Whether something is a part of the application, by what is known about it.
  private func mainProcess(
    above machine: ProcessRecord, where isPart: (ProgramFacts) -> Bool
  ) -> ProcessRecord? {
    let running = reading.snapshot.processes.filter {
      isPart(names.catalog.facts(about: $0)) && isMain($0) && !isMachine($0)
    }
    func nearest(above process: ProcessRecord) -> ProcessRecord? {
      tree.ancestors(of: process.pid).first { above in running.contains { $0 == above } }
    }
    // An application may have another process above the one with the icon.
    return nearest(above: machine) ?? running.first { nearest(above: $0) == nil }
  }

  /// Whether a process is the main process of an application of this person.
  private func isMain(_ process: ProcessRecord) -> Bool {
    process.userID == planner.ownUser
      && SystemPlaces.application(startedAs: process, in: tree, catalog: names.catalog) != nil
  }
}
