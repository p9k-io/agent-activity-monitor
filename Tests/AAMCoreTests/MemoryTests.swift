import AAMCore
import Foundation
import Testing

struct MemoryTests {
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  let child = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node")
  var session: Session {
    Session.make(
      "s1", root: root, project: "/work/alpha", title: "Fix login", markers: ["ID": ["s1"]])
  }

  func observation(
    _ processes: [ProcessRecord], sessions: [Session], after seconds: TimeInterval = 0,
    memory: Memory = .empty
  ) -> Reading {
    let snapshot = Snapshot(takenAt: epoch.addingTimeInterval(seconds), processes: processes)
    return Reading(
      snapshot: snapshot,
      sessions: sessions,
      inventory: Attributor().inventory(of: snapshot, sessions: sessions, memory: memory))
  }

  @Test func `a live Session and the processes of its tree are remembered`() {
    var memory = Memory.empty

    memory.absorb(observation([root, child], sessions: [session]))

    #expect(memory.sessions[session.id]?.project == Project(root: "/work/alpha"))
    #expect(memory.sessions[session.id]?.title == "Fix login")
    #expect(memory.sessions[session.id]?.markers == ["ID": ["s1"]])
    #expect(memory.sessions[session.id]?.endedAt == nil)
    #expect(memory.lineage[child.key]?.session == session.id)
    #expect(memory.lineage[child.key]?.project == Project(root: "/work/alpha"))
  }

  @Test func `a Session that is gone is remembered as ended at the time it was missed`() {
    var memory = Memory.empty
    memory.absorb(observation([root, child], sessions: [session]))

    memory.absorb(observation([child], sessions: [], after: 30, memory: memory))

    #expect(memory.sessions[session.id]?.endedAt == epoch.addingTimeInterval(30))
    #expect(memory.sessions[session.id]?.lastSeenAt == epoch)
  }

  @Test func `looks after the end of a Session leave the time it ended as it is`() {
    var memory = Memory.empty
    memory.absorb(observation([root], sessions: [session]))
    memory.absorb(observation([], sessions: [], after: 30))

    memory.absorb(observation([], sessions: [], after: 60))

    #expect(memory.sessions[session.id]?.endedAt == epoch.addingTimeInterval(30))
  }

  @Test func `a Session seen again is no longer ended`() {
    var memory = Memory.empty
    memory.absorb(observation([root], sessions: [session]))
    memory.absorb(observation([], sessions: [], after: 30))

    memory.absorb(observation([root], sessions: [session], after: 60))

    #expect(memory.sessions[session.id]?.endedAt == nil)
  }

  @Test func `what is remembered about a process is dropped when the process ends`() {
    var memory = Memory.empty
    memory.absorb(observation([root, child], sessions: [session]))

    memory.absorb(observation([root], sessions: [session], after: 30))

    #expect(memory.lineage[child.key] == nil)
  }

  @Test func `an observation alone tells nothing about activity`() {
    var memory = Memory.empty

    memory.absorb(observation([root, child], sessions: [session]))

    #expect(memory.activity.isEmpty)
    #expect(memory.activityAsOf == nil)
  }

  @Test func `Sessions that ended long ago are forgotten`() {
    var memory = Memory.empty
    memory.absorb(observation([root], sessions: [session]))
    memory.absorb(observation([], sessions: [], after: 30))

    memory.forget(sessionsEndedBefore: epoch.addingTimeInterval(60))

    #expect(memory.sessions.isEmpty)
  }
}
