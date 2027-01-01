import AAMCore
import Foundation
import Testing

/// Which changes of the remembered Sessions make an index of them out of date.
struct MemoryRevisionTests {
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  let other = ProcessRecord.make(200, path: "/opt/bin/claude")
  let id = SessionID(harness: .claudeCode, value: "s1")
  let running = Memory.PastSession(
    project: Project(root: "/work/alpha"), title: nil, markers: ["ID": ["s1"]], lastSeenAt: epoch,
    endedAt: nil)

  func session(
    project: String = "/work/alpha", title: String? = nil,
    markers: [String: Set<String>] = ["ID": ["s1"]]
  ) -> Session {
    .make("s1", root: root, project: project, title: title, markers: markers)
  }

  /// A minute later, somebody looks and finds these Sessions.
  func look(_ memory: inout Memory, finding sessions: Session...) {
    let snapshot = Snapshot(takenAt: epoch.addingTimeInterval(60), processes: [root, other])
    let inventory = Attributor().inventory(of: snapshot, sessions: sessions, memory: memory)
    memory.absorb(Reading(snapshot: snapshot, sessions: sessions, inventory: inventory))
  }

  /// Whether memory of one running Session has another revision after a change.
  func isNoticed(_ change: (inout Memory) -> Void) -> Bool {
    var memory = Memory.empty
    memory.sessions[id] = running
    memory.lineage[root.key] = Memory.Lineage(session: id, project: Project(root: "/work/alpha"))
    let before = memory.sessionsRevision
    change(&memory)
    return memory.sessionsRevision != before
  }

  @Test func `a look that finds a new Session, or one with another Project or marker, is noticed`()
  {
    #expect(isNoticed { look(&$0, finding: session(), .make("s2", root: other)) })
    #expect(isNoticed { look(&$0, finding: session(project: "/work/beta")) })
    #expect(isNoticed { look(&$0, finding: session(markers: ["ID": ["s1"], "MORE": ["s1"]])) })
    #expect(isNoticed { look(&$0, finding: session(markers: ["ID": ["s1", "agent-1"]])) })
    #expect(isNoticed { look(&$0, finding: session(markers: ["ID": ["s1-again"]])) })
    // The same Session under another identifier.
    #expect(isNoticed { look(&$0, finding: .make("s2", root: root, markers: ["ID": ["s1"]])) })
  }

  @Test func `a look that finds the same Sessions, or finds that one ended, is not noticed`() {
    #expect(!isNoticed { look(&$0, finding: session()) })
    #expect(!isNoticed { look(&$0, finding: session(title: "Fix login")) })
    // What a Session claimed before stays its own, so there is nothing to find anew.
    #expect(!isNoticed { look(&$0, finding: session(markers: [:])) })
    #expect(!isNoticed { look(&$0) })
    #expect(!isNoticed { $0.sessions[id]?.endedAt = epoch })
    #expect(!isNoticed { $0.sessions[id]?.lastSeenAt = epoch.addingTimeInterval(60) })
  }

  @Test func `forgetting is noticed only when there is something to forget`() {
    func forget(_ memory: inout Memory, endedAt: Date?) {
      memory.sessions[id]?.endedAt = endedAt
      memory.forget(sessionsEndedBefore: epoch)
    }

    #expect(isNoticed { forget(&$0, endedAt: epoch.addingTimeInterval(-1)) })
    #expect(!isNoticed { forget(&$0, endedAt: epoch) })
    #expect(!isNoticed { forget(&$0, endedAt: nil) })
  }

  @Test func `memories of different Sessions differ, though both changed once`() {
    var (one, another) = (Memory.empty, Memory.empty)
    one.sessions[id] = running
    another.sessions[SessionID(harness: .claudeCode, value: "s2")] = running

    #expect(one.sessionsRevision != another.sessionsRevision)
  }
}
