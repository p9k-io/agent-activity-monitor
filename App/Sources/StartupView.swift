import AAMCore
import SwiftUI

struct StartupView: View {
  @Environment(AppModel.self) private var model
  @State private var showsItems = false
  @State private var refresh = 0
  @State private var query = ""

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Picker("Startup view", selection: $showsItems) {
          Text("Login and load").tag(false)
          Text("Background items").tag(true)
        }
        .labelsHidden().pickerStyle(.segmented).fixedSize()
        Spacer()
        Button("Open Login Items", action: model.mac.elsewhere.openLoginItems)
          .accessibilityIdentifier("startup.loginItems")
        Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
          .accessibilityIdentifier("startup.refresh")
      }
      if showsItems {
        StartupItems(query: $query).id(refresh)
      } else {
        StartupHistory().id(refresh)
      }
    }
    .padding()
  }
}

private struct StartupHistory: View {
  @Environment(AppModel.self) private var model
  @State private var timeline: StartupTimeline?
  @State private var report: StartupReport?
  @State private var saved = true
  @State private var asOf: Date?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if let timeline, let asOf {
          HStack {
            Text("Boot to login: \(timeline.beforeLogin)").font(.headline)
            Spacer()
            Text("As of \(stamp(asOf))").foregroundStyle(.secondary)
          }
          Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 5) {
            event("System boot", timeline.boot, "Kernel boot time")
            event("Account login", timeline.consoleLogin, "Console record (utmpx)")
            event("Current Finder", timeline.finder, "Process start")
            event("Current Dock", timeline.dock, "Process start")
          }
          Text("Finder and Dock can restart. Password entry and desktop readiness are unknown.")
            .foregroundStyle(.secondary)
          if let steps = report?.current.nextSteps, !steps.isEmpty {
            Divider()
            Text("What to check").font(.headline)
              .accessibilityIdentifier("startup.recommendations")
            ForEach(steps, id: \.metric) { step in
              Text("\(step.leaderText). \(step.suggestion)")
            }
            Text("These programs led the recorded minutes. Timing alone can’t explain a delay.")
              .foregroundStyle(.secondary)
          }
          Divider()
          Text("First five minutes after login").font(.headline)
          if let report {
            if !saved {
              Text("Couldn’t record this startup. The comparison may be incomplete.")
            }
            Text(report.comparisonNote)
            if let changes = report.changes {
              StartupChangesView(changes: changes)
            } else {
              Text("No pair of background item lists available for this login.")
                .foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
              StartupColumn(title: "This login", load: report.current)
              if let previous = report.previous {
                StartupColumn(title: "Previous recorded boot", load: previous)
              }
            }
            Text(
              "Times are seconds after each login. Only whole clock minutes within five minutes count. A minute can contain just one reading. Gaps include time still to come."
            )
            .foregroundStyle(.secondary)
          } else {
            Text(timeline.consoleLogin == nil ? "Login time unknown." : "History unavailable.")
            if let problem = model.mac.storeProblem { Text(problem) }
          }
        } else {
          ProgressView("Reading startup times…")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
      .padding(.bottom)
    }
    .task(id: model.sample == nil ? nil : model.startupRecording) {
      guard let snapshot = model.sample?.observation.snapshot else { return }
      let recorded = await model.startupRecording?.value
      guard !Task.isCancelled else { return }
      let now = model.mac.now()
      let reading = await model.mac.startup.read(snapshot, at: now)
      guard !Task.isCancelled else { return }
      saved = recorded == .saved
      (timeline, report) = reading
      asOf = now
    }
  }

  private func event(_ name: String, _ event: StartupTimeline.Event?, _ source: String) -> some View
  {
    GridRow {
      Text(name)
      Text(event.map { stamp($0.time) } ?? "Unknown").monospacedDigit()
      if case .processStart(let pid) = event?.source {
        Text("Process start · PID \(pid.formatted(.number.grouping(.never)))")
      } else {
        Text(source)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct StartupColumn: View {
  let title: String
  let load: StartupLoad

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 5) {
        Text(stamp(load.login)).monospacedDigit()
        Text(load.firstLookNote)
        Text("History intervals (\(load.minutes.count) min): \(load.recordedRanges)")
        Text("Gaps (\(5 - load.minutes.count) min): \(load.missingRanges)")
        Divider()
        if let summary = load.summary {
          Text("Mean CPU across all cores: \(Format.cpu(summary.cpuPercent))")
          Text("Highest memory reading: \(Format.memory(summary.memoryUsed))")
          Text(
            "Disk: \(Format.startupDisk(summary.bytesRead)) read · \(Format.startupDisk(summary.bytesWritten)) written"
          )
          Divider()
          Text("Program data: \(load.programMinutes.count) of \(load.minutes.count) min")
          if load.nextSteps.isEmpty { Text("No measured program leaders") }
          ForEach(load.nextSteps, id: \.metric) { step in Text(step.leaderText) }
        } else {
          Text("No load readings available")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(4)
    } label: {
      Text(title).font(.headline)
    }
  }
}

private func stamp(_ date: Date) -> String {
  date.formatted(date: .abbreviated, time: .standard)
}

private struct StartupItems: View {
  @Environment(AppModel.self) private var model
  @Binding var query: String
  @State private var inventory: LaunchInventory?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      TextField("Search by label or property list path", text: $query)
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("startup.search")
      if let inventory {
        let rows = inventory.rows(matching: query)
        Text("\(rows.count) of \(inventory.rows.count) items · As of \(stamp(inventory.readAt))")
        if !inventory.unavailableSources.isEmpty {
          Text(
            "Incomplete sources: \(inventory.incompleteText). Some items or details may be missing."
          )
        }
        if rows.isEmpty {
          Text(inventory.emptyText)
          Spacer()
        } else {
          List(rows) { row in
            VStack(alignment: .leading, spacing: 4) {
              Text(row.label).font(.headline)
              Text(
                "\(row.domain == .person ? "Your account" : "System") · \(row.stateText) · Last exit: \(row.exitText)"
              )
              Text(
                "Started: \(row.startedAt.map(stamp) ?? "Unknown") · Triggers: \(row.triggerText)")
              Text("Sources: \(row.sourceText)").foregroundStyle(.secondary)
              if let file = row.item?.file { Text(file).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 5)
            .textSelection(.enabled)
            .accessibilityElement(children: .combine)
          }
        }
      } else {
        ProgressView("Reading background items…")
        Spacer()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .task { inventory = await model.mac.startup.items() }
  }

}
