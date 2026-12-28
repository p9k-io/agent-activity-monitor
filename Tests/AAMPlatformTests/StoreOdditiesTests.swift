import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// When a background item was seen for the first time, and what a person said is fine.
struct StoreOdditiesTests {
  static let agents = "/Users/me/Library/LaunchAgents/"
  static let daemons = "/Library/LaunchDaemons/"

  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  static func domain(
    _ labels: [String], in folder: String, isApple: Bool = false, isLoaded: Bool = true
  ) -> LaunchState.Domain {
    LaunchState.Domain(
      lastExit: Dictionary(uniqueKeysWithValues: isLoaded ? labels.map { ($0, 0) } : []),
      items: Dictionary(
        uniqueKeysWithValues: labels.map {
          (
            $0,
            LaunchItem(
              label: $0, file: folder + $0 + ".plist", program: nil, isApple: isApple,
              isSystemWide: folder.hasSuffix("Daemons/"))
          )
        }))
  }

  /// What launchd says so many minutes after the first time.
  static func state(
    after minutes: Double, person: [String] = [], system: [String]? = []
  ) -> LaunchState {
    LaunchState(
      readAt: epoch + minutes * 60, person: domain(person, in: agents),
      system: system.map { domain($0, in: daemons) })
  }

  // MARK: The first sight

  @Test func `what was there when the app ran for the first time is not new`() throws {
    let store = try Store(url: url)

    try store.note(Self.state(after: 0, person: ["one", "two"], system: ["three"]))
    #expect(try store.appeared() == [:])

    try store.note(Self.state(after: 60, person: ["one", "two", "four"], system: ["three"]))
    try store.note(Self.state(after: 120, person: ["one", "four"], system: ["three", "five"]))
    let appeared = [
      Self.agents + "four.plist": epoch + 3600, Self.daemons + "five.plist": epoch + 7200,
    ]
    #expect(try store.appeared() == appeared)
    // The command line tool asks as well, and the app asks again when it has started again.
    #expect(try Store(url: url).appeared() == appeared)
  }

  @Test func `on a Mac without any item the first one is new`() throws {
    let store = try Store(url: url)

    try store.note(Self.state(after: 0))
    try store.note(Self.state(after: 60, person: ["one"]))

    #expect(try store.appeared() == [Self.agents + "one.plist": epoch + 3600])
  }

  /// Taken for a first run without any, the silence would make all of them new.
  @Test func `what launchd did not tell about at first is not new later on`() throws {
    let store = try Store(url: url)

    try store.note(Self.state(after: 0, person: ["one"], system: nil))
    try store.note(Self.state(after: 60, person: ["one"], system: ["two"]))
    #expect(try store.appeared() == [:])

    try store.note(Self.state(after: 120, person: ["one"], system: ["two", "three"]))
    #expect(try store.appeared() == [Self.daemons + "three.plist": epoch + 7200])
  }

  @Test func `nobody notes what comes with macOS, nor what an application only brings along`()
    throws
  {
    let store = try Store(url: url)
    try store.note(Self.state(after: 0))
    let brought = "/Applications/Example.app/Contents/Library/LaunchAgents/"

    try store.note(
      LaunchState(
        readAt: epoch + 60,
        person: Self.domain(
          ["com.apple.example"], in: "/System/Library/LaunchAgents/", isApple: true),
        system: Self.domain(["resting"], in: brought, isLoaded: false)))
    #expect(try store.appeared() == [:])

    // Now a person wants it to run.
    try store.note(LaunchState(readAt: epoch + 120, person: Self.domain(["resting"], in: brought)))
    #expect(try store.appeared() == [brought + "resting.plist": epoch + 120])
  }

  @Test func `an item that is gone and comes back is new again`() throws {
    let store = try Store(url: url)
    try store.note(Self.state(after: 0, person: ["one", "two"]))

    try store.forget([Self.agents + "one.plist"])
    try store.note(Self.state(after: 60, person: ["one", "two"]))

    #expect(try store.appeared() == [Self.agents + "one.plist": epoch + 3600])
  }

  // MARK: This Is Fine

  @Test func `what a person said is fine is kept for good`() throws {
    let store = try Store(url: url)
    #expect(try store.dismissed() == [])

    try store.dismiss("poses /opt/bin/one 1 2.3", at: epoch)
    try store.dismiss("unsigned /opt/bin/two 1 2.3", at: epoch)
    try store.dismiss("unsigned /opt/bin/two 1 2.3", at: epoch + 60)
    try store.prune(before: epoch + 1e6)
    try store.pruneCleanup(before: epoch + 1e6, running: [])

    #expect(
      try Store(url: url).dismissed()
        == ["poses /opt/bin/one 1 2.3", "unsigned /opt/bin/two 1 2.3"])
  }

  // MARK: The file

  @Test func `what cannot be read is told from nothing`() throws {
    let store = try Store(url: url)
    try Database(url: url).execute("DROP TABLE launch_items; DROP TABLE dismissed")

    #expect(throws: (any Error).self) { try store.appeared() }
    #expect(throws: (any Error).self) { try store.dismissed() }
  }
}
