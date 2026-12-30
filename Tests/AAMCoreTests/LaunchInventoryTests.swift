import AAMCore
import Foundation
import Testing

struct LaunchInventoryTests {
  private let label = "com.example.sync"

  @Test func `search finds waiting labels and unregistered files`() {
    let inventory = LaunchInventory(
      readAt: epoch, person: .init(lastExit: ["com.example.waiting": 0]), system: .init(),
      files: [file], processes: [])
    #expect(inventory.rows(matching: " WAITING ").map(\.label) == ["com.example.waiting"])
    #expect(inventory.rows(matching: "sync.plist").map(\.label) == [label])
    #expect(inventory.rows(matching: "  ") == inventory.rows)
    #expect(inventory.rows(matching: "absent").isEmpty)
  }

  @Test func `a PID reported in both domains is ambiguous`() {
    let inventory = LaunchInventory(
      readAt: epoch, person: .init(labelByPID: [71: label]),
      system: .init(labelByPID: [71: "com.example.other"]), files: [],
      processes: [.make(71, startedAfter: -5)])
    #expect(inventory.rows.count == 2)
    #expect(inventory.rows.allSatisfy { $0.startedAt == nil && $0.state == .unknown })
  }

  @Test func `ambiguous process evidence never supplies a start time`() throws {
    let inventory = LaunchInventory(
      readAt: epoch, person: .init(labelByPID: [71: label]), system: nil,
      files: [], processes: [.make(71, startedAfter: -2), .make(71, startedAfter: -1)])
    let row = try #require(inventory.rows.first)
    #expect(row.startedAt == nil)
    #expect(row.sources == [.userJobList])
  }
  private var file: LaunchItem {
    LaunchItem(
      label: label, file: "/example/Library/LaunchAgents/sync.plist", program: nil,
      everySeconds: 300, triggers: [.load])
  }

  @Test func `one label in two domains keeps separate sources and results`() throws {
    let inventory = LaunchInventory(
      readAt: epoch, person: .init(lastExit: [label: 78]),
      system: .init(labelByPID: [71: label], lastExit: [label: -9]),
      files: [file], processes: [.make(71, user: 0, startedAfter: -30)])

    #expect(inventory.rows.count == 2)
    let person = try #require(inventory.rows.first { $0.domain == .person })
    let system = try #require(inventory.rows.first { $0.domain == .system })
    #expect(person.id != system.id)
    #expect(person.label == label)
    #expect(person.state == .notRunning)
    #expect(person.sources == [.userJobList, .propertyList])
    #expect(person.item?.file == file.file)
    #expect(person.item?.triggers == [.load])
    #expect(person.item?.everySeconds == 300)
    #expect(person.startedAt == nil)
    #expect(person.lastExit == 78)
    #expect(system.label == label)
    #expect(system.state == .running(pid: 71))
    #expect(system.sources == [.serviceManagement, .processTable])
    #expect(system.item == nil)
    #expect(system.startedAt == epoch.addingTimeInterval(-30))
    #expect(system.lastExit == -9)
  }

  @Test func `a file alone cannot establish registration when launchd did not answer`() throws {
    let missing = LaunchInventory(
      readAt: epoch, person: nil, system: .init(), files: [file], processes: [])
    let available = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [file], processes: [])

    let row = try #require(missing.rows.first)
    #expect(row.sources == [.propertyList])
    #expect(row.state == .unknown)
    #expect(row.lastExit == nil)
    #expect(row.startedAt == nil)
    #expect(available.rows.first?.state == .notRegistered)
  }

  @Test func `no readable sources differs from a successful empty inventory`() {
    let missing = LaunchInventory(
      readAt: epoch, person: nil, system: nil, files: nil, processes: [])
    let empty = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [], processes: [])

    #expect(missing.rows.isEmpty)
    #expect(missing.unavailableSources == [.userJobList, .serviceManagement, .propertyList])
    #expect(empty.rows.isEmpty)
    #expect(empty.unavailableSources.isEmpty)
  }

  @Test func `a reused PID supplies no start time for the listed item`() throws {
    let inventory = LaunchInventory(
      readAt: epoch, person: .init(labelByPID: [71: label]), system: nil,
      files: [], processes: [.make(71, startedAfter: 1)])

    let row = try #require(inventory.rows.first)
    #expect(row.startedAt == nil)
    #expect(row.sources == [.userJobList])
    #expect(row.lastExit == nil)
  }
}
