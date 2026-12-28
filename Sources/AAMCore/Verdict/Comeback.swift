/// Who starts something again once it has ended.
///
/// The Verdict takes its words from here, whether something is Stale or not, and so does the
/// dialog. That way they never differ.
struct Comeback {
  /// As a clause, the way it follows the reason why something is Stale.
  let text: String
  /// The same as a sentence of its own.
  let sentence: String
  /// False when nobody can tell whether it happens.
  let isCertain: Bool
  /// The background item a person has to switch off to be rid of it.
  let item: LaunchItem?
  /// The command by which a process manager stops this one program and nothing else.
  let managerCommand: String?

  /// launchd starts it again, or may do so.
  init(byLaunchd text: String, isCertain: Bool = true, item: LaunchItem?) {
    self.text = text
    sentence = text.asSentence
    self.isCertain = isCertain
    self.item = item
    managerCommand = nil
  }

  /// - Parameters:
  ///   - manager: What the process manager is called. The name of a program is written as it is,
  ///     also where a sentence begins.
  ///   - pid: The process it has started itself, and has an eye on.
  init(byManager manager: String, starting pid: Int32) {
    text = "\(manager) starts it again"
    sentence = text + "."
    isCertain = true
    item = nil
    managerCommand = ProgramCatalog.command(for: manager, toStop: pid)
  }

  /// It is part of a background item, and launchd starts that again under a condition, or not
  /// before the next login, or nobody knows when.
  static func possible(_ label: String, item: LaunchItem? = nil) -> Comeback {
    Comeback(
      byLaunchd: "it belongs to a background item, which may start it again: \(label)",
      isCertain: false, item: item)
  }

  /// What ends it for good. The command of its own tool does not when somebody starts it again.
  ///
  /// - Parameter own: That of its own tool.
  func command(insteadOf own: String?) -> String? {
    item.map(\.stopCommand) ?? managerCommand ?? own
  }
}

extension BackgroundWork.Job {
  /// Whether launchd starts a process again as soon as that ends. It has an eye on nothing but the
  /// one it has started itself.
  func keepsRunning(_ process: ProcessRecord) -> Bool {
    item?.restart == .always && process.key == self.process.key
  }

  /// What launchd does about the end of a process that does the work of this job.
  func comeback(of process: ProcessRecord) -> Comeback {
    let text = "a background item starts it again"
    if keepsRunning(process) { return Comeback(byLaunchd: "\(text): \(label)", item: item) }
    guard let item, item.isScheduled else { return .possible(label, item: item) }
    let when = item.everySeconds.map(Format.every) ?? "on a schedule"
    return Comeback(byLaunchd: "\(text) \(when): \(label)", item: item)
  }
}

extension LookIndex {
  /// Who starts something again when some processes end. One that is sure to do so says more than
  /// one that may.
  ///
  /// - Parameter pids: Everything that ends at the same time.
  func comeback(of processes: [ProcessRecord], endingWith pids: Set<Int32>) -> Comeback? {
    let comebacks =
      processes.compactMap(background.comeback)
      + [managed(processes, endingWith: pids)].compactMap(\.self)
    return comebacks.first(where: \.isCertain) ?? comebacks.first
  }

  /// The same as far as a process manager does it. One that ends as well starts nothing again.
  func managed(_ processes: [ProcessRecord], endingWith pids: Set<Int32> = []) -> Comeback? {
    for process in processes {
      if let (manager, started) = manager(of: process), !pids.contains(manager.pid) {
        return Comeback(byManager: names.program(of: manager).name, starting: started.pid)
      }
    }
    return nil
  }

  /// The process manager that has an eye on a process, and the one it has started for that: the
  /// process itself, or a shell or package runner around it. An engine may be one of those as well,
  /// so it goes by who has started what.
  private func manager(
    of process: ProcessRecord
  ) -> (manager: ProcessRecord, started: ProcessRecord)? {
    var started = process
    for above in tree.starters(of: process.pid) where !above.isZombie {
      if isProcessManager(above) { return (above, started) }
      guard isMessenger(above) else { return nil }
      started = above
    }
    return nil
  }
}
