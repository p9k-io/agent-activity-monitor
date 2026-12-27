import AAMCore
import Foundation
import Testing

/// Two windows can show one conversation. They are one Session, and what either of them started
/// belongs to it.
struct OtherWindowsTests {
  let newer = ProcessRecord.make(300, path: "/opt/bin/opencode", startedAfter: 50)
  let older = ProcessRecord.make(200, path: "/opt/bin/opencode", startedAfter: 10)
  let ofNewer = ProcessRecord.make(301, parent: 300, path: "/opt/bin/node", startedAfter: 60)
  let ofOlder = ProcessRecord.make(201, parent: 200, path: "/opt/bin/node", startedAfter: 20)

  var session: Session {
    .make("ses_a", root: newer, harness: .openCode, otherWindows: [older])
  }

  func look(
    _ processes: [ProcessRecord], _ sessions: [Session], remembering memory: inout Memory
  ) -> Inventory {
    let snapshot = Snapshot(takenAt: epoch.addingTimeInterval(100), processes: processes)
    let inventory = Attributor().inventory(of: snapshot, sessions: sessions, memory: memory)
    memory.absorb(Reading(snapshot: snapshot, sessions: sessions, inventory: inventory))
    return inventory
  }

  @Test func `what any window started belongs to the Session`() throws {
    var memory = Memory.empty

    let inventory = look([older, ofOlder, newer, ofNewer], [session], remembering: &memory)

    let group = try #require(inventory.projects.first?.sessions.first)
    #expect(inventory.projects.first?.sessions.count == 1)
    // The window the Session is known by comes first.
    #expect(group.processes.map(\.process.pid) == [300, 200, 201, 301])
    #expect(group.processes.map(\.evidence) == [.tree, .tree, .tree, .tree])
    #expect(group.processes.map(\.kind) == [.harness, .harness, .other, .other])
    #expect(inventory.unattributed == [])
  }

  @Test func `windows that come together on one conversation bring their past along`() throws {
    // Each was a Session of its own, and what one had started has come loose since.
    var memory = Memory.empty
    let before = [
      Session.make("pid-300", root: newer, harness: .openCode, markers: ["ID": ["new"]]),
      Session.make("pid-200", root: older, harness: .openCode, markers: ["ID": ["old"]]),
    ]
    _ = look([older, ofOlder, newer], before, remembering: &memory)
    let loose = ProcessRecord.make(201, path: "/opt/bin/node", startedAfter: 20)
    #expect(memory.lineage[loose.key]?.session.value == "pid-200")

    // The first look has to know from memory, the second from what memory made of that.
    for _ in 1...2 {
      let inventory = look([older, loose, newer], [session], remembering: &memory)

      #expect(inventory.session(owning: 201)?.id == session.id)
      #expect(memory.sessions.keys.map(\.value) == ["ses_a"])
      #expect(memory.sessions[session.id]?.markers == ["ID": ["old", "new"]])
    }
  }

  @Test func `windows that part ways leave their common past to one of them`() throws {
    var memory = Memory.empty
    _ = look([older, ofOlder, newer, ofNewer], [session], remembering: &memory)
    let loose = ProcessRecord.make(301, path: "/opt/bin/node", startedAfter: 60)
    let apart = [
      Session.make("ses_b", root: newer, harness: .openCode),
      Session.make("ses_c", root: older, harness: .openCode),
    ]

    let owners = (1...2).map { _ in
      look([older, newer, loose], apart, remembering: &memory).session(owning: 301)?.id.value
    }

    #expect(owners == ["ses_b", "ses_b"])
    #expect(memory.lineage[loose.key]?.session.value == "ses_b")
  }
}
