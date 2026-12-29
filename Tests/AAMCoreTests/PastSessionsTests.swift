import AAMCore
import Foundation
import Testing

/// The remembered Sessions are used like a dictionary, however they are kept.
struct PastSessionsTests {
  private func id(_ number: Int) -> SessionID {
    SessionID(harness: .claudeCode, value: "s-\(number)")
  }

  private func session(_ number: Int, endedAt: Date? = epoch) -> Memory.PastSession {
    Memory.PastSession(
      project: Project(root: "/work/project-\(number)"), title: nil, markers: ["ID": ["\(number)"]],
      lastSeenAt: epoch, endedAt: endedAt)
  }

  @Test(arguments: 0..<20)
  func `they come, end, come back and go as in a dictionary`(seed: UInt64) {
    var random = FixedRandom(seed: seed)
    var sessions: Memory.PastSessions = [:]
    var expected: [SessionID: Memory.PastSession] = [:]

    for _ in 0..<200 {
      let number = Int.random(in: 0..<8, using: &random)
      let changed = session(number, endedAt: random.hits(50) ? epoch : nil)
      switch Int.random(in: 0..<5, using: &random) {
      case 0:
        sessions[id(number)] = nil
        expected[id(number)] = nil
      case 1:
        #expect(
          sessions.removeValue(forKey: id(number)) == expected.removeValue(forKey: id(number)))
      case 2:
        sessions[id(number)]?.endedAt = changed.endedAt
        expected[id(number)]?.endedAt = changed.endedAt
      case 3:
        sessions[id(number), default: changed].title = "\(number)"
        expected[id(number), default: changed].title = "\(number)"
      default:
        sessions[id(number)] = changed
        expected[id(number)] = changed
      }

      #expect(sessions.byID == expected)
      #expect(sessions.count == expected.count && sessions.isEmpty == expected.isEmpty)
      #expect(Set(sessions.keys) == Set(expected.keys) && sessions.keys.count == expected.count)
      #expect(
        sessions.values.compactMap(\.title).sorted() == expected.compactMap(\.value.title).sorted())
      #expect(sessions.values.count == expected.count)
      #expect(sessions.mapValues(\.endedAt) == expected.mapValues(\.endedAt))
      for number in 0..<8 { #expect(sessions[id(number)] == expected[id(number)]) }
    }
    // Two that hold the same are the same, however they came by it.
    var again: Memory.PastSessions = [:]
    for (id, session) in expected { again[id] = session }
    #expect(again == sessions)
  }

  /// A look sees the running ones again. Whoever shows what the look before found has a copy of
  /// all of them meanwhile.
  @Test func `to change a running one does not copy thousands that have ended`() {
    var memories = [10, 12_000].map { count in
      var memory = Memory.empty
      for number in 0..<count { memory.sessions[id(number)] = session(number) }
      memory.sessions[id(-1)] = session(-1, endedAt: nil)
      return memory
    }

    // In turns, so that whatever slows the Mac down slows down both.
    var times: [[UInt64]] = [[], []]
    for look in 0..<60 {
      let shown = memories[look % 2]
      times[look % 2].append(
        cpuTime {
          for second in 0..<30 {
            memories[look % 2].sessions[id(-1)]?.lastSeenAt = epoch.addingTimeInterval(
              Double(30 * look + second))
          }
        })
      withExtendedLifetime(shown) {}
    }

    #expect(ratio(of: times[1], to: times[0]) < 2)
  }
}
