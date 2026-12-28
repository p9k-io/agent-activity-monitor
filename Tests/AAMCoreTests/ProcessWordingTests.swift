import AAMCore
import Foundation
import Testing

/// How the app, the command line tool and the MCP server word what they know about a process.
struct ProcessWordingTests {
  static let project = Project(root: "/work/alpha")

  static let owners: [(belonging: Belonging, kind: String, label: String)] = [
    (
      .session(
        SessionID(harness: .claudeCode, value: "a"), title: "Fix the login", project: project),
      "session", "Fix the login"
    ),
    (.engine(.openCode), "engine", "OpenCode"),
    (.project(project), "project", "alpha"),
    (.application("Example Browser"), "application", "Example Browser"),
    (.backgroundItem("com.example.sync"), "backgroundItem", "com.example.sync"),
    (.macOS, "macOS", "macOS"),
    (.otherUser(0), "otherUser", "root"),
    (.otherUser(502), "otherUser", "Another user"),
    (.unknown, "unknown", "Nobody known"),
  ]

  @Test(arguments: owners)
  func `whoever a process belongs to has a name`(
    belonging: Belonging, kind: String, label: String
  ) {
    #expect(belonging.kind == kind)
    #expect(belonging.label == label)
  }

  @Test func `a Verdict is called what the app calls it`() {
    #expect(
      Verdict.Kind.allCases.map(\.label) == [
        "Can go", "Your call", "In use", "Comes back", "Leave it",
      ])
  }

  @Test(arguments: [
    (0, "0 MB/s"), (-1, "0 MB/s"), (.nan, "0 MB/s"), (.infinity, "0 MB/s"), (40_000, "0 MB/s"),
    (100_000, "0.1 MB/s"), (5_000_000, "5 MB/s"), (5_340_000, "5.3 MB/s"),
    (164_400_000, "164 MB/s"), (999_600_000, "1 GB/s"), (1_240_000_000, "1.2 GB/s"),
  ])
  func `what a disk moves in a second is told as exactly as anybody wants to know`(
    bytesPerSecond: Double, text: String
  ) {
    #expect(Format.rate(bytesPerSecond, locale: Locale(identifier: "en_US")) == text)
  }

  @Test func `a column of a table has a dash for next to nothing`() {
    let english = Locale(identifier: "en_US")

    #expect(Format.shortRate(99_000, locale: english) == "–")
    #expect(Format.shortRate(.nan, locale: english) == "–")
    #expect(Format.shortRate(5_340_000, locale: english) == "5.3 MB/s")
  }

  @Test func `a port is heard on this Mac or in the network`() {
    #expect([Reach.thisMac, .network].map(\.label) == ["This Mac", "Network"])
  }
}
