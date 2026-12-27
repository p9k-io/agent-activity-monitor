import AAMCore
import Foundation
import Testing

/// An application a person installed is there for everybody. A Session that opened it left its
/// marker in there, and that must not make the application look like something of the Session.
struct AttributorApplicationTests {
  let now = epoch.addingTimeInterval(500 * 3600)
  let alpha = Project(root: "/work/alpha")
  let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)
  let gone = SessionID(harness: .claudeCode, value: "gone")

  static let application = "/Applications/Containers.app/Contents/MacOS/Containers"

  var session: Session { .make("s1", root: root, markers: ["ID": ["s1"]]) }

  /// Memory of a Session that ended long ago, and of who belonged to it.
  func memory(of processes: [ProcessRecord]) -> Memory {
    var memory = Memory.empty
    memory.sessions[gone] = Memory.PastSession(
      project: alpha, title: nil, markers: ["ID": ["gone"]], lastSeenAt: epoch, endedAt: epoch)
    for process in processes {
      memory.lineage[process.key] = Memory.Lineage(session: gone, project: alpha)
    }
    return memory
  }

  func look(
    _ processes: [ProcessRecord], _ sessions: [Session] = [], memory: Memory = .empty,
    unknown: Set<String> = []
  ) -> Inventory {
    Attributor(home: "/Users/someone").inventory(
      of: Snapshot(takenAt: now, processes: processes), sessions: sessions, memory: memory,
      unknownMarkers: ["ID": unknown])
  }

  @Test(arguments: [
    Self.application, "/Users/someone/Applications/Sketches.app/Contents/MacOS/Sketches",
    "/System/Applications/Notes.app/Contents/MacOS/Notes",
  ])
  func `an application a Session opened belongs to nobody, with everything it started`(
    path: String
  ) {
    let application = ProcessRecord.make(300, path: path, markers: ["ID": "s1"])
    let helper = ProcessRecord.make(
      301, parent: 300, path: "/opt/lib/helper", cwd: "/work/alpha", markers: ["ID": "s1"])
    let below = ProcessRecord.make(302, parent: 301, path: "/opt/bin/node")

    let result = look([root, application, helper, below], [session])

    #expect(result.session(owning: 100)?.processes.map(\.process.pid) == [100])
    #expect(result.unattributed.map(\.pid) == [300, 301, 302])
  }

  @Test func `it is not left behind when that Session has ended, whatever still tells of it`() {
    // Its marker, what was remembered, and a marker of which nobody knows whose it is.
    let marked = ProcessRecord.make(
      300, path: Self.application, cwd: "/work/alpha", markers: ["ID": "gone"])
    let remembered = ProcessRecord.make(301, parent: 300, path: "/opt/lib/helper")
    let doubtful = ProcessRecord.make(
      310, path: Self.application, cwd: "/work/alpha", markers: ["ID": "a"])
    let memory = memory(of: [marked, remembered])

    let result = look([marked, remembered, doubtful], memory: memory, unknown: ["a"])

    #expect(result.projects.isEmpty)
    #expect(result.unattributed.map(\.pid) == [300, 301, 310])
  }

  @Test func `it is no daemon of the Project it was opened in`() {
    let application = ProcessRecord.make(300, path: Self.application, cwd: "/work/alpha")
    let below = ProcessRecord.make(301, parent: 300, path: "/opt/bin/node", cwd: "/work/alpha")

    let result = look([root, application, below], [session])

    #expect(result.projects.flatMap(\.loose).isEmpty)
    #expect(result.unattributed.map(\.pid) == [300, 301])
  }

  @Test func `what a Session left behind does not pass on to an application it opened`() {
    let left = ProcessRecord.make(300, path: "/opt/bin/node", markers: ["ID": "gone"])
    let application = ProcessRecord.make(301, parent: 300, path: Self.application)
    let below = ProcessRecord.make(302, parent: 301, path: "/opt/bin/node")

    let result = look([left, application, below], memory: memory(of: []))

    #expect(result.projects.flatMap(\.loose).map(\.process.pid) == [300])
    #expect(result.unattributed.map(\.pid) == [301, 302])
  }

  @Test func `an application in the tree of a Session is the Session's`() throws {
    // As the browser a test drives.
    let application = ProcessRecord.make(300, parent: 100, path: Self.application)
    let below = ProcessRecord.make(301, parent: 300, path: "/opt/lib/helper")

    let group = try #require(look([root, application, below], [session]).session(owning: 301))

    #expect(group.processes.map(\.process.pid) == [100, 300, 301])
    #expect(group.processes.allSatisfy { $0.evidence == .tree })
  }

  @Test(arguments: [
    "/Applications/Containers.app/Contents/Resources/bin/docker",
    "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/"
      + "Xcode/Agents/xctest",
  ])
  func `a tool that only lies in an application is attributed as any other process`(
    path: String
  ) {
    let marked = ProcessRecord.make(300, path: path, markers: ["ID": "s1"])
    let left = ProcessRecord.make(310, path: path, markers: ["ID": "gone"])

    let result = look([root, marked, left], [session], memory: memory(of: []))

    #expect(result.session(owning: 100)?.processes.map(\.process.pid) == [100, 300])
    #expect(result.projects.flatMap(\.loose).map(\.formerSession) == [gone])
    #expect(result.unattributed.isEmpty)
  }

  @Test func `an application that was built in a Project is attributed as any other process`() {
    let built = ProcessRecord.make(
      300, path: "/work/alpha/build/Sample.app/Contents/MacOS/Sample", markers: ["ID": "s1"])

    #expect(
      look([root, built], [session]).session(owning: 300)?.processes.map(\.process.pid)
        == [100, 300])
  }
}
