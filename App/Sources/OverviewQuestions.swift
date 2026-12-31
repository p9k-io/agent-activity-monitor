import AAMCore
import AAMPlatform
import SwiftUI

struct OverviewQuestions: View {
  @State private var explain = false
  @State private var applications = false

  var body: some View {
    HStack {
      Button("Why was my Mac slow?", systemImage: "waveform.path.ecg") { explain = true }
        .accessibilityIdentifier("overview.explain")
        .sheet(isPresented: $explain) { RecentLoadView() }
      Button("Application totals", systemImage: "app.dashed") { applications = true }
        .accessibilityIdentifier("overview.applications")
        .sheet(isPresented: $applications) { ApplicationTotalsView() }
    }
  }
}

private struct RecentLoadView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var report: RecentLoad?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let report {
        Text(report.headline).font(.title2.bold())
        Text(Format.period(report.period, now: report.period.end)).font(.headline)
        if report.missingMinutes > 0 {
          Text("Missing minutes: \(report.missingMinutes) of 10. Only recorded minutes count.")
          if report.measurements != nil {
            Text(
              report.gaps.map { Format.period($0, now: report.period.end) }.joined(separator: ", ")
            )
            .foregroundStyle(.secondary)
          }
        }
        if report.restarted { Text("The Mac restarted during this period.") }
        if let step = report.measurements {
          measurements(step, report)
        } else {
          Text("No readings for this period. Check History after the next few minutes.")
        }
      } else {
        ProgressView("Reading the last ten minutes…")
      }
      Divider()
      current
      HStack {
        Button("Show Processes") {
          dismiss()
          model.showInProcesses(searching: "")
        }
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }
    .monospacedDigit()
    .padding(22)
    .frame(width: 610, alignment: .leading)
    .task { report = await model.history.recentLoad() }
  }

  @ViewBuilder private func measurements(_ step: LoadHistory.Step, _ report: RecentLoad)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      Text(
        "CPU · \(Format.cpu(step.cpuPercent)) of all cores on average · \(Format.cpu(step.peakCPUPercent)) peak"
      )
      Text(
        "Memory · \(Format.memory(step.memoryUsed)) peak at minute ends · pressure: \(step.pressure.label)"
      )
      if let first = report.swapStart, let last = report.swapEnd {
        Text(
          "Swap · \(Format.memory(first)) → \(Format.memory(last)) · peak \(Format.memory(step.swapUsed))"
        )
      } else {
        Text("Swap trend unknown · highest reading \(Format.memory(step.swapUsed))")
      }
      Text(
        "Disk · \(Format.rate(step.readPerSecond)) read · \(Format.rate(step.writtenPerSecond)) written on average"
      )
    }
    Text("Largest named programs").font(.headline)
    VStack(alignment: .leading, spacing: 5) {
      Text(
        "CPU time · "
          + (report.cpu.map { "\($0.label) · \(Format.cpuTime($0.cpuSeconds))" } ?? "unknown"))
      Text(
        "Peak memory · "
          + (report.memory.map { "\($0.label) · \(Format.memory($0.peakMemoryBytes))" } ?? "unknown")
      )
      Text(
        "Disk traffic · "
          + (report.disk.map {
            "\($0.label) · \(Format.traffic($0.bytesRead)) read · \(Format.traffic($0.bytesWritten)) written"
          } ?? "unknown"))
    }
    Text(
      "Minutes may be partial. Some work cannot be traced. Disk traffic alone does not establish a bottleneck."
    )
    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var current: some View {
    if let sample = model.sample,
      let bytes = RecentLoad.eligibleBytes(sample.canGo, profiles: sample.profiles)
    {
      Text(
        "Can go at \(sample.takenAt.formatted(date: .omitted, time: .standard)) · \(Format.memory(bytes)) held"
      )
      .font(.headline)
      if bytes > 0 {
        Text("Cleanup may return less. Review what can go before ending anything.")
        Button("Review Cleanup") {
          dismiss()
          model.section = .cleanup
        }
      } else {
        Text("Check which programs are still busy in Processes.")
      }
    } else {
      Text("Cleanup estimate unknown. Check current usage in Processes.")
    }
  }
}

