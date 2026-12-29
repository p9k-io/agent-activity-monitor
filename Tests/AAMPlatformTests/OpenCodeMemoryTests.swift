import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What thousands of remembered Sessions have to do with the conversations that run now.
struct OpenCodeMemoryTests {
  typealias Scene = OpenCodeScene

  /// Memory of so many Sessions that ended. Each has claimed something of its own.
  private func memory(sessions count: Int) -> Memory {
    var memory = Memory.empty
    for number in 0..<count {
      let harness: HarnessID = number.isMultiple(of: 2) ? .openCode : .claudeCode
      memory.sessions[SessionID(harness: harness, value: "past-\(number)")] = Memory.PastSession(
        project: Project(root: "/work/project-\(number)"), title: nil,
        markers: [Scene.marker: ["past-\(number)"], Scene.claudeMarker: ["claude-\(number)"]],
        lastSeenAt: epoch, endedAt: epoch)
    }
    return memory
  }

  @Test func `twelve thousand remembered Sessions do not make reading take twice as long`() throws {
    let scene = try Scene()
    try scene.home.add("ses_a", busy: 10, idle: 20)
    let processes =
      [Scene.window(10, ["-s", "ses_a"]), Scene.server(11, of: 10)]
      + (Int32(20)..<60).map { Scene.tool($0, below: 11, for: "ses_a") }
    let snapshot = Scene.snapshot(processes, at: 1000)
    let known = [10, 12_000].map { count in
      let memory = memory(sessions: count)
      return (memory: memory, index: AttributionIndex(memory: memory))
    }

    // In turns, so that whatever slows the Mac down slows down both.
    var times: [[UInt64]] = [[], []]
    for look in 0..<30 {
      let (memory, index) = known[look % 2]
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let reading = scene.adapter.read(snapshot, remembering: memory, index: index)
      times[look % 2].append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    }

    let (few, many) = (times[0].sorted()[7], times[1].sorted()[7])
    #expect(many < 2 * few)
  }

  /// A version before this one may have claimed something under another name.
  @Test func `what a Session has claimed is found under whatever name it was claimed`() throws {
    let scene = try Scene()
    try scene.home.add("ses_a", busy: 10, idle: 20)
    try scene.home.add("ses_b", busy: 10, idle: 990)
    var memory = Memory.empty
    memory.sessions[SessionID(harness: .openCode, value: "ses_a")] = Memory.PastSession(
      project: Project(root: "/work/alpha"), title: nil,
      markers: ["EARLIER_NAME": ["claude-1"]], lastSeenAt: epoch, endedAt: nil)
    let window = Scene.window(10, ["-s", "ses_a"])
    let left = Scene.tool(20, claude: "claude-1")

    let reading = scene.read([window, left], remembering: memory)

    #expect(reading.sessions.first?.markers[Scene.claudeMarker] == ["claude-1"])
    #expect(reading.unknownMarkers == [:])
  }
}
