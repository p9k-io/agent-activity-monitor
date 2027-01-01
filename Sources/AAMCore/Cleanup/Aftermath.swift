/// What is left when a Cleanup is over.
public struct Aftermath {
  /// What the ended processes started after `shown` was made and that still runs.
  ///
  /// It is not ended along with them, because a person has not seen it, and it may be what a
  /// program does to end cleanly. What ran before the dialog was made is never among it: a person
  /// was told that it stays.
  ///
  /// - Parameters:
  ///   - shown: The proposal a person has confirmed.
  ///   - confirming: The look taken when they did.
  ///   - after: What runs now.
  /// - Returns: The processes in the order they have started in.
  public static func startedMeanwhile(
    shown: CleanupProposal, confirming: Reading, after: Snapshot
  ) -> [ProcessRecord] {
    let family = Family(shown: shown, confirming: confirming, after: after)
    return after.processes.filter(family.isLeftOver)
      .sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
  }
}

/// Finds out who has started something, although most of those are gone by now.
private struct Family {
  private let shown: CleanupProposal
  private let confirming: Reading
  private let running: [Int32: ProcessRecord]
  /// What a person was shown and that has ended.
  private let ended: Set<ProcessRecord.Key>
  /// The process groups an engine is in. Whatever turns up there may be the engine's.
  private let engineGroups: Set<Int32>

  init(shown: CleanupProposal, confirming: Reading, after: Snapshot) {
    self.shown = shown
    self.confirming = confirming
    let running = Dictionary(
      after.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
    self.running = running
    ended = Set(
      shown.ending.map(\.id).filter { key in
        running[key.pid].map { $0.key != key || $0.isZombie } ?? true
      })
    let engines = Set(confirming.engines.map(\.engine.root))
    engineGroups = Set(
      confirming.snapshot.processes.filter { engines.contains($0.key) }.map(\.groupID))
  }

  func isLeftOver(_ process: ProcessRecord) -> Bool {
    guard !process.isZombie else { return false }
    // The one that decides is the first of those above it that ran before the dialog was made.
    var next = process
    var visited: Set<Int32> = []
    while isNew(next) {
      guard visited.insert(next.pid).inserted else { return false }
      guard let parent = parent(of: next) else { return isInGroupOfEnded(next) }
      next = parent
    }
    return ended.contains(next.key)
  }

  private func isNew(_ process: ProcessRecord) -> Bool { process.startedAt > shown.takenAt }

  /// Who has started a process, by the look taken before anything was ended. When a parent ends, the
  /// system hands its children to launchd, and then nothing tells any more.
  private func parent(of process: ProcessRecord) -> ProcessRecord? {
    // An engine hangs below nothing in there, whoever has started it.
    let tree = confirming.tree
    let parent =
      if tree.process(process.pid)?.key == process.key {
        tree.parent(of: process.pid)
      } else {
        running[process.parentPID] ?? tree.process(process.parentPID)
      }
    return parent.flatMap { $0.pid > 1 ? $0 : nil }
  }

  /// Whether a process whose parent is gone is in a group that something ended has led. One that
  /// leads its own has only got the number of that one.
  private func isInGroupOfEnded(_ process: ProcessRecord) -> Bool {
    process.groupID != process.pid && !engineGroups.contains(process.groupID)
      && ended.contains { $0.pid == process.groupID }
  }
}
