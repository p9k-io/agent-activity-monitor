import AAMCore
import AppKit
import Charts
import SwiftUI

/// The load of the whole Mac over a period, with its starts and its overloads. A click or the
/// arrow keys choose a time in it.
struct HistoryChart: View {
  let history: HistoryModel
  let reading: HistoryReading

  /// How wide the part is that the course is drawn in.
  @State private var width = 600.0
  @FocusState private var hasFocus: Bool
  /// Whether a click gave it the focus. Only who came with the keyboard has to be shown where it
  /// is.
  @State private var wasClicked = false

  /// How many points away something narrow can be chosen from.
  private static let reach = 6.0
  /// Room above the scale, where the labels of the starts stand.
  private static let headroom = 1.1

  var body: some View {
    let resource = history.resource
    let scale = reading.load.scale(of: resource, on: reading.mac)
    let times = reading.period.marks(in: reading.interval, margin: time(of: 10))
    VStack(alignment: .leading, spacing: 8) {
      let lines = reading.load.curves(of: resource, in: reading.interval)
      Chart {
        areas(under: lines)
        overloads(upTo: scale.top)
        course(along: lines)
        starts
        chosen(of: resource)
      }
      .chartXScale(domain: reading.interval.start...reading.interval.end)
      .chartYScale(domain: 0...scale.top * Self.headroom)
      .chartXAxis {
        // Aligned, a label stands under its time and not beside it.
        AxisMarks(preset: .aligned, values: times.map(\.moment)) { mark in
          AxisValueLabel { Text(verbatim: times[mark.index].label) }
        }
      }
      .chartYAxis {
        AxisMarks(position: .trailing, values: scale.marks) { mark in
          AxisGridLine()
          AxisValueLabel { Text(verbatim: scale.label(for: scale.marks[mark.index])) }
        }
      }
      .chartPlotStyle { plot in
        plot.onGeometryChange(for: Double.self) {
          $0.size.width
        } action: {
          width = max(1, $0)
        }
      }
      .chartGesture { chart in
        // Not a tap: that gives up on who holds the button down for longer than a moment.
        DragGesture(minimumDistance: 0).onEnded { click in
          wasClicked = true
          // Who lets go beside the chart has thought better of it.
          guard let moment = chart.value(atX: click.location.x, as: Date.self),
            reading.interval.contains(moment)
          else { return }
          history.choose(at: moment, within: time(of: Self.reach))
        }
      }
      .contentShape(.focusEffect, .rect(cornerRadius: 6).inset(by: -5))
      .focusable(interactions: .edit)
      .focusEffectDisabled(wasClicked)
      .focused($hasFocus)
      .onChange(of: hasFocus) {
        // It comes when the button goes down, before the click is over.
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp: wasClicked = hasFocus
        case .keyDown: wasClicked = false
        // The window went behind another one or came back.
        default: break
        }
      }
      .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
        history.choose(press.key == .leftArrow ? .previous : .next)
        return .handled
      }
      .onKeyPress(.escape) {
        guard history.state.choice != nil else { return .ignored }
        history.chooseNothing()
        return .handled
      }
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isImage)
      .accessibilityLabel(
        reading.load.sentence(about: resource, over: reading.period, now: reading.interval.end)
      )
      .accessibilityValue(
        history.state.chosen?.title(of: resource, now: reading.interval.end) ?? ""
      )
      .accessibilityAdjustableAction { direction in
        history.choose(direction == .decrement ? .previous : .next)
      }
      .accessibilityIdentifier("history.chart")
      legend
    }
  }

  /// The time that so many points stand for.
  private func time(of points: Double) -> TimeInterval {
    points / width * reading.interval.duration
  }

  // MARK: What is drawn

  /// Nothing is drawn from one line to the next: there the Mac slept, or nobody watched it.
  @ChartContentBuilder private func areas(under lines: [[LoadHistory.Point]]) -> some ChartContent {
    ForEach(Array(lines.enumerated()), id: \.offset) { run, line in
      ForEach(line, id: \.moment) { point in
        AreaMark(
          x: .value("Time", point.moment), y: .value("Load", point.amount),
          series: .value("Run", run), stacking: .unstacked)
      }
    }
    .foregroundStyle(.blue.opacity(0.2))
  }

  @ChartContentBuilder private func course(along lines: [[LoadHistory.Point]]) -> some ChartContent
  {
    ForEach(Array(lines.enumerated()), id: \.offset) { run, line in
      ForEach(line, id: \.moment) { point in
        LineMark(
          x: .value("Time", point.moment), y: .value("Load", point.amount),
          series: .value("Run", run))
      }
    }
    .foregroundStyle(.blue)
    .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
  }

  @ChartContentBuilder private func overloads(upTo top: Double) -> some ChartContent {
    let bands = reading.load.bands(in: reading.interval, atLeast: time(of: 2))
    ForEach(bands, id: \.start) { band in
      RectangleMark(
        xStart: .value("From", band.start), xEnd: .value("To", band.end),
        yStart: .value("Bottom", 0), yEnd: .value("Top", top)
      )
      .foregroundStyle(.orange)
    }
  }

  @ChartContentBuilder private var starts: some ChartContent {
    let labels = startLabels
    ForEach(labels, id: \.start) { label in
      RuleMark(x: .value("Start", label.start))
        .foregroundStyle(Color.secondary)
        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        .annotation(
          position: label.side == .left ? .leading : .trailing, alignment: .top, spacing: 4
        ) {
          if label.side != nil {
            Text(verbatim: label.text)
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
    }
  }

  @ChartContentBuilder private func chosen(of resource: Resource) -> some ChartContent {
    if let choice = history.state.choice {
      let mark = reading.load.mark(for: choice, of: resource, in: reading.interval)
      RuleMark(x: .value("Chosen", mark.moment))
        .foregroundStyle(Color.primary)
        .lineStyle(StrokeStyle(lineWidth: 1))
      if let amount = mark.amount {
        PointMark(x: .value("Chosen", mark.moment), y: .value("Load", amount))
          .symbol {
            Circle()
              .fill(.background)
              .stroke(Color.primary, lineWidth: 1.5)
              .frame(width: 8, height: 8)
          }
      }
    }
  }

  private struct StartLabel {
    let start: Date
    let text: String
    /// Nil when there is no room for it.
    let side: LabelSide?
  }

  private var startLabels: [StartLabel] {
    let starts = reading.load.starts
    let texts = starts.map { LoadHistory.startLabel($0, now: reading.interval.end) }
    let font = NSFont.preferredFont(forTextStyle: .caption1)
    let sides = LabelSide.sides(
      of: starts.map {
        $0.timeIntervalSince(reading.interval.start) / reading.interval.duration * width
      },
      widths: texts.map {
        NSAttributedString(string: $0, attributes: [.font: font]).size().width.rounded(.up) + 8
      }, in: width)
    return zip(starts, zip(texts, sides)).map { start, label in
      StartLabel(start: start, text: label.0, side: label.1)
    }
  }

  /// Colour alone does not say what it stands for.
  private var legend: some View {
    HStack(spacing: 5) {
      if !reading.load.overloads.isEmpty {
        RoundedRectangle(cornerRadius: 2)
          .fill(.orange)
          .frame(width: 10, height: 10)
        Text("Overloaded")
      }
      Spacer()
      if history.isSlow {
        ProgressView()
          .controlSize(.mini)
        Text("Reading…")
      }
    }
    .font(.caption)
    .foregroundStyle(.secondary)
    .frame(height: 14)
    .accessibilityHidden(!history.isSlow)
  }
}
