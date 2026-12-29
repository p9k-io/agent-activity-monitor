import AAMCore
import Foundation
import Testing

/// What the section Cleanup lists besides the findings, and what a person can do about each of it.
struct OddityListTests {
  typealias Scene = VerdictScene
  typealias Items = ItemOddityTests

  static func oddity(
    _ kind: Oddity.Kind, id: String = "x", of process: ProcessRecord? = nil,
    item: LaunchItem? = nil
  ) -> Oddity {
    Oddity(
      id: id, kind: kind, subject: "example", explanation: "It is odd.", process: process?.key,
      item: item?.id)
  }

  static func list(
    _ oddities: Oddity..., launch: LaunchState? = nil, running processes: [ProcessRecord] = []
  ) -> OddityList {
    OddityList(of: oddities, launch: launch, tree: ProcessTree(processes))
  }

  // MARK: Where it is listed

  @Test func `background items that fail are apart from everything else`() {
    let list = Self.list(
      Self.oddity(.unsigned, id: "1"), Self.oddity(.newItem, id: "2"),
      Self.oddity(.failing, id: "3"), Self.oddity(.oddPlace, id: "4"),
      Self.oddity(.failing, id: "5"))

    #expect(list.failing.map(\.id) == ["3", "5"])
    #expect(list.worthLooking.map(\.id) == ["1", "2", "4"])
  }

  @Test(arguments: Oddity.Kind.allCases)
  func `every kind is listed once`(kind: Oddity.Kind) {
    let list = Self.list(Self.oddity(kind))

    #expect(list.failing.count + list.worthLooking.count == 1)
    #expect(list.failing.isEmpty == (kind != .failing))
  }

  /// Each of them can be found fine on its own.
  @Test func `several things about one item stay apart`() {
    let item = Items.item(program: "/tmp/sync")
    let odd = Items.odd(Items.knowing(item), OddityHistory(appeared: [item.id: Scene.now]))
    let list = OddityList(of: odd, launch: Items.knowing(item), tree: ProcessTree([]))

    #expect(list.worthLooking.map(\.oddity.kind) == [.oddPlace, .newItem])
    #expect(Set(list.worthLooking.map(\.id)).count == 2)
    #expect(list.worthLooking.map(\.file) == [item.file, item.file])
  }

  // MARK: What a person can do about it

  @Test func `a background item has the file that describes it and the command that ends it`()
    throws
  {
    let item = Items.item()
    let row = try #require(
      Self.list(Self.oddity(.failing, item: item), launch: Items.knowing(item)).failing.first)

    #expect(row.file == Items.file)
    #expect(
      row.stopCommand
        == "launchctl bootout gui/$(id -u)/'com.example.sync'; "
        + "launchctl disable gui/$(id -u)/'com.example.sync'")
  }

  @Test(arguments: [Items.item(isApple: true), Items.item("com.example/sync")])
  func `nobody is given a command for an item that has none`(item: LaunchItem) throws {
    let row = try #require(
      Self.list(Self.oddity(.failing, item: item), launch: Items.knowing(item)).failing.first)

    #expect(row.file == item.file)
    #expect(row.stopCommand == nil)
  }

  /// launchd may not have answered at this very look. Its file is what an item is known by.
  @Test func `an item launchd says nothing about still has its file`() throws {
    let row = try #require(Self.list(Self.oddity(.newItem, item: Items.item())).worthLooking.first)

    #expect(row.file == Items.file)
    #expect(row.stopCommand == nil)
  }

  @Test(arguments: [
    ("/opt/bin/example", "/opt/bin/example"),
    // A person knows the application, and the Finder shows what is in there only when asked to.
    ("/Applications/Example.app/Contents/MacOS/Example", "/Applications/Example.app"),
    // This is about one file in it.
    (
      "/Applications/Example.app/Contents/Helpers/sync",
      "/Applications/Example.app/Contents/Helpers/sync"
    ),
  ])
  func `a program has its own file, also when it has ended since`(path: String, file: String) throws
  {
    let process = ProcessRecord.make(200, path: path)
    let row = try #require(
      Self.list(Self.oddity(.unsigned, of: process), running: [process]).worthLooking.first)

    #expect(row.file == file)
    #expect(row.stopCommand == nil)
  }

  @Test func `there is no file to show when nobody knows its path`() throws {
    let nameless = ProcessRecord.make(200, path: "example")
    // Another program has its number by now.
    let other = ProcessRecord.make(200, path: "/opt/bin/other", startedAfter: 50)

    #expect(
      Self.list(Self.oddity(.unsigned, of: nameless), running: [nameless]).worthLooking
        .map(\.file) == [nil])
    #expect(
      Self.list(Self.oddity(.unsigned, of: nameless), running: [other]).worthLooking.map(\.file)
        == [nil])
  }

  // MARK: This Is Fine

  @Test func `finding something fine cannot be undone, and holds until it changes`() throws {
    let process = ProcessRecord.make(200, path: "/opt/bin/example")
    let list = Self.list(
      Self.oddity(.unsigned, id: "1", of: process),
      Self.oddity(.newItem, id: "2", item: Items.item()),
      Self.oddity(.oddPlace, id: "3", item: Items.item()),
      Self.oddity(.failing, id: "4", item: Items.item()),
      running: [process])

    #expect(
      (list.worthLooking + list.failing).map(\.fineHelp) == [
        "It is not listed again until the program changes. Nothing takes this back.",
        "It is not listed again until the background item changes. Nothing takes this back.",
        // It is about the file in that place as well.
        "It is not listed again until the background item or what it runs changes. "
          + "Nothing takes this back.",
        "It is not listed again until the background item changes, however its next runs end. "
          + "Nothing takes this back.",
      ])
  }
}
