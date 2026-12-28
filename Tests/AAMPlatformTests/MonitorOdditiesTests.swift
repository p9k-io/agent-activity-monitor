import AAMCore
import Foundation
import Testing

@testable import AAMPlatform
@testable import aam

/// What the command line tool finds odd: the same as the app does, about the process somebody asks
/// about.
struct MonitorOdditiesTests {
  static let hour: TimeInterval = 3600
  static let path = "/Users/me/Library/Example/sync"
  static let label = "com.example.sync"
  static let file = "/Users/me/Library/LaunchAgents/\(label).plist"
  static let program = ProcessRecord.make(200, path: path, startedAfter: -hour, terminal: false)
  static let other = ProcessRecord.make(
    300, path: "/Users/me/Library/Example/other", startedAfter: -hour, terminal: false)
  static let broken = CodeSignature(
    signer: .invalid(status: -67061), identifier: nil,
    file: FileStamp(size: 1, modifiedSeconds: 0, modifiedNanoseconds: 0))

  let scratch: TemporaryDirectory
  let store: Store
  let signatures = DeclaredSignatures([path: broken, other.executablePath: broken])

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
  }

  /// launchd runs the program as an item with this label.
  static func launch(after seconds: TimeInterval = 0, _ labels: [String] = [label]) -> LaunchState {
    LaunchState(
      readAt: epoch.addingTimeInterval(seconds),
      person: .init(
        labelByPID: [200: label],
        items: Dictionary(
          uniqueKeysWithValues: labels.map { label in
            (
              label,
              LaunchItem(
                label: label, file: file, program: path, everySeconds: 600)
            )
          })))
  }

  func monitor() -> Monitor {
    let snapshot = Snapshot(takenAt: epoch, processes: [Self.program, Self.other])
    return Monitor(
      observer: Observer(source: ScriptedSource([snapshot]), adapters: []),
      launchItems: ScriptedLaunchItems([Self.launch()]), signatures: signatures, store: store,
      ownUser: 501)
  }

  func odd(_ detail: SampleDetail = [], signatureOf pid: Int32? = nil) -> [Oddity] {
    monitor().sample(over: 0, detail: detail, signatureOf: pid).oddities
  }

  @Test func `only the signature of the process somebody asks about is read and judged`() {
    let sample = monitor().sample(over: 0, detail: .profiles, signatureOf: 200)

    #expect(signatures.read == [Self.path])
    #expect(sample.profiles.map(\.signature) == [Self.broken, nil])
    #expect(sample.profiles.map { $0.oddities.map(\.kind) } == [[.invalidSignature], []])
  }

  @Test func `a command that asks about none reads no file`() {
    #expect(odd() == [])
    #expect(signatures.read.isEmpty)
    #expect(odd(.signatures).map(\.subject) == ["other", "sync"])
  }

  /// Nobody can ask about it, so nobody reads anything either.
  @Test func `a process that does not run has no signature`() {
    #expect(odd(signatureOf: 999) == [])
    #expect(signatures.read.isEmpty)
  }

  @Test func `what the app has noted counts here, and nothing is noted`() throws {
    #expect(odd(signatureOf: 200).map(\.kind) == [.invalidSignature])
    #expect(try store.notedItems() == [])

    // The app has seen it come two hours ago.
    try store.note(LaunchState(readAt: epoch.addingTimeInterval(-3 * Self.hour)))
    try store.note(Self.launch(after: -2 * Self.hour))
    let odd = odd(signatureOf: 200)
    #expect(odd.map(\.kind) == [.invalidSignature, .newItem])
    #expect(odd.last?.explanation == "This background item appeared 2h ago.")

    try store.dismiss(#require(odd.first).id, at: epoch)
    #expect(self.odd(signatureOf: 200).map(\.kind) == [.newItem])
  }

  /// It has the same key in its JSON, and an empty list there would pass for nothing odd.
  @Test func `the command that reads no signature says so, and which one does`() {
    let help = Top.helpMessage(columns: 1000)

    #expect(help.contains("does not read who signed the programs"))
    #expect(help.contains("aam why"))
  }

  @Test func `a person and a program are told what is odd about a process`() throws {
    let report = try #require(WhyReport(pid: 200, in: monitor(), over: 0))
    let row = try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(report).utf8))

    let explanation = "Its signature is broken: the file was changed after it was signed."
    #expect(
      row["oddities"]
        == .array([
          .object(["kind": .string("invalidSignature"), "explanation": .string(explanation)])
        ]))
    let facts = report.text.split(separator: "\n").map {
      $0.split(separator: /\s{2,}/).map(String.init)
    }
    #expect(facts.contains(["Worth a look", explanation]))
  }
}
