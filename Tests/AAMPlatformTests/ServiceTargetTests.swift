import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct ServiceTargetTests {
  @Test func `concurrent launch readers cannot suppress each other's listings`() {
    let readers = [
      LaunchdItems.list, LaunchdItems.startupList, LaunchdItems.inventoryList,
      LaunchdItems.servicesList, LaunchdItems.controlList,
    ]
    #expect(Set(readers.map(ObjectIdentifier.init)).count == readers.count)
    #expect(LaunchdItems.servicesList === LaunchdItems.servicesList)
  }

  @Test func freshFilesAndIndependentRegistrations() throws {
    let disk = try TemporaryDirectory()
    let root = disk.url
    let home = try disk.directory("Users/example")
    try disk.directory("Applications")
    let path = "Users/example/Library/LaunchAgents/worker.plist"
    func write(_ program: String) throws {
      try disk.file(
        path,
        """
        <plist version="1.0"><dict><key>Label</key><string>org.example.worker</string>
        <key>ProgramArguments</key><array><string>\(program)</string><string>private-argument</string></array>
        <key>RunAtLoad</key><true/></dict></plist>
        """)
    }
    try write("/example/bin/worker")
    let files = ServiceFiles(mounts: [], root: root.path)
    let source = LaunchdItems(
      root: root, home: home, user: "example", tool: LaunchdItems.list, systemJobs: { .init() })
    let missing = source.inventory(
      readAt: epoch, listing: nil, processes: [], serviceFiles: files)
    let row = try #require(missing.rows.first)
    #expect(row.item?.program == "/example/bin/worker")
    #expect(row.item?.triggers == [.load])
    #expect(!String(reflecting: missing).contains("private-argument"))
    #expect(row.state == .unknown)
    #expect(row.sources == [.propertyList])
    #expect(missing.unavailableSources == [.userJobList])
    try write("/example/bin/newone")
    let fresh = source.inventory(
      readAt: epoch, listing: "PID\tStatus\tLabel\n72\t0\torg.example.worker\n",
      processes: [.init(pid: 72, startedAt: epoch.addingTimeInterval(-5))], serviceFiles: files)
    #expect(fresh.unavailableSources.isEmpty)
    #expect(fresh.rows.first?.item?.program == "/example/bin/newone")
    #expect(fresh.rows.first?.state == .running(pid: 72))
    #expect(fresh.rows.first?.startedAt == epoch.addingTimeInterval(-5))
    try disk.file(path, "bad")
    let broken = source.inventory(
      readAt: epoch, listing: "PID\tStatus\tLabel\n-\t0\torg.example.worker\n", processes: [],
      serviceFiles: files)
    #expect(broken.unavailableSources == [.propertyList])
    #expect(broken.rows.first?.item == nil)
    #expect(broken.rows.first?.state == .notRunning)
  }

  @Test func skipUnsafeFilesAndFolders() throws {
    let disk = try TemporaryDirectory()
    let folder = try disk.directory("Library/LaunchAgents")
    let file = try disk.file("Library/LaunchAgents/worker.plist", "synthetic")
    let link = folder.appending(path: "link.plist")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    let parent = disk.url.appending(path: "Applications")
    try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: folder)
    let safe = ServiceFiles(mounts: [], root: disk.url.path)
    #expect(safe.read(file.path) != nil)
    #expect(safe.read(link.path) == nil)
    #expect(safe.names(parent.path) == nil)
    #expect(safe.read(folder.path + "/../LaunchAgents/worker.plist") == nil)
    #expect(safe.read(file.path + "\0suffix") == nil)
    for mounts in [nil, [folder.path], ["/System/Volumes/Data" + folder.path]] as [[String]?] {
      let blocked = ServiceFiles(mounts: mounts, root: disk.url.path)
      #expect(blocked.read(file.path) == nil)
      #expect(blocked.names(folder.path) == nil)
    }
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
