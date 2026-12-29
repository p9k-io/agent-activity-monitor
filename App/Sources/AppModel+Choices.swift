import AAMCleanup
import AAMCore
import AAMPlatform
import Foundation

/// Why nothing came of what a person has asked for. A click that does nothing looks broken.
struct Notice: Equatable {
  let title: String
  let text: String

  static let notSlowed = Notice(
    title: "Nothing was slowed down", text: "It has ended meanwhile, or macOS did not allow it.")

  static func notSaved(because error: any Error) -> Notice {
    Notice(
      title: "This was not saved",
      text: "The app could not write to its data: \(StoreError.reason(of: error)).")
  }
}

// What a person can choose besides a Cleanup.

extension AppModel {
  // MARK: Keep

  /// Keeps what a finding is about for as long as it runs. The moment tells apart what was kept with
  /// another click, so it is not the one of the latest look.
  func keep(_ finding: StaleFinding) {
    guard let sample = newest?.sample else { return }
    let kept = Kept.marks(
      on: processes(finding.processes), in: sample.observation.tree, since: mac.now(),
      catalog: sample.catalog)
    change { try $0.keep(kept) }
  }

  func stopKeeping(_ processes: Set<ProcessRecord.Key>) {
    change { try $0.stopKeeping(processes) }
  }

  // MARK: Oddities

  /// Takes an Oddity off the list, because the person has found it fine.
  func dismiss(_ oddity: Oddity) {
    let date = mac.now()
    change { try $0.dismiss(oddity.id, at: date) }
  }

  // MARK: Speed

  /// What a person can do about something right now. It works out a whole proposal, so do not ask for
  /// every row of a list. Nil before the first look.
  ///
  /// - Parameter verdict: The one that is on show with it.
  func choices(for subject: CleanupSubject, verdict: Verdict? = nil) -> CleanupChoices? {
    proposer?.choices(for: subject, verdict: verdict, cannotRemember: cannotRemember)
  }

  /// The same for the items of a menu. They change when a person opens a menu, and not while they
  /// read it.
  func choicesNow(for subject: CleanupSubject, verdict: Verdict?) -> CleanupChoices? {
    _ = menuOpenings.count
    return proposerNow?.choices(for: subject, verdict: verdict, cannotRemember: cannotRemember)
  }

  /// Slows something down with everything it has started. Nobody is asked first, because nothing is
  /// lost.
  func slowDown(_ subject: CleanupSubject) {
    guard let newest, let slowdown = newest.proposer.slowdown(of: subject) else {
      sayNothingWasSlowed()
      return
    }
    Task {
      let slowed = await mac.control.slowDown(
        slowdown, from: newest.sample.observation.snapshot, store: mac.store)
      if slowed == nil { sayNothingWasSlowed() }
      lookSoon()
    }
  }

  /// The window says it, and the person may have asked in the menu bar.
  private func sayNothingWasSlowed() {
    notice = .notSlowed
    openWindow()
  }

  /// Gives these their full speed back, with everything that was slowed down together with them.
  func giveFullSpeed(to processes: [ProcessRecord.Key]) {
    Task {
      await mac.sampler.endSlowdowns(of: processes)
      lookSoon()
    }
  }

  // MARK: Finding the way

  /// Brings a Session's terminal to the front.
  func show(_ place: HostPlace) { mac.show(place) }

  /// Brings an application to the front that was asked to quit. It may have a question.
  func show(_ application: CleanupReport.Application) {
    mac.showApplication(application.processes)
  }

  func showInProcesses(_ process: ProcessRecord.Key) {
    // The panel in the menu bar can list one that has started since anybody has seen the window.
    catchUp()
    processes.show(process, in: processesLook)
    section = .processes
  }

  /// - Parameter text: What to look for: the name of a program, or a port as `:3000`.
  func showInProcesses(searching text: String) {
    processes.search(for: text)
    section = .processes
  }

  // MARK: How it is done

  private func processes(_ keys: [ProcessRecord.Key]) -> [ProcessRecord] {
    let wanted = Set(keys)
    return newest?.sample.observation.snapshot.processes.filter { wanted.contains($0.key) } ?? []
  }

  /// Changes something in the store and takes a look that goes by it.
  private func change(_ work: @escaping @Sendable (Store) throws -> Void) {
    Task {
      if await save(work) { lookSoon() }
    }
  }
}
