import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct ServiceTargetTests {
  @Test func `cached files cannot stand in for unavailable registrations or stale PIDs`() throws {
    let item = LaunchItem(
      label: "org.example.worker", file: "/example/Library/LaunchAgents/worker.plist",
      program: "/example/bin/worker", triggers: [.load])
    let cached = LaunchState(
      readAt: epoch.addingTimeInterval(-60),
      person: .init(labelByPID: [71: item.label], items: [item.label: item]))
    let root = URL(filePath: "/example", directoryHint: .isDirectory)
    let source = LaunchdItems(
      root: root, home: root, user: "example", tool: LaunchdItems.list, systemJobs: { nil })
    let missing = source.inventory(
      readAt: epoch, listing: nil, processes: [], registrationsOnly: true, cached: cached)
    let row = try #require(missing.rows.first)
    #expect(row.item == item)
    #expect(row.state == .unknown)
    #expect(row.sources == [.propertyList])
    #expect(missing.unavailableSources == [.propertyList, .serviceManagement, .userJobList])
    let fresh = source.inventory(
      readAt: epoch, listing: "PID\tStatus\tLabel\n72\t0\torg.example.worker\n",
      processes: [.init(pid: 72, startedAt: epoch.addingTimeInterval(-5))], registrationsOnly: true,
      cached: cached)
    #expect(fresh.rows.first?.state == .running(pid: 72))
    #expect(fresh.rows.first?.startedAt == epoch.addingTimeInterval(-5))
  }

  @Test(arguments: [
    "/Volumes/Example/bin/server", "/Network/Example/tool", "/net/example/tool",
    "/opt/../Volumes/Example/tool", "/opt/homebrew/linked/tool", "/opt/homebrew/linked",
    "/OPT/HOMEBREW/LINKED/tool", "/opt/homebrew/\0suffix", "worker", "/Users/example/worker",
  ])
  func `untrusted paths do not reach the file system`(path: String) {
    let result = ServiceTargets.check(path, mounts: ["/opt/homebrew/linked"]) { _ in
      Issue.record("Unexpected file lookup")
      return .missing
    }
    #expect(result == .unknown)
  }

  @Test func `without a mount list even local paths stay unknown`() {
    let result = ServiceTargets.check("/usr/local/bin/example", mounts: nil) { _ in
      Issue.record("Unexpected file lookup")
      return .missing
    }
    #expect(result == .unknown)
  }

  @Test func `a mount under the data volume also blocks the shorter path`() {
    let result = ServiceTargets.check(
      "/Library/Example/tool", mounts: ["/System/Volumes/Data/Library/Example"]
    ) { _ in
      Issue.record("Unexpected file lookup")
      return .missing
    }
    #expect(result == .unknown)
  }

  @Test func `mounts are compared by complete path components`() {
    let path = "/usr/local/bin/example"
    let result = ServiceTargets.check(path, mounts: ["/usr/local/b"]) {
      #expect($0 == path)
      return .missing
    }
    #expect(result == .missing)
  }
}
