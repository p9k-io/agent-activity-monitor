import AAMCore
import Foundation

/// Reads the output of `nettop`, the only public way for a program without the rights of the
/// administrator to see which ports other users have taken.
///
/// The name of a program stands in it as it is, whatever commas and line breaks it has. So a row
/// begins where a line begins with a time, which no name is long enough to pass for, and its
/// columns are counted from the end. That goes by bytes, because to Swift a comma and an accent
/// behind it are one character.
public enum NettopOutput {
  private typealias Bytes = Substring.UTF8View

  /// A process, or one of its sockets, which come after it.
  private enum Row {
    case process(pid: Int32, name: String)
    case socket(ends: Substring, state: Substring)
  }

  /// The ports somebody listens on. Nil when there is anything in the output that is not
  /// understood: it may be about such a port, which would then pass for a free one.
  public static func parse(_ output: String) -> [ForeignListener]? {
    let output = output.utf8.last == UInt8(ascii: "\n") ? output.utf8.dropLast() : output.utf8[...]
    let lines = output.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
    let header = lines.first.map(columns) ?? []
    guard let state = header.firstIndex(where: { $0.elementsEqual("state".utf8) }), state > 1
    else { return nil }
    var names: [Int32: String] = [:]
    var listeners: [Listener] = []
    var owner: Int32?
    for text in rows(lines.dropFirst(), of: output) {
      switch row(text, width: header.count, state: state) {
      case .process(let pid, let name):
        owner = pid
        names[pid] = name
      case .socket(let ends, state: "Listen"):
        guard let owner, let (port, reach) = place(ends) else { return nil }
        listeners.append(Listener(pid: owner, port: port, reach: reach))
      case .socket:
        continue
      case nil:
        return nil
      }
    }
    return Listener.joined(listeners).map {
      ForeignListener(pid: $0.pid, name: names[$0.pid] ?? "", port: $0.port, reach: $0.reach)
    }
  }

  /// Puts the lines of one row together again. A line that does not begin with a time goes on
  /// where the one before has ended.
  private static func rows(_ lines: ArraySlice<Bytes>, of output: Bytes) -> [Bytes] {
    var rows: [Bytes] = []
    for line in lines {
      let isNew = line.prefix(16).elementsEqual("00:00:00.000000,".utf8) { byte, place in
        place == UInt8(ascii: "0") ? isDigit(byte) : byte == place
      }
      if !isNew, let last = rows.popLast() {
        rows.append(output[last.startIndex..<line.endIndex])
      } else {
        rows.append(line)
      }
    }
    return rows
  }

  /// Reads `time,name.pid,,,0,0,…` or `time,tcp4 …<->…,interface,state,…`. Nil when it is neither.
  private static func row(_ text: Bytes, width: Int, state: Int) -> Row? {
    let columns = columns(text)
    // As many as there are too many belong to the name.
    let more = columns.count - width
    guard more >= 0 else { return nil }
    let label = text[columns[1].startIndex..<columns[1 + more].endIndex]
    // Nothing but numbers comes after a process.
    guard columns[(2 + more)...].joined().allSatisfy(isDigit) else {
      guard more == 0, !text.contains(UInt8(ascii: "\n")) else { return nil }
      return .socket(ends: Substring(label), state: Substring(columns[state]))
    }
    guard let dot = label.lastIndex(of: UInt8(ascii: ".")),
      let pid = Int32(Substring(label[dot...].dropFirst()))
    else { return nil }
    return .process(pid: pid, name: String(Substring(label[..<dot])))
  }

  private static func columns(_ text: Bytes) -> [Bytes] {
    text.split(separator: UInt8(ascii: ","), omittingEmptySubsequences: false)
  }

  private static func isDigit(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
  }

  /// Reads the first end of a socket: `tcp4 127.0.0.1:80<->`, `tcp6 ::1.80<->`,
  /// `tcp6 fe80::1%en0.80<->` or `tcp6 *.80<->`.
  private static func place(_ ends: Substring) -> (port: UInt16, reach: Reach)? {
    guard let text = ends.firstRange(of: "<->").map({ ends[..<$0.lowerBound] }),
      let space = text.firstIndex(of: " "),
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
