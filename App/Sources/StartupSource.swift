import AAMCore
import AAMPlatform
import Foundation

nonisolated struct StartupSource: Sendable {
  let record: (@Sendable (Snapshot) -> Bool)?
  let timeline: @Sendable (Snapshot) -> StartupTimeline
  let report: @Sendable (StartupTimeline, Date) throws -> StartupReport?
  let inventory: @Sendable () -> LaunchInventory

  static func system(_ store: Store?) -> Self {
    Self(
      record: { snapshot in
        guard let store else { return false }
        let timeline = SystemStartup.timeline(in: snapshot)
        do {
          try store.recordStartup(timeline, at: snapshot.takenAt)
          return timeline.boot != nil && timeline.consoleLogin != nil
        } catch { return false }
      },
      timeline: SystemStartup.timeline,
      report: { timeline, now in try store?.startupReport(for: timeline, at: now) },
      inventory: { LaunchdItems().inventory() })
  }

  @concurrent func read(_ snapshot: Snapshot, at now: Date) async -> (
    StartupTimeline, StartupReport?
  ) {
    let events = timeline(snapshot)
    return (events, try? report(events, now))
  }

  @concurrent func items() async -> LaunchInventory { inventory() }
}
