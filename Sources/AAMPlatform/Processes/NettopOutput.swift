import AAMCore
import Foundation

/// Reads the output of `nettop`, the only public way for a program without the rights of the
/// administrator to see which ports other users have taken.
public enum NettopOutput {
  private typealias Row = [Substring]

  /// The ports somebody listens on. Nil when there is anything in the output that is not
  /// understood: it may be about such a port, which would then pass for a free one.
  public static func parse(_ output: String) -> [ForeignListener]? {
    let rows = output.split(separator: "\n").map {
      $0.split(separator: ",", omittingEmptySubsequences: false)
    }
    guard let state = rows.first?.firstIndex(of: "state") else { return nil }
    var names: [Int32: String] = [:]
    var listeners: [Listener] = []
    // A process comes first, and its sockets follow.
    var owner: Int32?
    for row in rows.dropFirst() {
      guard row.count > 1, let arrow = row[1].firstRange(of: "<->") else {
        guard let process = process(in: row) else { return nil }
        owner = process.pid
        names[process.pid] = process.name
        continue
      }
      guard row.count > state else { return nil }
      guard row[state] == "Listen" else { continue }
      guard let owner, let (port, reach) = place(row[1][..<arrow.lowerBound]) else { return nil }
      listeners.append(Listener(pid: owner, port: port, reach: reach))
    }
    return Listener.joined(listeners).map {
      ForeignListener(pid: $0.pid, name: names[$0.pid] ?? "", port: $0.port, reach: $0.reach)
    }
  }

  /// Reads `time,name.pid,,,…`. The name may have dots and commas in it, and where it ends an
  /// empty column follows, unless the row was cut off.
  private static func process(in row: Row) -> (pid: Int32, name: String)? {
    guard let end = row.dropFirst().firstIndex(of: "") else { return nil }
    let label = row[1..<end].joined(separator: ",")
    guard let dot = label.lastIndex(of: "."), let pid = Int32(label[dot...].dropFirst()) else {
      return nil
    }
    return (pid, String(label[..<dot]))
  }

  /// Reads `tcp4 127.0.0.1:80`, `tcp6 ::1.80`, `tcp6 fe80::1%en0.80` or `tcp6 *.80`.
  private static func place(_ text: Substring) -> (port: UInt16, reach: Reach)? {
    guard let space = text.firstIndex(of: " "),
      let separator = text.lastIndex(where: { $0 == ":" || $0 == "." }), space < separator,
      let port = UInt16(text[separator...].dropFirst()),
      let address = bytes(of: text[space..<separator].dropFirst().prefix { $0 != "%" })
    else { return nil }
    return (port, Reach(address: address))
  }

  private static func bytes(of address: Substring) -> [UInt8]? {
    if address == "*" { return [0, 0, 0, 0] }
    var bytes = [UInt8](repeating: 0, count: 16)
    if inet_pton(AF_INET, String(address), &bytes) == 1 { return Array(bytes[..<4]) }
    return inet_pton(AF_INET6, String(address), &bytes) == 1 ? bytes : nil
  }
}

/// Runs `nettop`. That takes half a second, and on a busy Mac it may take long.
public struct NettopRunner: Sendable {
  /// One for all, so that no two of them run at once.
  public static let shared = NettopRunner()

  private let runner: ToolRunner

  public init(
    tool: URL = URL(fileURLWithPath: "/usr/bin/nettop"), limit: Duration = .seconds(5)
  ) {
    // The TCP sockets of everybody, once, in numbers.
    runner = ToolRunner(tool, arguments: ["-L", "1", "-m", "tcp", "-n", "-x"], limit: limit)
  }

  /// What it printed. Nil when it failed or did not finish in time, and as long as an earlier
  /// one still runs.
  func output() -> String? { runner.output() }
}
