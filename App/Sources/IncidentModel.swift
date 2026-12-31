import AAMCore
import AAMPlatform
import Foundation
import Observation

@Observable
final class IncidentModel {
  @ObservationIgnored var growthAlerts = GrowthAlerts()
  private static let ownUser = getuid()
  @ObservationIgnored private var history = IncidentHistory()
  private(set) var automatic: [HistoryEvent] = []
  private(set) var growing: [GrowingGroup] = []
  var marks: [HistoryEvent] = []
  var selected: HistoryEvent?
  private(set) var detail: [IncidentLook] = []

  func observe(_ sample: Sample) -> [GrowingGroup] {
    let snapshot = sample.observation.snapshot
    history.observe(
      at: sample.takenAt, awake: snapshot.awake, boot: sample.machine?.startedAt,
      machine: sample.machine, groups: sample.groups, overloadBeganAt: sample.overload?.beganAt,
      memory: GrowthMeasurements(
        tree: sample.observation.tree,
        ownUser: snapshot.hasReadOtherUsers ? 0 : Self.ownUser,
        hasReadOtherUsers: snapshot.hasReadOtherUsers))
    if automatic != history.events { automatic = history.events }
    if growing != history.growing { growing = history.growing }
    return history.growing
  }

  func open(_ event: HistoryEvent) {
    selected = event
    detail = history.recent.filter { $0.id >= event.last - 60 && $0.id <= event.last }
  }
}

extension AppModel {
  /// Shows what a notification was about.
  func show(_ destination: NotificationDestination) {
    section = destination.section.flatMap { MainSection(named: $0) } ?? .overview
    if section == .history {
      history.incidents.selected = nil
      history.list = .incidents
    }
    wantedEntry = destination.entry
    openWindow()
  }

  func observeIncidents(_ sample: Sample) async {
    let reports = history.incidents.observe(sample)
    guard
      history.incidents.growthAlerts.due(
        reports, at: sample.takenAt,
        enabled: settings.growthAlertEnabled && canNotify == true) != nil,
      let store = mac.store,
      (try? await store.aside { try $0.reserveGrowthAlert(at: sample.takenAt) }) == true,
      settings.growthAlertEnabled, canNotify == true
    else { return }
    mac.notifier.post(
      "See the last 15 minutes in History → Events & memory.",
      title: "Memory keeps growing", id: "memory-growth", opening: .history)
  }

  func readStalls() async {
    let now = mac.now()
    guard let marks = try? await mac.store?.aside({ try $0.stalls(now: now) }),
      !Task.isCancelled
    else { return }
    history.incidents.marks = marks
  }

  func markStall(at chosen: Date? = nil) async {
    let now = mac.now()
    let moment = chosen ?? now
    guard moment >= now - 30 * 86400, moment <= now else { return }
    history.incidents.open(HistoryEvent(.stall, at: moment))
    if await save({ try $0.markStall(at: moment, now: now) }) { await readStalls() }
  }
}
