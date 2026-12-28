/// Who starts something again once it has ended.
///
/// The Verdict takes its words from here, whether something is Stale or not, and so does the
/// dialog. That way they never differ.
struct Comeback {
  /// As a clause, the way it follows the reason why something is Stale.
  let text: String
  /// False when nobody can tell whether it happens.
  var isCertain = true
  /// The background item a person has to switch off to be rid of it.
  var item: LaunchItem?

  /// It is part of a background item, and launchd starts that again under a condition, or not
  /// before the next login, or nobody knows when.
  static func possible(_ label: String, item: LaunchItem? = nil) -> Comeback {
    Comeback(
      text: "it belongs to a background item, which may start it again: \(label)",
      isCertain: false, item: item)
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
    if keepsRunning(process) { return Comeback(text: "\(text): \(label)", item: item) }
    guard let item, item.isScheduled else { return .possible(label, item: item) }
    let when = item.everySeconds.map(Format.every) ?? "on a schedule"
    return Comeback(text: "\(text) \(when): \(label)", item: item)
  }
}

extension LookIndex {
  /// Shells and package runners, by their family. They only hand on what they were told to run, and
  /// end with it.
  private static let messengers: Set<String> = [
    "sh", "bash", "zsh", "dash", "ksh", "fish", "npm", "npx", "pnpm", "pnpx", "yarn", "bunx", "uv",
    "uvx",
  ]

  /// Who starts something again when some processes end. One that is sure to do so says more than
  /// one that may.
  ///
  /// - Parameter pids: Everything that ends at the same time.
  func comeback(of processes: [ProcessRecord], endingWith pids: Set<Int32>) -> Comeback? {
    let managers = processes.compactMap(manager).filter { !pids.contains($0.pid) }
    let comebacks =
      background.comebacks(of: processes)
      + managers.map { Comeback(text: "\(names.program(of: $0).name) starts it again") }
    return comebacks.first(where: \.isCertain) ?? comebacks.first
  }

  /// The process manager that has started a process and has an eye on it.
  private func manager(of process: ProcessRecord) -> ProcessRecord? {
    let starter = tree.ancestors(of: process.pid).first { above in
      let family = names.catalog.facts(about: above).interpreter
      return !above.isZombie && family.map(Self.messengers.contains) != true
    }
    return starter.flatMap {
      ProgramCatalog.processManagers.contains(names.program(of: $0).name) ? $0 : nil
    }
  }
}
