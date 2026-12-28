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

  /// Whether there may be containers in the machine a process is or holds.
  func isForContainers(_ process: ProcessRecord) -> Bool {
    guard let load = machineLoad(heldBy: process), case .virtualMachine(let tool) = load.kind
    else { return ProcessClassifier.keepsContainers(process) }
    return tool.map { $0 != "UTM" } ?? false
  }

  /// The main process of the application a machine belongs to. Nil when it belongs to none, and
  /// when that does not run.
  ///
  /// The system starts the machines of most applications, so the tree does not tell. The name of
  /// the application does.
  func application(of machine: ProcessRecord) -> ProcessRecord? {
    guard isMachine(machine) else { return nil }
    let above = tree.ancestors(of: machine.pid).filter(isMachineApplication)
    if let nearest = above.first { return nearest }
    guard let name = applicationServed(by: machine) else { return nil }
    let running = machineApplications.filter { names.program(of: $0).name == name }
    // An application may have another process above the one with the icon.
    return running.first { candidate in
      !tree.ancestors(of: candidate.pid).contains { above in running.contains { $0 == above } }
    }
  }

  /// The machines that stop when an application quits.
  func machines(of application: ProcessRecord) -> [ProcessRecord] {
    guard isMachineApplication(application) else { return [] }
    return reading.snapshot.processes.filter {
      !$0.isZombie && self.application(of: $0) == application
    }
  }

  /// Whether an application stops containers before it quits.
  func stopsContainers(_ application: ProcessRecord) -> Bool {
    machines(of: application).contains(where: isForContainers)
  }

  private var machineApplications: [ProcessRecord] {
    reading.snapshot.processes.filter(isMachineApplication)
  }

  private func isMachineApplication(_ process: ProcessRecord) -> Bool {
    Self.machineApplications.contains(names.program(of: process).name)
      && process.userID == planner.ownUser
      && SystemPlaces.application(startedAs: process, in: tree, catalog: names.catalog) != nil
  }
}
