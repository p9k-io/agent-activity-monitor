/// What part a program plays for others, as the lists of the catalogue have it.
extension LookIndex {
  /// Whether it starts again whatever it has started.
  func isProcessManager(_ process: ProcessRecord) -> Bool {
    names.catalog.isProcessManager(process)
  }

  /// Whether it only hands on what it was told to run, and ends with it.
  func isMessenger(_ process: ProcessRecord) -> Bool { names.catalog.isMessenger(process) }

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

  /// Whether it runs programs of which nobody can tell who has added them. A package runner is
  /// called what it runs, so there it is about that.
  func holdsPrograms(_ process: ProcessRecord) -> Bool {
    guard ProgramCatalog.sharingEnvironment.contains(names.program(of: process).name)
    else { return false }
    let children = tree.children(of: process.pid).filter { !$0.isZombie }
    return isMessenger(process) ? children.contains(where: holdsPrograms) : !children.isEmpty
  }

  /// Whether it remembers what a person has worked out in a notebook and may not have saved.
  func remembersResults(_ process: ProcessRecord) -> Bool {
    ProgramCatalog.notebooks.contains(names.program(of: process).label)
  }
}
