import AAMCore
import Foundation
import Testing

/// What is odd about the background items, and which of them fail.
struct ItemOddityTests {
  typealias Scene = VerdictScene

  static let label = "com.example.sync"
  static let folder = "/Users/me/Library/LaunchAgents/"
  static let file = folder + label + ".plist"
  static let program = "/opt/bin/example"
  static let stamp = FileStamp(size: 512, modifiedSeconds: 1_799_000_000, modifiedNanoseconds: 0)

  static func item(
    _ label: String = label, in folder: String = folder, program: String? = program,
    script: String? = nil, restart: LaunchItem.Restart = .never, every seconds: Int? = nil,
    hasSchedule: Bool = false, isApple: Bool = false, isSystemWide: Bool = false,
    fetches: Bool = false, changedAt: Date? = nil
  ) -> LaunchItem {
    LaunchItem(
      label: label, file: folder + label + ".plist", program: program, script: script,
      restart: restart, everySeconds: seconds, hasSchedule: hasSchedule, isApple: isApple,
      isSystemWide: isSystemWide, fetchesOrDecodes: fetches, stamp: stamp, changedAt: changedAt)
  }

  /// A Mac on which launchd knows these items for a person and has started none of them yet.
  static func knowing(
    _ items: LaunchItem..., stamps: [String: FileStamp] = [:]
  ) -> LaunchState {
    LaunchState(
      readAt: Scene.now,
      person: .init(
        lastExit: Dictionary(uniqueKeysWithValues: items.map { ($0.label, 0) }),
        items: Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0) })),
      programs: stamps)
  }

  static func odd(
    _ launch: LaunchState?, _ history: OddityHistory = OddityHistory(),
    on scene: Scene = Scene()
  ) -> [Oddity] {
    scene.with { $0.launch = launch }.odd(history)
  }

  // MARK: Where the program lies

  @Test(
    arguments: [
      "/tmp/sync", "/private/tmp/a/sync", "/var/tmp/sync", "/private/var/tmp/sync",
      "/var/folders/ab/cd12/T/sync", "/private/var/folders/ab/cd12/T/sync",
      "/Users/me/.example/sync", "/Users/me/Library/Application Support/.example/bin/sync",
      "/Library/.example/sync",
      // Only nearly the folder of a tool.
      "/Users/me/.localized/sync", "/Users/me/.cache/example/sync",
    ])
  func `a program from a temporary or a hidden folder is worth a look`(path: String) {
    let odd = Self.odd(Self.knowing(Self.item(program: path)))

    #expect(odd.map(\.kind) == [.oddPlace])
    #expect(odd.first?.subject == "sync")
    #expect(
      odd.first?.explanation == "A background item runs it from a temporary or hidden folder.")
    #expect(odd.first?.item == Self.file)
    #expect(odd.first?.process == nil)
  }

  @Test func `so is a script from there, whatever runs it`() {
    let odd = Self.odd(
      Self.knowing(Self.item(program: "/bin/zsh", script: "/Users/me/.example/sync.sh")))

    #expect(odd.map(\.subject) == ["sync.sh"])
  }

  @Test(
    arguments: [
      program, "/Users/me/Library/Application Support/Example/sync", "/Users/me/bin/sync",
      "/opt/homebrew/opt/redis/bin/redis-server",
      // It is hidden itself, and its folder is not.
      "/Users/me/bin/.sync",
      // Tools of developers live in folders like these.
      "/Users/me/.local/share/uv/tools/example/bin/sync", "/Users/me/.bun/bin/bun",
      "/Users/me/.nvm/versions/node/v22.1.0/bin/node", "/Users/me/.cargo/bin/sync",
      "/Users/me/.opencode/bin/opencode", "/Users/me/.claude/local/claude",
      "/Users/me/.codex/bin/codex", "/Users/me/.cache/opencode/bin/tool",
      "/Users/me/Library/Example/.venv/bin/python", "/Users/me/.t3/runtime/1.0/t3",
      "/Users/me/.hermes/venv/bin/python", "/Users/me/.openclaw/tools/node/bin/node",
      "/Users/me/.virtualenvs/backup/bin/python", "/Users/me/.nodenv/versions/22.1.0/bin/node",
      // People keep their own scripts beside their settings.
      "/Users/me/.config/example/backup.sh",
      // A folder that npm has made.
      "/Users/me/Services/api/node_modules/.bin/tsx",
      // Not a temporary folder, only nearly.
      "/tmpfiles/sync", "/private/var/db/sync",
    ])
  func `a program from anywhere else is not`(path: String) {
    #expect(Self.odd(Self.knowing(Self.item(program: path))) == [])
    #expect(Self.odd(Self.knowing(Self.item(program: "/bin/zsh", script: path))) == [])
  }

  @Test func `what a person keeps in a repository is no hidden place`() {
    let scene = Scene().with {
      $0.projects = ProgramOddityTests.Repositories(roots: [
        "/Users/me/.dotfiles": "/Users/me/.dotfiles", "/private/tmp/clone": "/private/tmp/clone",
      ])
    }
    func kinds(_ path: String) -> [Oddity.Kind] {
      Self.odd(Self.knowing(Self.item(program: path)), on: scene).map(\.kind)
    }

    #expect(kinds("/Users/me/.dotfiles/bin/sync") == [])
    #expect(kinds("/Users/me/.dotfiles-old/bin/sync") == [.oddPlace])
    // What is temporary is gone one day, whatever it is.
    #expect(kinds("/private/tmp/clone/sync") == [.oddPlace])
  }

  // MARK: What it does when it starts

  @Test func `an item that downloads something when it starts is worth a look`() {
    let odd = Self.odd(Self.knowing(Self.item(fetches: true)))

    #expect(
      odd == [
        Oddity(
          id: "fetchesOnStart \(Self.file) 512 1799000000.0", kind: .fetchesOnStart,
          subject: Self.label,
          explanation:
            "A background item downloads or decodes something each time it starts.",
          item: Self.file)
      ])
    #expect(Self.odd(Self.knowing(Self.item())) == [])
  }

  @Test func `an item launchd has not loaded does nothing at all`() {
    let items = [Self.label: Self.item(program: "/tmp/sync", fetches: true)]

    #expect(Self.odd(LaunchState(readAt: Scene.now, person: .init(items: items))) == [])
    // It runs, whatever is known about its last end.
    let running = LaunchState(
      readAt: Scene.now, person: .init(labelByPID: [200: Self.label], items: items))
    #expect(Self.odd(running).map(\.kind) == [.oddPlace, .fetchesOnStart])
  }

  // MARK: New items

  static func appeared(hoursAgo hours: Double, _ file: String = file) -> OddityHistory {
    OddityHistory(appeared: [file: Scene.ago(hours: hours)])
  }

  @Test(
    arguments: [
      (0, "0s"), (0.5, "30m"), (5.5, "5h"), (50, "2d"), (167.9, "6d"), (168, nil), (1000, nil),
    ] as [(Double, String?)])
  func `an item is new for a week`(hours: Double, span: String?) {
    let odd = Self.odd(Self.knowing(Self.item()), Self.appeared(hoursAgo: hours))

    #expect(odd.map(\.kind) == (span == nil ? [] : [.newItem]))
    #expect(
      odd.map(\.explanation) == span.map { ["This background item appeared \($0) ago."] } ?? [])
  }

  @Test func `an item that was there before the app is not new, nor is one nobody knows about`() {
    #expect(
      Self.odd(Self.knowing(Self.item()), Self.appeared(hoursAgo: 1, "/other.plist")) == [])
  }

  /// The app was not running when it came, so it was seen later than it appeared.
  @Test func `how long an item has been there its file knows better`() {
    func explanation(changedAt: Date?) -> String? {
      Self.odd(
        Self.knowing(Self.item(changedAt: changedAt)), Self.appeared(hoursAgo: 1)
      ).first?.explanation
    }

    #expect(
      explanation(changedAt: Scene.ago(hours: 24 * 40))
        == "This background item appeared 40d ago.")
    // It was changed since it was seen.
    #expect(
      explanation(changedAt: Scene.ago(minutes: 5)) == "This background item appeared 1h ago.")
  }

  /// Many applications bring one along, and launchd hears of it when a person wants it to.
  @Test func `an item in an application counts once launchd has loaded it`() {
    let folder = "/Applications/Example.app/Contents/Library/LaunchAgents/"
    let item = Self.item(in: folder)
    let history = Self.appeared(hoursAgo: 1, item.file)

    #expect(Self.odd(Self.knowing(item), history).map(\.kind) == [.newItem])
    let resting = LaunchState(
      readAt: Scene.now, person: .init(items: [Self.label: item, "other": Self.item("other")]))
    #expect(Self.odd(resting, history) == [])
    #expect(
      Self.odd(resting, Self.appeared(hoursAgo: 1, Self.folder + "other.plist")).map(\.kind)
        == [.newItem])
  }

  /// Its file came with the application and tells how long that has been there. When somebody
  /// switched the item on, only the app has seen.
  @Test(arguments: [
    (folder, "40d"), ("/Library/LaunchDaemons/", "40d"),
    ("/Applications/Example.app/Contents/Library/LaunchAgents/", "1h"),
    ("/Applications/Example.app/Contents/Library/LaunchDaemons/", "1h"),
  ])
  func `an item in an application is new since somebody switched it on`(
    folder: String, span: String
  ) {
    let item = Self.item(in: folder, changedAt: Scene.ago(hours: 24 * 40))
    let odd = Self.odd(Self.knowing(item), Self.appeared(hoursAgo: 1, item.file))

    #expect(odd.map(\.explanation) == ["This background item appeared \(span) ago."])
  }

  // MARK: Items of macOS

  @Test func `an item that came with macOS is never worth a look`() {
    let item = Self.item(
      program: "/private/tmp/sync", every: 60, isApple: true, fetches: true)
    let launch = LaunchState(
      readAt: Scene.now,
      person: .init(lastExit: [Self.label: 1], items: [Self.label: item]))

    #expect(
      Self.odd(launch, OddityHistory(appeared: [Self.file: Scene.now], failing: [Self.file]))
        == [])
  }

  // MARK: The whole Mac

  @Test func `two items with one label are told apart, and each has its own oddities`() {
    let daemon = Self.item(
      in: "/Library/LaunchDaemons/", program: "/tmp/sync", isSystemWide: true)
    let launch = LaunchState(
      readAt: Scene.now,
      person: .init(labelByPID: [200: Self.label], items: [Self.label: Self.item(fetches: true)]),
      system: .init(labelByPID: [300: Self.label], items: [Self.label: daemon]))
    let odd = Self.odd(launch)
    let scene = Scene(
      processes: [.make(200, path: Self.program), .make(300, path: "/tmp/sync", user: 0)],
      launch: launch, oddities: odd)

    #expect(odd.map(\.item) == [daemon.file, Self.file])
    #expect(scene.profile(of: 200)?.oddities.map(\.kind) == [.fetchesOnStart])
    #expect(scene.profile(of: 300)?.oddities.map(\.kind) == [.oddPlace])
  }

  // MARK: This Is Fine

  @Test func `what a person said is fine comes back when the item changes, or its program`() {
    let path = "/Users/me/.example/sync"
    let old = FileStamp(size: 1, modifiedSeconds: 2, modifiedNanoseconds: 3)
    let new = FileStamp(size: 1, modifiedSeconds: 2, modifiedNanoseconds: 4)
    let item = Self.item(program: path, fetches: true)
    let odd = Self.odd(Self.knowing(item, stamps: [path: old]))
    #expect(odd.map(\.kind) == [.oddPlace, .fetchesOnStart])
    let history = OddityHistory(dismissed: Set(odd.map(\.id)))

    #expect(Self.odd(Self.knowing(item, stamps: [path: old]), history) == [])
    #expect(
      Self.odd(Self.knowing(item, stamps: [path: new]), history).map(\.kind) == [.oddPlace])
    let changed = LaunchItem(
      label: item.label, file: item.file, program: path, fetchesOrDecodes: true, stamp: new)
    #expect(
      Self.odd(Self.knowing(changed, stamps: [path: old]), history).map(\.kind)
        == [.oddPlace, .fetchesOnStart])
  }

  // MARK: What the texts claim

  @Test func `no text tells a person what to think of it`() {
    let texts =
      ProgramOddityTests.running(ProgramOddityTests.broken, as: "com.apple.sync").odd()
      + ProgramOddityTests.running(.unsigned).odd()
      + ProgramOddityTests.running(.invalid(status: -67030)).odd()
      + ProgramOddityTests.running(.invalid(status: -2_147_409_652)).odd()
      + ProgramOddityTests.running(.invalid(status: -67049)).odd()
      + Self.odd(
        FailingItemTests.ended(
          Self.item(program: "/tmp/sync", every: 60, fetches: true), with: 1),
        OddityHistory(appeared: [Self.file: Scene.now], failing: [Self.file]))

    #expect(Set(texts.map(\.kind)) == Set(Oddity.Kind.allCases))
    let claims = [
      "malware", "virus", "safe", "harmful", "harmless", "malicious", "suspicious", "danger",
      "threat", "infected", "trust", "attack",
    ]
    for text in texts.map(\.explanation) {
      #expect(!claims.contains(where: text.lowercased().contains), "\(text)")
      #expect(text.hasSuffix("."))
    }
  }
}
