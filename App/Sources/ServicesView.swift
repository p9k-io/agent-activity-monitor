import AAMCore
import SwiftUI

struct ServicesView: View {
  @Environment(AppModel.self) private var model
  @State private var query = ""
  @State private var refresh = 0
  @State private var reading: ServiceInventory?
  @State private var machineTime: Date?
  @State private var fileTime: Date?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        TextField("Search by name, manager, path or status", text: $query)
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("services.search")
        Button("Refresh", systemImage: "arrow.clockwise") {
          reading = nil
          refresh += 1
        }
        .disabled(reading == nil)
        .accessibilityIdentifier("services.refresh")
      }
      if let reading {
        let rows = reading.rows(matching: query)
        Text(
          "Showing \(rows.count) of \(reading.rows.count) · Registrations: \(stamp(reading.readAt)) · Machines: \(stamp(machineTime)) · Property lists: \(stamp(fileTime))"
        )
        .font(.callout)
        if !reading.unavailableSources.isEmpty {
          let names = reading.unavailableSources.map(\.rawValue).sorted().joined(separator: ", ")
          Label(
            "Incomplete sources: \(names). Some items or details may be missing.",
            systemImage: "info.circle"
          )
          .accessibilityIdentifier("services.partial")
        }
        Text(
          "Homebrew items come from launchd. Only running virtual machines are visible, including Docker Desktop’s machine. Individual containers aren’t listed."
        )
        .foregroundStyle(.secondary)
        if rows.isEmpty {
          ContentUnavailableView(
            reading.rows.isEmpty
              ? "No items visible from available sources" : "No matching services",
            systemImage: "server.rack"
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          List(rows) { row in
            ServiceLine(row: row)
          }
          .accessibilityIdentifier("services.list")
        }
      } else {
        ProgressView("Reading services…")
        Spacer()
      }
    }
    .padding()
    .task(id: request) {
      guard let sample = model.sample else { return }
      let result = await model.mac.services(sample)
      guard !Task.isCancelled else { return }
      machineTime = sample.takenAt
      fileTime = sample.facts.launch?.readAt
      reading = result
    }
  }

  /// The first look can arrive before the first reading of the property lists.
  private var request: Request {
    Request(
      refresh: refresh, ready: model.sample != nil, hasFiles: model.sample?.facts.launch != nil)
  }

  private struct Request: Equatable {
    let refresh: Int
    let ready: Bool
    let hasFiles: Bool
  }

  private func stamp(_ time: Date?) -> String {
    time?.formatted(date: .abbreviated, time: .standard) ?? "Unknown"
  }
}

private struct ServiceLine: View {
  let row: ServiceInventory.Row

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: row.title).font(.headline)
        Spacer()
        Text(verbatim: row.managerText).foregroundStyle(.secondary)
      }
      if let machine = row.machine, let key = machine.processes.first {
        Text("Virtual machine · PID \(String(key.pid)) · Started \(key.startedAt.formatted())")
        if let holder = machine.holder {
          Text("Held by PID \(String(holder.pid)) · Started \(holder.startedAt.formatted())")
          if let label = row.holderLabel { Text("Background item: \(label)") }
        }
      }
      if let job = row.launch {
        let domain = job.domain == .person ? "Your account" : "System"
        Text("\(domain) · \(job.stateText) · \(job.sourceText)")
        if job.label != row.title { Text(verbatim: job.label) }
        Text("Configured triggers: \(row.triggerText)")
        if let item = job.item {
          Text(verbatim: item.file).foregroundStyle(.secondary)
          if let program = item.program {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
              if row.target == .missing {
                Image(systemName: "exclamationmark.triangle.fill")
                  .foregroundStyle(.orange)
                  .accessibilityHidden(true)
              }
              Text("Program: \(program) · \(row.target.rawValue)")
                .foregroundStyle(row.target == .missing ? Color.primary : Color.secondary)
            }
          } else {
            Text("Program path unknown").foregroundStyle(.secondary)
          }
        }
      } else {
        Text("Source: process table · Start reason unknown")
      }
      Text("Restart: \(row.restartText)")
    }
    .padding(.vertical, 5)
    .textSelection(.enabled)
    .accessibilityElement(children: .combine)
  }
}
