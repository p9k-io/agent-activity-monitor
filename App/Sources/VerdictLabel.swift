import AAMCore
import SwiftUI

/// What ending something would come to, as a small label. The symbol and the word say it, so the
/// colour is never the only difference.
struct VerdictLabel: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.backgroundProminence) private var prominence
  let kind: Verdict.Kind
  /// Why, for whoever points at it.
  var reason = ""

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: kind.symbol)
      Text(kind.label)
    }
    .font(.caption)
    .lineLimit(1)
    .fixedSize()
    .padding(.horizontal, 7)
    .padding(.vertical, 2)
    .foregroundStyle(ink)
    .background(ground, in: Capsule())
    .help(reason)
    .accessibilityElement()
    .accessibilityLabel(kind.label)
    .accessibilityHint(reason)
  }

  /// Whether it is on the line a person has chosen in the window they work in. That line has the
  /// accent colour of the system, in which the colour of a Verdict can get lost.
  private var isOnAccent: Bool { prominence == .increased }

  /// The colours of the system are too light for small words on a light ground.
  private var ink: Color {
    if isOnAccent { return .white }
    return colorScheme == .dark ? kind.color : kind.color.mix(with: .black, by: 0.35)
  }

  /// Darker than any accent colour, so that white words can be read on all of them.
  private var ground: Color {
    isOnAccent ? .black.opacity(0.2) : kind.color.opacity(0.15)
  }
}

extension Verdict.Kind {
  var symbol: String {
    switch self {
    case .canGo: "checkmark.circle"
    case .yourCall: "person.crop.circle.badge.questionmark"
    case .inUse: "bolt.circle"
    case .comesBack: "arrow.clockwise.circle"
    case .leaveIt: "lock.circle"
    }
  }

  var color: Color {
    switch self {
    case .canGo: .green
    case .yourCall: .blue
    case .inUse: .orange
    case .comesBack: .purple
    case .leaveIt: .gray
    }
  }
}
