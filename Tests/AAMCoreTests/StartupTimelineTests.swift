import AAMCore
import Foundation
import Testing

struct StartupTimelineTests {
  private let finder = "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"
  private let dock = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"

  @Test func `conflicting process identities and a login before boot are unknown`() {
    let timeline = StartupTimeline(
      boot: epoch, consoleLogin: epoch.addingTimeInterval(-1), userID: 501,
      processes: [
        .make(51, path: finder, startedAfter: 10),
        .make(52, path: finder, startedAfter: 20),
        .make(53, path: dock, startedAfter: -2),
      ])
    #expect(timeline.consoleLogin == nil)
    #expect(timeline.finder == nil)
    #expect(timeline.dock == nil)
  }

  @Test func `the current Finder can start long after login and the Dock`() {
    let login = epoch.addingTimeInterval(3600)
    let timeline = StartupTimeline(
      boot: epoch, consoleLogin: login, userID: 501,
      processes: [
        .make(20, path: dock, startedAfter: 3602),
        .make(21, path: finder, startedAfter: 3603, zombie: true),
        .make(22, path: finder, startedAfter: 7200),
      ])

    #expect(timeline.boot?.time == epoch)
    #expect(timeline.boot?.source == .kernelBootTime)
    #expect(timeline.consoleLogin?.time == login)
    #expect(timeline.consoleLogin?.source == .consoleLogin)
    #expect(timeline.dock?.time == login.addingTimeInterval(2))
    #expect(timeline.dock?.source == .processStart(pid: 20))
    #expect(timeline.finder?.time == epoch.addingTimeInterval(7200))
    #expect(timeline.finder?.source == .processStart(pid: 22))
  }

  @Test func `another login on the same boot excludes earlier processes and other accounts`() {
    let login = epoch.addingTimeInterval(600)
    let timeline = StartupTimeline(
      boot: epoch, consoleLogin: login, userID: 501,
      processes: [
        .make(30, path: finder, startedAfter: 12),
        .make(31, path: finder, user: 502, startedAfter: 601),
        .make(32, path: "/example/Finder", startedAfter: 602),
        .make(33, path: dock, startedAfter: 603),
      ])

    #expect(timeline.boot?.time == epoch)
    #expect(timeline.consoleLogin?.time == login)
    #expect(timeline.finder == nil)
    #expect(timeline.dock?.time == login.addingTimeInterval(3))
  }

  @Test func `a process does not supply a missing boot or login time`() {
    let timeline = StartupTimeline(
      boot: nil, consoleLogin: nil, userID: 501,
      processes: [.make(40, path: finder, startedAfter: 90)])

    #expect(timeline.boot == nil)
    #expect(timeline.consoleLogin == nil)
    #expect(timeline.finder?.time == epoch.addingTimeInterval(90))
    #expect(timeline.dock == nil)
  }
}
