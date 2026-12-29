import AAMCore
import SwiftUI

/// What loaded this Mac over the last hours or days: a chart of its load, the programs that ran at
/// a time a person chooses in it, and what each program and Project used altogether.
struct HistoryView: View {
  @Environment(AppModel.self) private var model

  /// Says so as well when a window was minimized or hidden, which the phase of a scene does not.
  private static let windowsCoveredOrNot = NotificationCenter.default.publisher(
    for: NSWindow.didChangeOcclusionStateNotification)

  var body: some View {
    let history = model.history
    // Not a group: without anything in it there would be no view that the tasks belong to.
    ZStack {
      if history.state.isUnavailable {
        ContentUnavailableView {
          Label("No history", systemImage: MainSection.history.symbol)
        } description: {
          Text("The app cannot open its data, so there is no history.")
          if let problem = model.mac.storeProblem { StoreProblemText(problem: problem) }
        }
      } else if let reading = history.state.reading {
        HistoryContent(history: history, reading: reading)
      } else if history.isSlow {
        ProgressView("Reading…")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .toolbar { HistoryPickers(history: history) }
    .onAppear { history.isVisible = true }
    .onReceive(Self.windowsCoveredOrNot) { notification in
      guard let window = notification.object as? NSWindow, window.identifier?.rawValue == "main"
      else { return }
      history.isVisible = window.occlusionState.contains(.visible)
    }
    .task(id: history.question) { await history.keepReading() }
    .task(id: history.state.unanswered) { await history.readChoice() }
  }
}

/// Chooses what the chart is about.
private struct HistoryPickers: ToolbarContent {
  @Bindable var history: HistoryModel

  var body: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Picker("Resource", selection: $history.resource) {
        ForEach(Resource.allCases, id: \.self) { Text($0.label) }
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("history.resource")
    }
    ToolbarSpacer(.fixed, placement: .primaryAction)
    ToolbarItem(placement: .primaryAction) {
      Picker("Period", selection: $history.period) {
        ForEach(HistoryPeriod.allCases) { Text($0.label) }
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("history.period")
    }
  }
}

private struct HistoryContent: View {
  @Bindable var history: HistoryModel
  let reading: HistoryReading

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Group {
        if reading.load.course.isEmpty {
          NothingRecorded()
        } else {
          HStack(alignment: .top, spacing: 16) {
            HistoryChart(history: history, reading: reading)
              .frame(minWidth: 320)
            Divider()
            ChosenTimeView(
              time: history.state.chosen, resource: history.resource, mac: reading.mac,
              now: reading.interval.end
            )
            .frame(width: 300)
          }
        }
      }
      .frame(maxWidth: .infinity, minHeight: 200, maxHeight: 300)
      Picker("List", selection: $history.list) {
        ForEach(HistoryModel.List.allCases) { Text($0.rawValue) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier("history.list")
      Group {
        switch history.list {
        case .programs: ProgramTable(report: reading.programs, order: $history.order)
        case .projects: ProjectList(report: reading.projects)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
    }
    .padding(16)
  }
}

/// Stands where a part of the section has nothing to show. The others may have something: version
/// 0.1.1 recorded Sessions only.
struct NothingRecorded: View {
  var note = ""

  var body: some View {
    ContentUnavailableView(
      "Nothing recorded yet", systemImage: MainSection.history.symbol,
      description: Text(verbatim: "History is kept while the app is running." + note))
  }
}

/// What ran at the time that is chosen in the chart.
private struct ChosenTimeView: View {
  let time: ChosenTime?
  let resource: Resource
  let mac: MachineSize
  let now: Date

  var body: some View {
    if let time {
      let rows = time.rows(by: resource, on: mac)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: time.title(of: resource, now: now))
          .font(.headline)
          .monospacedDigit()
        if let detail = time.detail(of: resource, now: now) {
          Text(verbatim: Format.brokenBetweenParts(detail))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        if rows.isEmpty {
          Text(verbatim: time.emptyText(for: resource))
            .foregroundStyle(.secondary)
        } else {
          List(rows) { row in
            HStack {
              Text(verbatim: row.label)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.label)
              Spacer()
              Text(verbatim: row.text)
                .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
          }
          .listStyle(.plain)
          // Takes back the room a list leaves at its sides: the names stand under the title.
          .padding(.horizontal, -8)
          .accessibilityIdentifier("history.chosen")
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      Text("Click in the chart to see what ran then.")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}
