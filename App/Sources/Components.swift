import AAMCore
import SwiftUI

/// A Session's state as a small coloured label.
struct StateBadge: View {
  let state: SessionState

  var body: some View {
    Text(state.label)
      .font(.caption)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(color.opacity(0.18), in: Capsule())
      .foregroundStyle(color)
  }

  private var color: Color {
    switch state {
    case .working: .green
    case .waiting: .orange
    case .background: .blue
    case .idle, .unknown: .secondary
    }
  }
}

/// A number with its caption, for the summary at the top of the overview.
struct Tile: View {
  let title: String
  let value: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(value)
        .font(.title2.weight(.semibold))
        .monospacedDigit()
      Text(detail)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
  }
}

extension LoadGroup {
  /// Whom it belongs to, in a few words.
  var ownerLabel: String {
    guard let project else { return "Not from a Session" }
    if case .session(let id) = kind { return "\(id.harness.label) in \(project.name)" }
    return "Project \(project.name)"
  }
}

extension Session {
  func lastActive(now: Date) -> String {
    if state == .working { return "now" }
    guard let lastActivityAt else { return "–" }
    return "\(Format.span(from: lastActivityAt, to: now)) ago"
  }
}

extension StaleFinding.Kind {
  /// The kind as a heading over several findings.
  var heading: String {
    switch self {
    case .idleSession: "Idle sessions"
    case .ownerlessLeftover: "Ownerless leftovers"
    case .forgottenInducedLoad: "Forgotten induced load"
    case .idleDevServer: "Idle dev servers"
    case .idleHelper: "Idle helpers"
    }
  }
}
