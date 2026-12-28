/// What part a program plays for others, as the lists of the catalogue have it.
extension LookIndex {
  /// Whether it starts again whatever it has started.
  func isProcessManager(_ process: ProcessRecord) -> Bool {
    ProgramCatalog.processManagers.contains(names.program(of: process).name)
  }

  /// Whether it only hands on what it was told to run, and ends with it.
  func isMessenger(_ process: ProcessRecord) -> Bool {
    names.catalog.facts(about: process).interpreter.map(ProgramCatalog.messengers.contains) == true
  }

  /// Whether it reads what its tools print and goes on when that ends.
  func isHarness(_ process: ProcessRecord) -> Bool {
    kind(of: process) == .harness
      || ProgramCatalog.harnesses.contains(names.program(of: process).name)
  }

  /// Whether it has nothing to do once nobody writes to it any more.
  func isFilter(_ process: ProcessRecord) -> Bool {
    ProgramCatalog.filters.contains(names.program(of: process).name)
  }

  /// Whether there are terminals in it that a person can come to at any time.
  func holdsTerminals(_ process: ProcessRecord) -> Bool {
    ProgramCatalog.terminalServers.contains(names.program(of: process).name)
  }

  /// The one of those that a process runs in, where a person may have started it. Whatever a
  /// Harness in there has started is that one's.
  func terminalServer(around process: ProcessRecord) -> ProcessRecord? {
    let nearest = ([process] + tree.ancestors(of: process.pid)).first {
      holdsTerminals($0) || isHarness($0)
    }
    return nearest.flatMap { holdsTerminals($0) ? $0 : nil }
  }

  /// Whether it runs programs of which nobody can tell who has added them.
  func holdsPrograms(_ process: ProcessRecord) -> Bool {
    ProgramCatalog.sharingEnvironment.contains(names.program(of: process).name)
      && tree.children(of: process.pid).contains { !$0.isZombie }
  }
}
