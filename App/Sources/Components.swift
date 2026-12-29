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

/// A name in one line, whole for whoever points at it, with a sign when it runs slowly.
struct NameLine: View {
  let name: String
  /// Nil when all of it runs at full speed.
  let slowness: GroupProfile.Slowness?

  var body: some View {
    HStack(spacing: 5) {
      Text(verbatim: name)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(name)
      if let slowness { SlowedSign(slowness: slowness) }
    }
  }
}

/// Says that a person has slowed something down. Nobody could tell afterwards without it.
struct SlowedSign: View {
  /// A single process is slow as a whole. Of a group it can be a part, and then it says how much.
  var slowness = GroupProfile.Slowness.whole

  var body: some View {
    HStack(spacing: 3) {
      Image(systemName: "tortoise")
      if let numbers = slowness.numbers {
        Text(verbatim: numbers)
          .font(.callout)
          .fixedSize()
      }
    }
    .foregroundStyle(.secondary)
    .help(slowness.text)
    .accessibilityElement()
    .accessibilityLabel(slowness.text)
  }
}

/// How large a part of something is. The bar of the system looks the same from nothing to a twentieth,
/// and most of what there is to tell apart here is smaller than that.
struct PartBar: View {
  /// From 0 to 1.
  let length: Double
  let color: Color

  var body: some View {
    Filled(length: length)
      .fill(color)
      .background(.quaternary)
      .clipShape(.capsule)
      .frame(height: 6)
  }

  private nonisolated struct Filled: Shape {
    let length: Double

    func path(in rect: CGRect) -> Path {
      Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * length, height: rect.height))
    }
  }
}

extension View {
  /// The ground for something that belongs together.
  ///
  /// - Parameter isChosen: Whether it is the one a person has chosen among several.
  func cardBackground(isChosen: Bool = false) -> some View {
    background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
      .overlay {
        if isChosen {
          RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2)
        }
      }
      .contentShape(.rect)
  }

  /// The ground for something a person should see first.
  func warningBackground() -> some View {
    background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10).strokeBorder(.orange.opacity(0.4))
      }
  }
}
