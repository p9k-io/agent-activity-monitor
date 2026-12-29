import AAMCore
import SwiftUI

/// How much of one resource the Mac uses, and how the last ten minutes went. A click lists the
/// programs by it.
struct ResourceTile: View {
  @Environment(AppModel.self) private var model
  let resource: Resource

  private var isChosen: Bool { model.overview.resource == resource }

  var body: some View {
    let machine = model.sample?.machine
    let detail = machine?.detail(of: resource, heat: model.thermalState.label) ?? "Measuring…"
    Button {
      model.overview.resource = resource
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .bottom, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text(resource.label)
              .font(.callout)
              .foregroundStyle(.secondary)
            Text(verbatim: machine?.valueText(of: resource) ?? "–")
              .font(.title.weight(.semibold))
              .fixedSize()
          }
          CourseLine(
            course: LoadCourse(of: resource, in: model.sample?.recent ?? []),
            color: isChosen ? .accentColor : .secondary
          )
          .frame(maxWidth: 150, maxHeight: 36)
          .frame(maxWidth: .infinity, alignment: .trailing)
        }
        Text(verbatim: detail)
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(detail)
      }
      .monospacedDigit()
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .cardBackground(isChosen: isChosen)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(resource.label) \(machine?.valueText(of: resource) ?? "")")
    .accessibilityValue("\(detail). \(resource.courseText(model.sample?.recent ?? [])).")
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier("overview.tile.\(resource.rawValue)")
  }
}

/// A line without a scale: it says whether it went up or down, and the tile says how much it is.
/// It has nothing a chart is needed for, and a chart would take longer to draw than all the rest.
private struct CourseLine: View {
  let course: LoadCourse
  let color: Color

  var body: some View {
    ZStack {
      CourseShape(course: course, isClosed: true)
        .fill(color.opacity(0.2))
      CourseShape(course: course, isClosed: false)
        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    }
    .accessibilityHidden(true)
  }
}

private nonisolated struct CourseShape: Shape {
  let course: LoadCourse
  /// Whether it goes back along the bottom, so that it can be filled.
  let isClosed: Bool

  func path(in rect: CGRect) -> Path {
    func x(_ point: LoadHistory.Point) -> CGFloat {
      let passed = point.moment.timeIntervalSince(course.period.start)
      return rect.minX + rect.width * passed / course.period.duration
    }
    var path = Path()
    for line in course.lines {
      guard let first = line.first, let last = line.last else { continue }
      path.addLines(
        line.map { CGPoint(x: x($0), y: rect.maxY - rect.height * $0.amount / course.top) })
      if isClosed {
        path.addLine(to: CGPoint(x: x(last), y: rect.maxY))
        path.addLine(to: CGPoint(x: x(first), y: rect.maxY))
        path.closeSubpath()
      }
    }
    return path
  }
}
