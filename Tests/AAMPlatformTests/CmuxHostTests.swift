import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

struct CmuxHostTests {
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  var session: Session {
    Session(
      id: SessionID(harness: .claudeCode, value: "s1"), root: root.key,
      project: Project(root: "/work/alpha"), workingDirectory: "/work/alpha", title: nil,
      state: .idle, lastActivityAt: nil, resumeCommand: nil, markers: [:])
  }
  let generic = HostPlace(host: "cmux", hostPID: 10, location: nil, reference: [:])

  /// The layout as the Host reports it: one window, one group of panels, two panels.
  let tree = """
    {"windows": [{"workspaces": [{"id": "W-1", "title": "Shop", "panes": [{"surfaces": [
      {"id": "S-1", "title": "checkout", "type": "terminal"},
      {"id": "S-2", "title": "https://example.test/?token=abc", "type": "browser"}
    ]}]}]}]}
    """

  /// Counts how often the layout was asked for and notes what the Host was told to do.
  final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var asked = 0
    private var told: [[String]] = []
    var timesAsked: Int { lock.withLock { asked } }
    var commands: [[String]] { lock.withLock { told } }
    func ask() { lock.withLock { asked += 1 } }
    func tell(_ arguments: [String]) { lock.withLock { told.append(arguments) } }
  }

  func host(
    environment: [Int32: [String: String]] = [
      100: ["CMUX_WORKSPACE_ID": "W-1", "CMUX_SURFACE_ID": "S-1"]
    ],
    tree: String? = nil, recorder: Recorder = Recorder(),
    now: @escaping @Sendable () -> Date = { epoch }
  ) -> CmuxHost {
    let layout = tree ?? self.tree
    return CmuxHost(
      environment: { pid, _ in environment[pid] ?? [:] },
      run: { arguments in
        if arguments.contains("tree") {
          recorder.ask()
          return Data(layout.utf8)
        }
        recorder.tell(arguments)
        return Data()
      },
      aside: { $0() }, now: now)
  }

  @Test func `a Session in the Host is told by the names of where its terminal is`() throws {
    let places = host().refine([session.id: generic], sessions: [session])

    let place = try #require(places[session.id])
    #expect(place.location == "Shop › checkout")
    #expect(place.label == "cmux › Shop › checkout")
    #expect(place.hostPID == 10)
  }

  @Test func `a Session whose terminal is not the Host's keeps the place it had`() {
    let elsewhere = HostPlace(host: "Example Terminal", hostPID: 10, location: nil, reference: [:])

    let places = host(environment: [:]).refine([session.id: elsewhere], sessions: [session])

    #expect(places[session.id] == elsewhere)
  }

  @Test(arguments: ["this is not JSON", "{\"windows\": 7}", "{}"])
  func `a layout that cannot be read leaves the place as it was`(layout: String) {
    let places = host(tree: layout).refine([session.id: generic], sessions: [session])

    #expect(places[session.id] == generic)
  }

  @Test func `the layout is asked for once in a while, not on every look`() {
    let recorder = Recorder()
    let clock = Recorder()
    let host = host(recorder: recorder) {
      // Ten seconds pass between two looks.
      clock.ask()
      return epoch.addingTimeInterval(Double(clock.timesAsked) * 10)
    }

    for _ in 0..<5 {
      _ = host.refine([session.id: generic], sessions: [session])
    }

    #expect(recorder.timesAsked == 1)
  }

  @Test func `nothing is asked when no Session lives in the Host`() {
    let recorder = Recorder()

    _ = host(environment: [:], recorder: recorder).refine(
      [session.id: generic], sessions: [session])

    #expect(recorder.timesAsked == 0)
  }

  @Test func `showing a place selects its group of panels and then the panel`() throws {
    let recorder = Recorder()
    let host = host(recorder: recorder)
    let place = try #require(host.refine([session.id: generic], sessions: [session])[session.id])

    #expect(host.show(place))
    #expect(
      recorder.commands == [
        ["select-workspace", "--workspace", "W-1"],
        ["focus-panel", "--panel", "S-1", "--workspace", "W-1"],
      ])
  }

  @Test func `a place the Host did not describe cannot be shown by it`() {
    let recorder = Recorder()

    #expect(!host(recorder: recorder).show(generic))
    #expect(recorder.commands.isEmpty)
  }

  @Test func `its tool is run from where it lies, and learns which one to ask`() throws {
    let scratch = try TemporaryDirectory()
    let missing = scratch.url.appending(path: "missing").path
    let tool = try scratch.file("cmux", "#!/bin/sh\necho \"$* at ${HOME-nothing}\"\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)

    let printed = CmuxHost.tool(in: [missing, tool.path])(["tree", "--all"])

    let home = ProcessInfo.processInfo.environment["HOME"] ?? "nothing"
    #expect(printed == Data("tree --all at \(home)\n".utf8))
    #expect(CmuxHost.tool(in: [missing])(["tree"]) == nil)
  }

  // MARK: A Host that takes its time

  /// What the Host says, one answer after another, and the last one from then on. Nil stands for
  /// none.
  final class Answers: Sendable {
    private let remaining: Mutex<[String?]>
    private let questions = Mutex(0)

    init(_ answers: String?...) { remaining = Mutex(answers) }

    var timesAsked: Int { questions.withLock { $0 } }

    func next() -> Data? {
      questions.withLock { $0 += 1 }
      return remaining.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }.map { Data($0.utf8) }
    }
  }

  /// What was put aside, until a test has it done.
  final class Aside: Sendable {
    private let waiting = Mutex<[@Sendable () -> Void]>([])

    func add(_ work: @escaping @Sendable () -> Void) { waiting.withLock { $0.append(work) } }

    func finish() {
      let all = waiting.withLock { waiting in
        defer { waiting = [] }
        return waiting
      }
      for work in all { work() }
    }
  }

  /// The time as a test lets it pass.
  final class PassingTime: Sendable {
    private let seconds = Mutex(0.0)
    var now: Date { epoch.addingTimeInterval(seconds.withLock { $0 }) }
    func pass(_ more: TimeInterval) { seconds.withLock { $0 += more } }
  }

  func host(
    answering answers: Answers, aside: Aside, at time: PassingTime = PassingTime()
  ) -> CmuxHost {
    CmuxHost(
      environment: { _, _ in ["CMUX_WORKSPACE_ID": "W-1", "CMUX_SURFACE_ID": "S-1"] },
      run: { _ in answers.next() }, aside: { aside.add($0) }, now: { time.now })
  }

  /// What one look says about where the Session is.
  func label(by host: CmuxHost) -> String? {
    host.refine([session.id: generic], sessions: [session])[session.id]?.label
  }

  @Test func `no look waits for the names, and the first one after the answer has them`() {
    let aside = Aside()
    let host = host(answering: Answers(tree), aside: aside)

    #expect(label(by: host) == "cmux")

    aside.finish()
    #expect(label(by: host) == "cmux › Shop › checkout")
  }

  @Test func `until the new names are there the last ones hold`() {
    let (aside, time) = (Aside(), PassingTime())
    let renamed = tree.replacingOccurrences(of: "checkout", with: "payment")
    let host = host(answering: Answers(tree, renamed), aside: aside, at: time)
    _ = label(by: host)
    aside.finish()

    time.pass(60)
    #expect(label(by: host) == "cmux › Shop › checkout")

    aside.finish()
    #expect(label(by: host) == "cmux › Shop › payment")
  }

  @Test func `as long as it owes an answer it is not asked again`() {
    let (answers, aside, time) = (Answers(tree), Aside(), PassingTime())
    let host = host(answering: answers, aside: aside, at: time)

    for _ in 0..<3 {
      #expect(label(by: host) == "cmux")
      time.pass(3600)
    }
    aside.finish()
    #expect(answers.timesAsked == 1)

    _ = label(by: host)
    aside.finish()
    #expect(answers.timesAsked == 2)
  }

  @Test func `when it gives no answer the last names hold, and it is asked again`() {
    let (answers, aside, time) = (Answers(tree, nil), Aside(), PassingTime())
    let host = host(answering: answers, aside: aside, at: time)

    for number in 1...3 {
      _ = label(by: host)
      aside.finish()
      #expect(answers.timesAsked == number)
      #expect(label(by: host) == "cmux › Shop › checkout")
      time.pass(60)
    }
  }

  /// The tool of cmux takes a quarter of a minute to say that there is no answer.
  @Test func `a Host that hangs is asked next to the look, and not in it`() {
    let mayAnswer = DispatchSemaphore(value: 0)
    let host = CmuxHost(
      environment: { _, _ in ["CMUX_WORKSPACE_ID": "W-1", "CMUX_SURFACE_ID": "S-1"] },
      run: { [tree] _ in
        // A look that waits for this is noticed, and does not wait for ever.
        _ = mayAnswer.wait(timeout: .now() + 4)
        return Data(tree.utf8)
      })

    #expect(label(by: host) == "cmux")

    mayAnswer.signal()
    #expect(eventually { label(by: host) == "cmux › Shop › checkout" })
  }
}
