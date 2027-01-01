import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Who signed the programs of background items that carry a name of Apple: when the app reads that,
/// and that the command line tool, which looks only once, says nothing the app would take back.
struct ItemSignatureTests {
  static let label = "com.apple.example.agent"
  /// Apple has made this one, and somebody else the other one.
  static let agent = "/Library/Example/agent"
  static let other = "/Library/Example/other"

  static func item(
    _ program: String?, others: [String] = [], links: [String: String] = [:],
    label: String = label
  ) -> LaunchItem {
    LaunchItem(
      label: label, file: "/Library/LaunchAgents/\(label).plist", program: program,
      otherPrograms: others, links: links, triggers: [.request])
  }

  static func launch(_ items: [LaunchItem], running: [Int32: String] = [:]) -> LaunchState {
    LaunchState(
      readAt: epoch,
      person: .init(
        labelByPID: running,
        items: Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0) })))
  }

  static func process(_ pid: Int32, _ path: String) -> ProcessRecord {
    .make(pid, path: path, startedAfter: -3600, terminal: false)
  }

  let signatures = DeclaredSignatures([
    agent: CodeSignature(signer: .apple, identifier: "com.apple.example"),
    "/bin/sh": CodeSignature(signer: .apple, identifier: "com.apple.sh"),
  ])

  /// The app with no window open, on a Mac where nothing changes.
  func app(
    _ items: [LaunchItem], running: [Int32: String] = [:], _ processes: [ProcessRecord]
  ) -> Sampler {
    let source = ScriptedSource(
      (0..<6).map {
        Snapshot(
          takenAt: epoch.addingTimeInterval(Double($0) * 10), processes: processes,
          awake: .seconds($0 * 10))
      })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      launchItems: ScriptedLaunchItems([Self.launch(items, running: running)]),
      signatures: signatures, store: nil, ownUser: 501)
  }

  /// What the app tells about the items at its next look. Whatever goes on beside that is over then.
  func look(with app: Sampler) async -> [Oddity.Kind] {
    let sample = await app.tick()
    await app.settle()
    return sample.oddities.filter { $0.item != nil }.map(\.kind)
  }

  // MARK: The app

  /// Nothing runs for either of them.
  @Test(arguments: [(agent, false), (other, true)])
  func `the program of an item with a name of Apple is read once, after a look`(
    program: String, isOdd: Bool
  ) async {
    let app = app(
      [Self.item(program), Self.item("/Library/Example/sync", label: "com.example.sync")],
      [Self.process(200, "/opt/bin/example")])

    var told: [[Oddity.Kind]] = []
    var timesAsked: [Int] = []
    for _ in 1...5 {
      told.append(await look(with: app))
      timesAsked.append(signatures.timesAsked)
    }

    // launchd has answered after the first look, and the file was read after the second one.
    #expect(told == [[], []] + Array(repeating: isOdd ? [.poses] : [], count: 3))
    #expect(signatures.read == ["/opt/bin/example", program])
    // A look asks whether the file is the same, and about no other one.
    #expect(timesAsked == [1, 3, 4, 5, 6])
  }

  /// Right after the start the app has hundreds of files to read, and there is hardly ever such an
  /// item.
  @Test func `it comes before the programs that run, as one of the few files of a look`() async {
    let app = app(
      [Self.item(Self.other)],
      (0..<50).map { Self.process(1_000 + Int32($0), "/opt/bin/tool-\($0)") })

    var read: [Int] = []
    for _ in 1...4 {
      _ = await look(with: app)
      read.append(signatures.read.count)
    }

    #expect(read == [20, 40, 51, 51])
    #expect(signatures.read[20] == Self.other)
  }

  @Test func `a program that was replaced is read again, and until then nothing is said`() async {
    let app = app([Self.item(Self.other)], [])

    var told: [[Oddity.Kind]] = []
    for number in 1...5 {
      if number == 4 { signatures.replace(Self.other) }
      told.append(await look(with: app))
    }

    #expect(told == [[], [], [.poses], [], [.poses]])
    #expect(signatures.read == [Self.other, Self.other])
  }

  // MARK: The command line tool

  func once(
    _ launchItems: any LaunchItemSource, _ processes: [ProcessRecord] = [],
    _ detail: SampleDetail = [], signatureOf pid: Int32? = nil,
    signatures: (any SignatureSource)? = nil
  ) -> [Oddity] {
    let source = ScriptedSource([Snapshot(takenAt: epoch, processes: processes)])
    return Monitor(
      observer: Observer(source: source, adapters: []), launchItems: launchItems,
      signatures: signatures ?? self.signatures, store: nil, ownUser: 501
    ).sample(over: 0, detail: detail, signatureOf: pid).oddities.filter { $0.item != nil }
  }

  @Test(
    arguments: [
      (item(agent), nil, false), (item(agent), agent, false),
      (item(other), nil, true), (item(other), other, true),
      // A shell runs for it, and what that starts tells who has made the item.
      (item("/bin/sh", others: [agent]), "/bin/sh", false),
      (item("/bin/sh", others: [other]), "/bin/sh", true),
      (item("/bin/sh", others: [agent, other]), "/bin/sh", true),
      (item("/bin/sh", others: ["/opt/bin/x"], links: ["/opt/bin/x": other]), "/bin/sh", true),
      (item("/bin/sh", others: ["/opt/bin/x"], links: ["/opt/bin/x": agent]), "/bin/sh", false),
      // There is no file to read.
      (item("/bin/sh"), "/bin/sh", true), (item(nil), nil, true),
    ] as [(LaunchItem, String?, Bool)])
  func `one look tells the same as the app does in the end, or nothing`(
    item: LaunchItem, running: String?, isOdd: Bool
  ) async {
    let kinds: [Oddity.Kind] = isOdd ? [.poses] : []
    let labels: [Int32: String] = running == nil ? [:] : [200: item.label]
    let processes =
      [Self.process(300, "/opt/bin/example")] + (running.map { [Self.process(200, $0)] } ?? [])
    let app = app([item], running: labels, processes)
    var told: [[Oddity.Kind]] = []
    for _ in 1...6 { told.append(await look(with: app)) }

    #expect(told.last == kinds)
    // The app has taken nothing back either.
    #expect(told.allSatisfy { $0 == [] || $0 == kinds })

    func once(_ detail: SampleDetail = [], signatureOf pid: Int32? = nil) -> [Oddity.Kind] {
      self.once(
        ScriptedLaunchItems([Self.launch([item], running: labels)]), processes, detail,
        signatureOf: pid
      ).map(\.kind)
    }
    #expect(once(.signatures) == kinds)
    // About its own process everything is known.
    if running != nil { #expect(once(signatureOf: 200) == kinds) }
    for little in [once(), once(signatureOf: 300)] { #expect(little == [] || little == kinds) }
  }

  @Test func `a question about one process reads the files of its own item only`() {
    let items = [
      Self.item("/bin/sh", others: [Self.other]),
      Self.item("/Library/Example/second", label: "com.apple.example.second"),
      Self.item("/bin/zsh", others: ["/Library/Example/sync"], label: "com.example.sync"),
    ]
    let running: [Int32: String] = [200: Self.label, 400: "com.example.sync"]
    let processes = [
      Self.process(200, "/bin/sh"), Self.process(300, "/opt/bin/example"),
      Self.process(400, "/bin/zsh"),
    ]
    func read(_ pid: Int32) -> [String] {
      let signatures = DeclaredSignatures()
      _ = once(
        ScriptedLaunchItems([Self.launch(items, running: running)]), processes, signatureOf: pid,
        signatures: signatures)
      return signatures.read
    }

    #expect(read(200) == ["/bin/sh", Self.other])
    #expect(read(300) == ["/opt/bin/example"])
    // Its name says nothing about Apple, so nobody has to know who made what it starts.
    #expect(read(400) == ["/bin/zsh"])
  }

  // MARK: Files on a disk

  /// launchd and macOS tell the rest themselves: where a link leads, and who has signed that.
  @Test func `who has made an item its program tells, wherever a link to it lies`() throws {
    let disk = try TemporaryDirectory()
    let programs = try disk.directory("Library/Example")
    let files = FileManager.default
    // A copy keeps its signature.
    try files.copyItem(atPath: "/usr/bin/true", toPath: programs.appending(path: "apple").path)
    try files.copyItem(at: Helper.url, to: programs.appending(path: "own"))
    for (link, place) in [
      ("to-apple", programs.appending(path: "apple").path), ("to-shell", "/bin/sh"),
      ("to-own", programs.appending(path: "own").path),
    ] {
      try files.createSymbolicLink(
        atPath: programs.appending(path: link).path, withDestinationPath: place)
    }
    for name in ["apple", "own", "to-apple", "to-shell", "to-own", "gone"] {
      try PropertyListSerialization.data(
        fromPropertyList: [
          "Label": "com.apple.example.\(name)",
          "ProgramArguments": [programs.appending(path: name).path],
        ], format: .xml, options: 0
      ).write(to: disk.directory("Library/LaunchAgents").appending(path: name + ".plist"))
    }
    let tool = try disk.file(
      "bin/launchctl",
      "#!/bin/sh\nprintf 'PID\\tStatus\\tLabel\\n-\\t0\\tcom.example.none\\n'\n")
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)

    let odd = once(
      LaunchdItems(
        root: disk.url, home: disk.url.appending(path: "Users/me"), user: "me",
        tool: ToolRunner(tool, arguments: ["list"], limit: .seconds(4)),
        systemJobs: { LaunchState.Domain() }),
      [], .signatures, signatures: CodeSignatures())

    #expect(
      odd.filter { $0.kind == .poses }.map(\.subject)
        == ["gone", "own", "to-own", "to-shell"].map { "com.apple.example." + $0 })
  }
}
