import AAMCore
import CoreFoundation
import Foundation
import Testing

@testable import AAMPlatform

struct StartupInventoryTests {
  @Test func `missing process evidence does not erase the launchd PID`() throws {
    let disk = try TemporaryDirectory()
    let items = LaunchdItems(
      root: disk.url, home: disk.url.appending(path: "home"), user: "example",
      tool: LaunchdItems.list, systemJobs: { .init() })
    let inventory = items.inventory(
      readAt: .distantPast, listing: "PID\tStatus\tLabel\n71\t0\tcom.example.sync\n",
      processes: nil)
    #expect(inventory.unavailableSources == [.processTable])
    #expect(inventory.rows.first?.state == .running(pid: 71))
    #expect(inventory.rows.first?.startedAt == nil)
  }

  @Test func `the inventory decodes only launch conditions and no payloads`() throws {
    let data = try PropertyListSerialization.data(
      fromPropertyList: [
        "Label": "com.example.clock", "KeepAlive": ["SuccessfulExit": false],
        "StartInterval": 60, "StartCalendarInterval": [["Minute": 30]],
        "MachServices": ["private-service": true], "WatchPaths": ["/private-example"],
        "QueueDirectories": [String](), "EnvironmentVariables": ["Example": "private-value"],
        "ProgramArguments": ["private-argument"], "LimitLoadToSessionType": ["Background"],
      ] as [String: Any], format: .binary, options: 0)
    let fields = try PropertyListDecoder().decode(StartupPropertyList.self, from: data)
    #expect(fields.label == "com.example.clock")
    #expect(fields.restart == .unlessCleanExit)
    #expect(fields.everySeconds == 60)
    #expect(fields.hasSchedule)
    #expect(fields.triggers == [.request, .changedFile])
    #expect(fields.runsWithoutDesktop)
    #expect(!String(reflecting: fields).contains("private-"))
  }

  @Test func `an unavailable user listing preserves system jobs and readable files`() throws {
    let disk = try TemporaryDirectory()
    try disk.file(
      "Library/LaunchAgents/item.plist",
      """
      <plist version="1.0"><dict>
      <key>Label</key><string>com.example.item</string>
      <key>RunAtLoad</key><true/>
      <key>Program</key><string>/example/unused</string>
      <key>ProgramArguments</key><array><string>private-argument</string></array>
      <key>EnvironmentVariables</key><dict><key>Example</key><string>private-value</string></dict>
      </dict></plist>
      """)
    try disk.file("Library/LaunchDaemons/bad.plist", "broken")
    let items = LaunchdItems(
      root: disk.url, home: disk.url.appending(path: "home"), user: "example",
      tool: LaunchdItems.list, systemJobs: { .init(lastExit: ["com.example.other": 1]) })
    let inventory = items.inventory(readAt: .distantPast, listing: nil, processes: [])
    #expect(inventory.unavailableSources == [.userJobList, .propertyList])
    #expect(inventory.rows.count == 2)
    let row = try #require(inventory.rows.first { $0.domain == .person })
    #expect(row.state == .unknown)
    #expect(row.item?.triggers == [.load])
    #expect(row.item?.program == nil)
    #expect(!String(reflecting: inventory).contains("private-"))
    #expect(inventory.rows.first { $0.domain == .system }?.lastExit == 1)
  }

  @Test func `an empty filtered listing differs from a malformed answer`() throws {
    let disk = try TemporaryDirectory()
    let items = LaunchdItems(
      root: disk.url, home: disk.url.appending(path: "home"), user: "example",
      tool: LaunchdItems.list, systemJobs: { nil })
    let empty = items.inventory(
      readAt: .distantPast, listing: "PID\tStatus\tLabel\n42\t0\tapplication.example.1.2\n",
      processes: [])
    #expect(empty.rows.isEmpty)
    #expect(empty.unavailableSources == [.serviceManagement])
    let broken = items.inventory(readAt: .distantPast, listing: "unexpected", processes: [])
    #expect(broken.unavailableSources == [.userJobList, .serviceManagement])
  }

  @Test func `a registered system item can have neither a process nor a previous exit`() throws {
    let label = "com.example.waiting"
    let jobs: [[String: Any]] = [["Label": label]]
    let system = try #require(SystemJobs.domain(in: jobs as CFArray, includeWaiting: true))
    let inventory = LaunchInventory(
      readAt: Date(timeIntervalSince1970: 1_800_000_000), person: nil, system: system,
      files: [], processes: [])

    let row = try #require(inventory.rows.first)
    #expect(row.label == label)
    #expect(row.domain == .system)
    #expect(row.sources == [.serviceManagement])
    #expect(row.state == .notRunning)
    #expect(row.lastExit == nil)
    #expect(row.startedAt == nil)
  }
}
