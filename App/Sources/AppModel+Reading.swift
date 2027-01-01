import AAMCore
import AAMPlatform
import Foundation

// What the views in the window read. It is what the window shows, and that can be hours old while
// nobody sees it. Whatever the app does goes by `newest`, and the panel in the menu bar shows
// `inPanel`.

extension AppModel {
  var sample: Sample? { shown?.sample }

  /// Whether the app knows more by now than the window shows, because nobody could see it.
  var isBehind: Bool { shown?.sample.takenAt != newest?.sample.takenAt }

  /// Words a Cleanup of what the window shows.
  var proposer: CleanupProposer? { shown?.proposer }

  /// The same for what the latest look has found. A view that reads it is not drawn again for that.
  var proposerNow: CleanupProposer? { newest?.proposer }

  var thermalState: ProcessInfo.ThermalState { shown?.thermalState ?? .nominal }

  var now: Date { sample?.takenAt ?? mac.now() }

  var sessions: [SessionInventory] {
    sample?.observation.inventory.projects.flatMap(\.sessions) ?? []
  }

  var findings: [StaleFinding] { sample?.findings ?? [] }

  /// The findings nothing speaks against. Empty as well until a look has found out.
  var canGo: [StaleFinding] { sample?.canGo ?? [] }

  /// The memory they hold.
  var canGoBytes: UInt64 { canGo.reduce(0) { $0 + $1.memoryBytes } }

  var pendingRequests: [CleanupRequest] { requests.filter { $0.status == .pending } }

  /// What the Cleanups of the last seven days came to.
  var cleanedUpLately: CleanupTotal {
    CleanupTotal(of: journal, since: now.addingTimeInterval(-7 * 24 * 3600))
  }

  /// Why nothing can be kept, dismissed or slowed down. Nil when it can.
  var cannotRemember: String? { mac.store == nil ? Slowdown.needsData : nil }

  func cpu(of processes: [AttributedProcess]) -> Double {
    guard let usage = sample?.usage else { return 0 }
    return processes.reduce(0) { $0 + usage.cpuPercent(of: $1.process.key) }
  }

  func cpu(of process: ProcessRecord) -> Double {
    sample?.usage.cpuPercent(of: process.key) ?? 0
  }

  /// Where a Session's terminal lives, when its Host could be told.
  func place(of session: SessionID) -> HostPlace? {
    sample?.observation.places[session]
  }
}

extension ProcessInfo.ThermalState {
  var label: String {
    switch self {
    case .nominal: "Cool"
    case .fair: "Warm"
    case .serious: "Hot"
    case .critical: "Very hot"
    @unknown default: "Unknown"
    }
  }
}
