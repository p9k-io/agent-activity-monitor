import AAMCore
import ArgumentParser
import Foundation

// Human-readable output. The JSON output is the stable one; this may change freely.

/// Lays rows out in left-aligned columns, as wide as their widest cell. A cell can hold any name,
/// and stays in its place whatever that is.
func columns(_ header: [String], _ rows: [[String]]) -> String {
  let lines = ([header] + rows).map { $0.map(ShellText.printable) }
  let widths = header.indices.map { column in lines.map { $0[column].count }.max() ?? 0 }
  return lines.map { cells in
    zip(cells, widths).enumerated().map { place, cell in
      place == cells.count - 1 ? cell.0 : cell.0.padded(to: cell.1)
    }
    .joined(separator: "  ")
  }
  .joined(separator: "\n")
}

extension String {
  /// The text with as many spaces after it as it takes to be this wide.
  func padded(to width: Int) -> String {
    self + String(repeating: " ", count: max(0, width - count))
  }
}

/// Prints what a person reads. Every line of it shows what it is and controls nothing, whatever
/// names there are in it. Here a line break in a name looks like any other, so whoever puts lines
/// together makes each of them printable first.
func printText(_ text: String) {
  print(
    text.split(separator: "\n", omittingEmptySubsequences: false)
      .map { ShellText.printable(String($0)) }.joined(separator: "\n"))
}

/// Tells whoever has started `aam` something that is no part of the answer.
func complain(_ text: String) {
  FileHandle.standardError.write(Data("aam: \(ShellText.printable(text))\n".utf8))
}

/// Tells why there is no answer. Throw what it returns, and `aam` ends with 1.
func failure(_ reason: String) -> ExitCode {
  complain(reason)
  return ExitCode(1)
}

/// Memory, or a dash when it is not known.
func memory(_ bytes: UInt64?) -> String {
  bytes.map(Format.memory) ?? "–"
}

/// The most memory something held, out of the history. 0 stands there for what nobody has measured:
/// whatever runs holds some.
func measured(_ bytes: UInt64) -> UInt64? { bytes > 0 ? bytes : nil }

/// How long ago `date` was, or a dash when it is not known.
func age(of date: Date?, now: Date) -> String {
  date.map { Format.span(from: $0, to: now) } ?? "–"
}

extension SessionsReport {
  func table(now: Date) -> String {
    columns(
      ["PROJECT", "HARNESS", "STATE", "LAST ACTIVE", "PROCS", "MEMORY", "TITLE"],
      sessions.map { row in
        [
          row.project, row.harness, row.state,
          row.state == "working" ? "now" : age(of: row.lastActivityAt, now: now),
          String(row.processCount), memory(row.memoryBytes), row.title ?? "–",
        ]
      })
  }
}

extension ProcessesReport {
  var text: String {
    var lines: [String] = []
    for project in projects {
      lines.append(ShellText.printable("\(project.name)  \(project.root)"))
      for detail in project.sessions {
        let session = detail.session
        lines.append(
          ShellText.printable(
            "  \(session.harness)  \(session.state)  \(session.title ?? session.id)"))
        lines.append(Self.table(detail.processes))
      }
      if !project.loose.isEmpty {
        lines.append("  in no Session")
        lines.append(Self.table(project.loose))
      }
    }
    for engine in engines {
      lines.append(engine.title)
      lines.append(Self.table(engine.processes))
    }
    if let unattributed {
      lines.append("unattributed")
      let rows = unattributed.map { ["    \($0.pid)", $0.program, memory($0.memoryBytes)] }
      lines.append(columns(["    PID", "NAME", "MEMORY"], rows))
    } else {
      lines.append("\(unattributedCount) processes belong to no Session (--all lists them)")
    }
    return lines.joined(separator: "\n")
  }

  private static func table(_ processes: [ProcessRow]) -> String {
    let rows = processes.map { process in
      ["    \(process.pid)", process.evidence ?? "–", process.label, memory(process.memoryBytes)]
    }
    return columns(["    PID", "EVIDENCE", "NAME", "MEMORY"], rows)
  }
}

extension ProcessRow {
  /// What a person calls it, with what they have to know about it.
  fileprivate var label: String {
    let notes = [
      (isZombie, "zombie"), (isOrphan == true, "left behind"),
      (isOwnerUnknown == true, "Session unknown"),
    ]
    .filter(\.0).map(\.1)
    return notes.isEmpty ? program : "\(program) (\(notes.joined(separator: ", ")))"
  }
}

extension CulpritsReport {
  var table: String {
    columns(
      ["CPU %", "MEMORY", "PROCS", "WHAT", "BELONGS TO"],
      culprits.map { row in
        [
          String(format: "%.1f", row.cpuPercent), memory(row.memoryBytes),
          String(row.pids.count), row.title, row.owner.label,
        ]
      })
  }
}

extension CulpritRow.Owner {
  var label: String {
    switch kind {
    case "session": "Session in \(project.map(lastComponent) ?? "–")"
    case "project": "Project \(project.map(lastComponent) ?? "–")"
    default: "–"
    }
  }

  private func lastComponent(_ path: String) -> String {
    path.split(separator: "/").last.map(String.init) ?? path
  }
}

extension MineReport {
  func text(now: Date) -> String {
    let header = [
      "Session  \(session.title ?? session.id)",
      "Project  \(session.project)  \(session.projectRoot)",
      "State    \(session.state), last active \(age(of: session.lastActivityAt, now: now)) ago",
      "Memory   \(memory(session.memoryBytes)) in \(session.processCount) processes",
    ]
    let rows = processes.map { process in
      [
        String(process.pid), process.evidence ?? "–", process.label, memory(process.memoryBytes),
      ]
    }
    return
      (header.map(ShellText.printable)
      + ["", columns(["PID", "EVIDENCE", "NAME", "MEMORY"], rows)])
      .joined(separator: "\n")
  }
}

extension StaleReport {
  func text(now: Date) -> String {
    var lines = [
      columns(
        ["KIND", "WHAT", "PROJECT", "WHY", "PROCS", "MEMORY"],
        findings.map { row in
          [
            row.kindLabel, row.title, row.project.isEmpty ? "–" : row.project, row.reasonText,
            String(row.pids.count), memory(row.memoryBytes),
          ]
        })
    ]
    lines.append("")
    lines.append(
      findings.isEmpty
        ? "Nothing is Stale." : "All of it together holds \(memory(reclaimableBytes)).")
    if !activityObserved {
      lines.append(
        "Idle dev servers and idle helpers are judged only after the app has watched them.")
    }
    return lines.joined(separator: "\n")
  }
}

extension RequestsReport {
  func table(now: Date) -> String {
    columns(
      ["ID", "STATUS", "FILED", "BY", "PROCS", "OUTCOME", "REASON"],
      requests.map { row in
        [
          row.id, row.status, "\(age(of: row.createdAt, now: now)) ago",
          row.requester ?? row.engine.map { HarnessID(rawValue: $0).ownServer } ?? "–",
          String(row.pids.count),
          row.outcome?.text ?? "–",
          row.reason.isEmpty ? "–" : row.reason,
        ]
      })
  }
}
