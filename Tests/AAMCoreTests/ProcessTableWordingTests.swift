import Foundation
import Testing

@testable import AAMCore

/// The words around the lines of the table of processes.
struct ProcessTableWordingTests {
  typealias Scene = VerdictScene

  @Test func `whatever a person can choose has its word`() {
    #expect(ProcessFilter.allCases.map(\.label) == ["All", "Mine", "Can go", "Slowed"])
    #expect(ProcessLayout.allCases.map(\.label) == ["List", "Tree"])
    #expect(
      ProcessOrder.Column.allCases.map(\.title) == [
        "Name", "Verdict", "CPU", "Memory", "Disk", "Idle", "Ports", "Belongs to", "PID",
      ])
  }

  @Test func `a column says whether it counts what a process has started`() {
    let tree = "With what each process started. The inspector shows the process alone."
    let list = "Each process alone, without what it started."

    for column in [ProcessOrder.Column.cpu, .memory, .disk] {
      #expect(column.help(in: .tree) == tree)
      #expect(column.help(in: .list) == list)
    }
    let idle =
      "How long it has used neither the CPU nor the disk. Work of the graphics card alone cannot "
      + "be seen."
    #expect(ProcessOrder.Column.idle.help(in: .tree) == "\(idle)\n\(tree)")
    #expect(ProcessOrder.Column.idle.help(in: .list) == "\(idle)\n\(list)")
    #expect(ProcessOrder.Column.name.help(in: .tree) == nil)
  }

  // MARK: When there are no lines

  /// What stands in place of the lines.
  static func nothing(
    _ change: (inout ProcessQuestion) -> Void, at scene: Scene = ProcessFilterTests.login
  ) -> [String]? {
    scene.listing(change).nothing.map { [$0.title, $0.text] }
  }

  @Test func `a filter that finds nothing says what it is for`() {
    #expect(Self.nothing { $0.filter = .all } == nil)
    #expect(
      Self.nothing { $0.filter = .canGo } == [
        "Nothing can go right now", "Processes nobody needs any more show up here.",
      ])
    #expect(
      Self.nothing { $0.filter = .slowed } == [
        "Nothing is slowed down", "What you slow down shows up here until it has full speed again.",
      ])
  }

  /// Otherwise a person would take what the filter hides for something that does not run.
  @Test func `a search that finds nothing says what is found besides the filter`() {
    func search(_ text: String, _ filter: ProcessFilter) -> (words: [String]?, others: Int) {
      let listing = Self.login.listing {
        $0.search = text
        $0.filter = filter
      }
      return (listing.nothing.map { [$0.title, $0.text] }, listing.foundElsewhere)
    }

    #expect(search("zsh", .mine).words == nil)
    #expect(
      search(" :3000 ", .mine).words
        == ["Nothing found", "No process of yours matches \":3000\"."])
    #expect(search(":3000", .mine).others == 0)
    #expect(
      search("sudo", .mine).words
        == ["Nothing found", "No process of yours matches \"sudo\".\n1 other process does."])
    #expect(search("sudo", .mine).others == 1)
    #expect(
      search("example", .slowed).words
        == ["Nothing found", "Nothing you slowed down matches \"example\".\n4 other processes do."])
    #expect(
      search("zsh", .canGo).words
        == ["Nothing found", "Nothing that can go matches \"zsh\".\n1 other process does."])
    #expect(
      search("nothing like it", .all).words
        == ["Nothing found", "No process matches \"nothing like it\"."])
  }

  static let login = ProcessFilterTests.login
}
