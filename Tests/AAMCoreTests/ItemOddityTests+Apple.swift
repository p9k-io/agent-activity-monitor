import AAMCore
import Testing

/// Background items that carry a name of Apple because Apple has made them. Apple has more programs
/// than those of macOS, and launchd starts most items only when somebody asks for them.
extension ItemOddityTests {
  static let agent = "/Library/Example/agent"
  static let other = "/Library/Example/other"

  /// What is told about an item with a name of Apple.
  ///
  /// - Parameters:
  ///   - signers: Who signed which file. Nil when nobody has read it yet. Any other one is not there.
  ///   - running: What launchd runs for the item right now, by its path.
  private static func told(
    of item: LaunchItem, signed signers: [String: CodeSigner?], running: String? = nil
  ) -> [Oddity.Kind] {
    let scene = Scene(
      processes: [.make(200, path: running ?? "/Library/Example/beside")],
      launch: LaunchState(
        readAt: Scene.now,
        person: .init(
          labelByPID: [200: running == nil ? "com.example.beside" : item.label],
          items: [item.label: item])),
      signatures: signers.compactMapValues { $0.map { ProgramOddityTests.signed($0) } })
    return scene.odd(unread: Set(signers.filter { $0.value == nil }.keys))
      .filter { $0.item != nil }.map(\.kind)
  }

  @Test(
    arguments: [
      (agent, .apple, false),
      // What comes with macOS runs for anybody.
      ("/bin/sh", .apple, true),
      (agent, .developer(name: "Example Inc.", team: nil), true), (agent, .localOnly, true),
      (agent, .unsigned, true), (agent, ProgramOddityTests.broken, true),
      // It is gone, or macOS cannot read it.
      (agent, .unreadable, true),
      // That is known a moment later. Until then nothing is said, as with any program.
      (agent, nil, false),
    ] as [(String, CodeSigner?, Bool)])
  func `an item does not pose as Apple's when Apple has made its program, whether that runs or not`(
    program: String, signer: CodeSigner?, isOdd: Bool
  ) {
    let item = Self.item(Self.posing, program: program)
    let kinds: [Oddity.Kind] = isOdd ? [.poses] : []

    #expect(Self.told(of: item, signed: [program: signer]) == kinds)
    #expect(Self.told(of: item, signed: [program: signer], running: program) == kinds)
    // It turns into something else once it has started.
    #expect(Self.told(of: item, signed: [program: signer], running: "/bin/zsh") == kinds)
  }

  /// A shell starts what Apple has made, and maybe something else beside it.
  @Test(
    arguments: [
      ([agent], .localOnly, false), ([other, agent], .apple, false),
      ([agent, other], .localOnly, true), ([other, agent], .localOnly, true),
      ([agent, other], nil, false),
      // Its code names no program.
      ([], .apple, true),
    ] as [([String], CodeSigner?, Bool)])
  func `everything an item runs has to come from Apple`(
    others: [String], signer: CodeSigner?, isOdd: Bool
  ) {
    let item = Self.item(Self.posing, program: "/bin/sh", others: others)

    #expect(
      Self.told(of: item, signed: ["/bin/sh": .apple, Self.agent: .apple, Self.other: signer])
        == (isOdd ? [.poses] : []))
  }

  /// What nobody has read yet changes nothing about what somebody else has made.
  @Test func `one program of somebody else is enough, whatever is known about the rest`() {
    let item = Self.item(Self.posing, program: Self.agent, script: Self.other)

    #expect(Self.told(of: item, signed: [Self.agent: nil, Self.other: .localOnly]) == [.poses])
    #expect(Self.told(of: item, signed: [Self.agent: .localOnly, Self.other: nil]) == [.poses])
  }

  /// Anybody can give a link any name, and whoever asks who signed it hears of what is behind it.
  @Test(arguments: [("/bin/sh", true), (other, true), ("/Library/Example/1.0/agent", false)])
  func `a link shows no more than what it leads to`(place: String, isOdd: Bool) {
    let item = Self.item(Self.posing, program: Self.agent, links: [Self.agent: place])
    let signers: [String: CodeSigner?] = [
      Self.agent: .apple, "/bin/sh": .apple, "/Library/Example/1.0/agent": .apple,
      Self.other: .localOnly,
    ]

    #expect(Self.told(of: item, signed: signers) == (isOdd ? [.poses] : []))
  }

  /// To read a file takes a while, and most of them would tell nothing.
  @Test func `nobody asks who signed a program when the answer would change nothing`() {
    let folder = "/Library/Example/"
    let items = [
      Self.item(Self.posing, program: "/bin/sh", others: [Self.agent]),
      Self.item(program: folder + "sync"),
      Self.item("com.apple.macos", program: folder + "macos", isApple: true),
      // Nobody has switched it on.
      Self.item(
        "com.apple.resting", in: "/Applications/Example.app/Contents/Library/LaunchAgents/",
        program: folder + "resting"),
      // A program of Apple runs for it.
      Self.item("com.apple.running", program: folder + "running"),
    ]
    let daemon = Self.item(
      "com.apple.daemon", in: "/Library/LaunchDaemons/", program: folder + "daemon",
      isSystemWide: true)
    let scene = Scene(processes: [.make(200, path: Self.other)])
    var asked: [String] = []
    let odd = OddityRules().judge(
      scene.reading,
      launch: LaunchState(
        readAt: Scene.now,
        person: .init(
          labelByPID: [200: "com.apple.running"],
          items: Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0) })),
        system: .init(items: [daemon.label: daemon])),
      index: AttributionIndex(memory: scene.knownMemory), history: OddityHistory(),
      now: Scene.now, signature: { _ in ProgramOddityTests.signed(.apple) },
      signatureOfFile: { path in
        asked.append(path)
        return nil
      })

    #expect(asked.sorted() == [Self.agent, folder + "daemon"])
    #expect(odd == [])
  }
}
