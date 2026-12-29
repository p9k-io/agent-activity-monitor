import Testing

@testable import AAMCore

/// What a person finds when they type something into the search field of the ports.
struct PortSearchTests {
  static let all: [UInt16] = [631, 3283, 4096, 5173, 5432, 5433, 8080]

  static func found(_ text: String, in scene: VerdictScene = PortScene.mac) -> [UInt16] {
    PortScene.list(scene).taken.filter(PortSearch(text).finds).map(\.port)
  }

  static let finds: [(text: String, ports: [UInt16])] = [
    // A number finds the ports that begin with it.
    ("5", [5173, 5432, 5433]), ("54", [5432, 5433]), ("5173", [5173]),
    // Neither the end of a port, nor a process identifier.
    ("173", []), ("200", []),
    // After a colon it finds exactly this one. Without the number yet, whoever has a port at all.
    (":5173", [5173]), (":517", []), (":99999", []), (":", all),
    // The program, and the part of it.
    ("vite", [5173]), ("opencode", [4096]), ("server", [4096]), ("somebody", [5433]),
    // Whom it belongs to: the Session, its Project, macOS, somebody else.
    ("checkout redesign", [5173]), ("storefront", [5173]), ("macos", [631, 3283]),
    ("another user", [5432]),
    // Whatever the case and the accents.
    ("CAFE", [8080]), ("café", [8080]), ("Vite", [5173]),
    // Every word counts, in any order, and a number is one as well.
    ("redesign vite", [5173]), ("  vite \t 51 ", [5173]), ("vite :5173", [5173]),
    ("vite 80", []), ("nothing like it", []),
  ]

  @Test(arguments: finds)
  func `a port is found by its number, by who holds it and by whom that belongs to`(
    text: String, ports: [UInt16]
  ) {
    #expect(Self.found(text) == ports)
  }

  /// `05173` is not how anybody writes a port, so it is not taken for a question about one.
  @Test(arguments: ["05173", "+5173", ":05173", "-5173", "5173.0"])
  func `what only looks like a number finds nothing`(text: String) {
    #expect(Self.found(text) == [])
    #expect(PortSearch(text).port == nil)
  }

  @Test func `a number can be a part of a name too`() {
    let scene = VerdictScene(
      processes: [], sockets: SocketTable(),
      foreign: [ForeignListener(pid: 900, name: "example-8000", port: 9000, reach: .thisMac)])

    #expect(Self.found("8000", in: scene) == [9000])
    #expect(Self.found(":8000", in: scene) == [])
  }

  @Test func `nothing is looked for without a word`() {
    #expect(Self.found("") == Self.all)
    #expect(Self.found("  \n") == Self.all)
    #expect(PortSearch(" ").isEmpty)
    #expect(!PortSearch(":").isEmpty)
  }

  static let questions: [(text: String, port: UInt16?)] = [
    ("3000", 3000), (":3000", 3000), (" 3000\n", 3000), ("1", 1), ("65535", 65535),
    // As a Japanese keyboard writes it.
    ("３０００", 3000),
    // There are no such ports.
    ("0", nil), (":0", nil), ("65536", nil),
    // This asks about something else as well.
    ("3000 vite", nil), ("3000 3001", nil), ("vite", nil), (":", nil), ("", nil),
  ]

  @Test(arguments: questions)
  func `a search for nothing but a port is a question about it`(text: String, port: UInt16?) {
    #expect(PortSearch(text).port == port)
  }
}
