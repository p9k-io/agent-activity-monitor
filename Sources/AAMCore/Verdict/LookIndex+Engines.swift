/// What an engine has to do with whoever has started it, and with the Sessions in it.
extension LookIndex {
  /// The engines that may end because some processes do. They hang below nothing, so a Cleanup does
  /// not count them among what it ends. But a process manager stops whatever it runs, npm hands on
  /// that it was asked to exit, and a terminal closes with everything in it.
  func engines(startedBy pids: Set<Int32>) -> [Engine] {
    reading.engines.map(\.engine).filter { engine in
      let starters = tree.starters(of: engine.root.pid)
      guard !pids.contains(engine.root.pid), !isLetGo(engine, by: starters.first) else {
        return false
      }
      for above in starters {
        if pids.contains(above.pid) { return true }
        // A shell ends with whoever has told it what to run, also when a person ends that alone.
        guard isMessenger(above) else { return false }
      }
      return false
    }
  }

  /// Whether a Harness has started the service all its windows share. It does so in a way that lets
  /// the service go on without it, which nobody can say of one that was typed into a shell.
  private func isLetGo(_ engine: Engine, by starter: ProcessRecord?) -> Bool {
    engine.comesBack && starter.map { names.program(of: $0).name } == engine.harness.label
  }

  /// Who runs in an engine, as a clause: "2 Sessions run in it". Nil when it is nobody.
  ///
  /// - Parameter place: What stands for the engine there.
  func presence(in engine: Engine, called place: String) -> String? {
    let sessions = sessions(in: engine)
    return switch sessions.count {
    case 0: nil
    case 1: "the Session \"\(sessions[0].displayTitle)\" runs in \(place)"
    default: "\(sessions.count) Sessions run in \(place)"
    }
  }
}
