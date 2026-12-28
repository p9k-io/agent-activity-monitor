import AAMCore
import SwiftUI

/// What ending something would come to, as a small label. The symbol and the word say it, so the
/// colour is never the only difference.
struct VerdictLabel: View {
  @Environment(\.colorScheme) private var colorScheme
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
    .background(kind.color.opacity(0.15), in: Capsule())
    .help(reason)
    .accessibilityElement()
    .accessibilityLabel(kind.label)
    .accessibilityHint(reason)
  }

  /// The colours of the system are too light for small words on a light ground.
  private var ink: Color {
    colorScheme == .dark ? kind.color : kind.color.mix(with: .black, by: 0.35)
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
