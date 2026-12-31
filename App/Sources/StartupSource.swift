import AAMCore
import AAMPlatform
import Foundation

nonisolated struct StartupSource: Sendable {
  let record: (@Sendable (Snapshot, Date) -> StartupRecording)?
  let timeline: @Sendable (Snapshot) -> StartupTimeline
  let report: @Sendable (StartupTimeline, Date) throws -> StartupReport?
  let inventory: @Sendable () -> LaunchInventory
  var claim: (@Sendable (StartupTimeline) throws -> Bool)?

  static func system(_ store: Store?) -> Self {
    Self(
      record: { snapshot, firstLook in
        guard let store else { return .unavailable }
        let timeline = SystemStartup.timeline(in: snapshot)
        guard timeline.consoleLogin != nil else { return .waitingForLogin }
        guard timeline.boot != nil else { return .unavailable }
        do {
          try store.recordStartup(timeline, at: firstLook)
          try store.recordStartupItems(timeline, in: snapshot)
          return .saved
        } catch { return .unavailable }
      },
      timeline: SystemStartup.timeline,
      report: { timeline, now in try store?.startupReport(for: timeline, at: now) },
      inventory: { LaunchdItems(tool: LaunchdItems.inventoryList).inventory() },
      claim: { try store?.claimStartupNotification(for: $0, enabled: true) ?? false })
  }

  func recording(_ snapshot: Snapshot, firstLook: Date) -> Task<StartupRecording, Never> {
    Task.detached { record?(snapshot, firstLook) ?? .saved }
  }

  @concurrent func read(_ snapshot: Snapshot, at now: Date) async -> (
    StartupTimeline, StartupReport?
  ) {
    let events = timeline(snapshot)
    return (events, try? report(events, now))
  }

  @concurrent func items() async -> LaunchInventory { inventory() }

  @concurrent func reserve(_ timeline: StartupTimeline) async -> Bool {
    (try? claim?(timeline)) == true
  }
}
