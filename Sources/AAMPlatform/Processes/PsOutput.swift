import Foundation

/// What is known about a process of another user. Nothing but `ps` tells an unprivileged caller
/// what it uses.
public struct PsFacts: Sendable, Equatable {
  public let residentBytes: UInt64
  public let cpuTime: Duration
  /// The file of its program, as the kernel knows it. `ps` would only say what the process calls
  /// itself, and many write into that what they were started with.
  public internal(set) var executablePath: String?
}

/// Reads the output of `ps`, the only public way to see the CPU time and memory of processes
/// of other users.
public enum PsOutput {
  /// The columns `parse` expects, in order. The list is short on purpose: `ps` takes far longer
  /// when asked for more.
  public static let columns = "pid=,rss=,time="

  /// Lines that do not have the expected shape are skipped.
  public static func parse(_ output: String) -> [Int32: PsFacts] {
    var facts: [Int32: PsFacts] = [:]
    for line in output.split(separator: "\n") {
      let fields = line.split(separator: " ")
      guard fields.count == 3, let pid = Int32(fields[0]), let kilobytes = UInt64(fields[1]),
        let cpuTime = duration(fields[2])
      else { continue }
      facts[pid] = PsFacts(residentBytes: kilobytes * 1024, cpuTime: cpuTime)
    }
    return facts
  }

  /// Reads `[[dd-]hh:]mm:ss.cc`.
  private static func duration(_ text: Substring) -> Duration? {
    var rest = text
    var days: Int64 = 0
    if let dash = rest.firstIndex(of: "-") {
      guard let parsed = Int64(rest[..<dash]) else { return nil }
      days = parsed
      rest = rest[rest.index(after: dash)...]
    }
    let parts = rest.split(separator: ":")
    guard (2...3).contains(parts.count), let seconds = Double(parts[parts.count - 1]),
      let minutes = Int64(parts[parts.count - 2])
    else { return nil }
    var hours: Int64 = 0
    if parts.count == 3 {
      guard let parsed = Int64(parts[0]) else { return nil }
      hours = parsed
    }
    let whole = ((days * 24 + hours) * 60 + minutes) * 60
    return .seconds(whole) + .milliseconds(Int64((seconds * 1000).rounded()))
  }
}

/// Runs `/bin/ps`, which is setuid root and therefore sees every process.
struct PsRunner: Sendable {
  private let runner: ToolRunner

  /// - Parameter limit: How long to wait for what takes milliseconds.
  init(tool: URL = URL(fileURLWithPath: "/bin/ps"), limit: Duration = .seconds(5)) {
    runner = ToolRunner(tool, arguments: ["-x", "-o", PsOutput.columns], limit: limit)
  }

  /// The facts about these processes, whoever started them. One that has ended is left out. Nil
  /// when there is no answer.
  ///
  /// To ask about everybody, or about all processes of some users, takes several times as long. And
  /// about users `ps` says nothing at all when one of them has no name.
  func facts(of pids: [Int32]) -> [Int32: PsFacts]? {
    guard !pids.isEmpty else { return [:] }
    let list = pids.map(String.init).joined(separator: ",")
    guard var facts = runner.output(adding: ["-p", list]).map(PsOutput.parse) else { return nil }
    for pid in facts.keys { facts[pid]?.executablePath = Libproc.executablePath(of: pid) }
    return facts
  }
}
