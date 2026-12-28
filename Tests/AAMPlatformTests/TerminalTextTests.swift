import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// A process, a Session or a Project can be called anything. What is printed must not be able to
/// control the terminal it is printed in.
struct TerminalTextTests {
  /// A look at a Session whose title and folder hold what a terminal takes for commands.
  static let reading: Reading = {
    let root = ProcessRecord.make(100, path: "/opt/bin/claude", cwd: "/work/al\u{1B}[2Jpha\nbeta")
    let tool = ProcessRecord.make(101, parent: 100, path: "/opt/bin/to\u{9B}31mol\nPID  EVIDENCE")
    let stranger = ProcessRecord.make(900, path: "/opt/bin/str\u{7}anger", cwd: "/")
    return Monitor(
      observer: Observer(
        source: ScriptedSource([.of(root, tool, stranger)]),
        adapters: [ClaudeLike(title: "Fix\u{1B}]0;owned\u{7} the login\nunattributed")]),
      store: nil, ownUser: 501
    ).look().observation
  }()

  func isHarmless(_ text: String) -> Bool {
    text.split(separator: "\n").allSatisfy { ShellText.printable(String($0)) == String($0) }
  }

  @Test func `a name cannot control the terminal its table is printed in`() {
    let table = columns(["NAME", "PID"], [["red\u{1B}[31m\u{7}\u{9B}name", "7"]])

    #expect(isHarmless(table))
    #expect(table.contains("red"))
  }

  @Test func `a name with a line break stays in its row`() {
    let table = columns(["PID", "NAME"], [["7", "first\nsecond\r\u{2028}third"]])

    #expect(table.split(whereSeparator: \.isNewline).count == 2)
  }

  @Test func `what is left out does not move the columns`() {
    let table = columns(["NAME", "PID"], [["ab\u{1B}\u{7}", "7"], ["abcdef", "8"]])

    #expect(table == "NAME    PID\nab      7\nabcdef  8")
  }

  @Test func `a name is not cut short by its unusual characters`() {
    let table = columns(["NAME", "PID"], [["🚀 notes", "7"]])

    #expect(table == "NAME     PID\n🚀 notes  7")
  }

  @Test func `the names in a list of processes cannot forge a line or control the terminal`() throws
  {
    let text = ProcessesReport(Self.reading, includeUnattributed: true).text

    #expect(isHarmless(text))
    // The Project, its Session, the header and two processes, and then the one of nobody.
    #expect(text.split(separator: "\n").count == 8)
    #expect(text.contains("Fix the login unattributed"))
  }

  @Test func `nor can those of the Session a command runs in`() throws {
    let group = try #require(Self.reading.inventory.session(owning: 101))

    let text = MineReport(takenAt: epoch, group: group).text(now: epoch)

    #expect(isHarmless(text))
    #expect(text.split(separator: "\n").count == 7)
  }

  /// Where a name in the text about one process can come from.
  enum Named: CaseIterable {
    case program, session, backgroundItem
  }

  /// What `aam why` offers a person to copy begins like this.
  static let forged = "Better than ending it: forged"

  /// What is told about a process with a name of two lines, of which the second is forged.
  func explanation(of named: Named) throws -> String {
    func name(_ other: Named) -> String { named == other ? "example\n\(Self.forged)" : "example" }
    let window = ProcessRecord.make(100, path: "/opt/bin/claude", disk: .zero)
    let daemon = ProcessRecord.make(
      200, path: "/opt/bin/\(name(.program))", disk: .zero, startedAfter: -3600, terminal: false)
    let item = LaunchItem(
      label: name(.backgroundItem), file: "/Users/me/Library/LaunchAgents/example.plist",
      program: daemon.executablePath, restart: .always)
    let monitor = Monitor(
      observer: Observer(
        source: ScriptedSource([.of(window, daemon)]),
        adapters: [ClaudeLike(title: name(.session))]),
      launchItems: ScriptedLaunchItems([
        LaunchState(
          readAt: epoch, person: .init(labelByPID: [200: item.label], items: [item.label: item]))
      ]), sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: []),
      machineRights: DeclaredMachineRights(), store: nil, ownUser: 501)
    let pid = named == .session ? window.pid : daemon.pid
    return try #require(WhyReport(pid: pid, in: monitor, over: 0)).text
  }

  @Test(arguments: Named.allCases)
  func `nor can any in what is told about one process`(named: Named) throws {
    let text = try explanation(of: named)

    #expect(isHarmless(text))
    #expect(text.contains("example \(Self.forged)"))
    #expect(!text.split(separator: "\n").contains { $0.hasPrefix(Self.forged) })
  }

  @Test func `JSON holds the names as they are, and shows them without controlling the terminal`()
    throws
  {
    let text = try jsonText(
      ProcessesReport(Self.reading, includeUnattributed: false), .prettyPrinted)

    #expect(isHarmless(text))
    let report = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    let session = report["projects"]?.array?.first?["sessions"]?.array?.first
    #expect(
      session?["session"]?["title"] == .string("Fix\u{1B}]0;owned\u{7} the login\nunattributed"))
  }
}