private struct ApplicationTotalsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var totals: ApplicationTotals?
  @State private var takenAt: Date?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Application totals").font(.title2.bold())
      Text(
        "CPU is in percent of one core. Disk includes reads and writes. These totals do not change what Cleanup ends."
      )
      .fixedSize(horizontal: false, vertical: true)
      if let totals, let takenAt {
        Text(
          "Snapshot at \(takenAt.formatted(date: .abbreviated, time: .standard)) · largest memory first"
        )
        .foregroundStyle(.secondary)
        HStack {
          Text("Application or process")
          Spacer()
          Text("CPU").frame(width: 95, alignment: .trailing)
          Text("Memory").frame(width: 105, alignment: .trailing)
          Text("Disk").frame(width: 110, alignment: .trailing)
        }
        .padding(.trailing, 10)
        .font(.caption.bold())
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10) {
            if totals.applications.isEmpty { Text("No applications identified.") }
            ForEach(totals.applications) { app in
              DisclosureGroup {
                Text("\(app.id.path) · User \(app.id.user)").foregroundStyle(.secondary)
                members(app.members)
              } label: {
                row(app.name, app.cpuText, app.diskText, app.memoryBytes).fontWeight(.semibold)
              }
              Divider()
            }
            DisclosureGroup(
              "Other processes, including shared and uncertain services (\(totals.separate.count))"
            ) {
              members(totals.separate)
            }
          }
          .padding(.trailing, 10)
        }
      } else {
        ProgressView("Waiting for a complete look…").frame(maxHeight: .infinity)
      }
      Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(22)
    .frame(width: 700, height: 510)
    .task(id: model.sample?.canGo != nil) {
      guard totals == nil, let sample = model.sample, sample.canGo != nil else { return }
      let result = await Self.read(sample, demo: isDemo)
      guard !Task.isCancelled else { return }
      takenAt = sample.takenAt
      totals = result
    }
  }

  private var isDemo: Bool {
    #if DEBUG
      model.mac.control is DemoMac
    #else
      false
    #endif
  }

  @concurrent
  nonisolated private static func read(_ sample: Sample, demo: Bool) async -> ApplicationTotals {
    let evidence: WebKitEvidence
    #if DEBUG
      if demo {
        var fixture = WebKitEvidence()
        for profile in sample.profiles {
          switch profile.id.pid {
          case 100_010: fixture.bundles[profile.id] = "com.example.terminal"
          case 100_035, 100_036: fixture.storage[profile.id] = "com.example.terminal"
          default: break
          }
        }
        evidence = fixture
      } else {
        evidence = OverviewWebKit.evidence(for: sample)
      }
    #else
      evidence = OverviewWebKit.evidence(for: sample)
    #endif
    return ApplicationTotals(
      profiles: sample.profiles, inducedLoad: sample.facts.inducedLoad, catalog: sample.catalog,
      usage: sample.usage, webKit: evidence)
  }

  private func members(_ members: [ApplicationTotals.Member]) -> some View {
    LazyVStack(alignment: .leading, spacing: 8) {
      ForEach(members) { member in
        VStack(alignment: .leading) {
          row(member.name, member.cpuText, member.diskText, member.memoryBytes)
          Text("PID \(String(member.id.pid)) · \(member.evidence)").font(.caption).foregroundStyle(
            .secondary)
        }
      }
    }
  }

  private func row(_ name: String, _ cpu: String, _ disk: String, _ memory: UInt64) -> some View {
    HStack {
      Text(name).lineLimit(1).help(name)
      Spacer()
      Text(cpu).frame(width: 95, alignment: .trailing)
      Text(Format.memory(memory)).frame(width: 105, alignment: .trailing)
      Text(disk).frame(width: 110, alignment: .trailing)
    }
    .monospacedDigit()
  }
}
