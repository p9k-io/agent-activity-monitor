import AAMCore
import SwiftUI

/// What each program used over the whole period.
struct ProgramTable: View {
  let report: ProgramReport
  @Binding var order: [ProgramOrder]

  var body: some View {
    if let summary = report.summary {
      VStack(alignment: .leading, spacing: 12) {
        Table(report.programs.sorted(using: order), sortOrder: $order) {
          TableColumn("Program") { program in
            Text(verbatim: program.label)
              .lineLimit(1)
              .truncationMode(.middle)
              .help(program.label)
          }
          TableColumn("CPU time", sortUsing: ProgramOrder(by: .cpuTime)) { program in
            Text(verbatim: Format.cpuTime(program.cpuSeconds))
              .monospacedDigit()
          }
          .width(min: 80, ideal: 140)
          .alignment(.trailing)
          TableColumn("Peak memory", sortUsing: ProgramOrder(by: .peakMemory)) { program in
            Text(
              verbatim: program.peakMemoryBytes > 0 ? Format.memory(program.peakMemoryBytes) : "–"
            )
            .monospacedDigit()
          }
          .width(min: 90, ideal: 140)
          .alignment(.trailing)
          TableColumn("Written", sortUsing: ProgramOrder(by: .bytesWritten)) { program in
            Text(verbatim: Format.traffic(program.bytesWritten))
              .monospacedDigit()
          }
          .width(min: 80, ideal: 140)
          .alignment(.trailing)
        }
        .accessibilityIdentifier("history.programs")
        Text(verbatim: summary)
          .foregroundStyle(.secondary)
      }
    } else {
      NothingRecorded()
    }
  }
}

/// Where CPU time went, per Project and Session.
struct ProjectList: View {
  let report: UsageReport

  var body: some View {
    if report.rows.isEmpty {
      NothingRecorded(note: " What uses less than 1 % of one core is not counted.")
    } else {
      let heaviest = report.rows.map(\.cpuSeconds).max() ?? 1
      VStack(alignment: .leading, spacing: 12) {
        List {
          ForEach(report.projects) { project in
            Section {
              ForEach(report.rows.filter { $0.project == project.project }) { row in
                ReportRow(row: row, heaviest: heaviest)
              }
            } header: {
              HStack {
                Text(verbatim: project.project.name)
                  .font(.headline)
                Spacer()
                Text(Format.cpuTime(project.cpuSeconds))
                  .monospacedDigit()
              }
            }
          }
        }
        .accessibilityIdentifier("history.projects")
        Text("\(Format.cpuTime(report.cpuSeconds)) of CPU time")
          .foregroundStyle(.secondary)
      }
    }
  }
}

private struct ReportRow: View {
  let row: UsageReport.Row
  let heaviest: Double

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: row.title)
          .lineLimit(1)
        Text(verbatim: detail)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer()
      PartBar(length: row.cpuSeconds / max(heaviest, 1), color: .accentColor)
        .frame(width: 160)
        .accessibilityHidden(true)
      Text(Format.cpuTime(row.cpuSeconds))
        .monospacedDigit()
        .frame(width: 80, alignment: .trailing)
      Text(row.peakMemoryBytes > 0 ? Format.memory(row.peakMemoryBytes) : "–")
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(width: 90, alignment: .trailing)
    }
  }

  /// What the CPU time went on, the two largest shares.
  private var detail: String {
    row.byKind.prefix(2)
      .map { "\($0.kind.label) \(Format.cpuTime($0.cpuSeconds))" }
      .joined(separator: " · ")
  }
}
