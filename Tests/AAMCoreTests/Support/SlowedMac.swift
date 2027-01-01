import AAMCore
import Foundation

/// A Mac on which something starts, ends and lets go of its parent all the time while somebody
/// slows things down there and gives them back.
///
/// It keeps what macOS would not tell: who is slow, and because of whom. Whoever is slow hands
/// that on to whatever they start, and that is all there is to it.
struct SlowedMac {
  enum Slowness: Equatable {
    case no
    /// A person has slowed it down in the app, or it has inherited that.
    case byApp(Slowdown.ID)
    /// macOS did it, or a person in a terminal.
    case byOther
  }

  struct Spec {
    let pid: Int32
    var parent: Int32
    var group: Int32
    var path: String
    var arguments: [String] = []
    var user: UInt32 = 501
    /// On the clock of the Mac.
    let started: TimeInterval
    /// How long the Mac had been awake.
    let bornAt: TimeInterval
    var slowness = Slowness.no
    /// What launchd calls it.
    var label: String?
    /// Whether a list has shown it since the app was started.
    var wasSeen = false
    /// Whether a person has asked to slow it down in the app, or somebody who has started it since.
    var wasAsked = false
    /// Whether it was started below a program of root since the last list was made. Nobody can give
    /// those full speed, so they go on starting what is slow, and no slowdown waits for that.
    var isBelowRoot = false
    /// Whether it comes from a program of root that runs at full speed. Nobody can slow that down,
    /// and when it was started while its parent was being slowed down, nobody can tell.
    var passesForSlow = false
    /// Whether nothing told then that it has not come from a member.
    var couldBeSlow = false
    /// Whether the app cannot know that it is slow because of it, and says so.
    var isBeyondReach = false

    var record: ProcessRecord {
      .make(
        pid, parent: parent, group: group, path: path, arguments: arguments, user: user,
        startedAfter: started)
    }
    var key: ProcessRecord.Key { record.key }
    var isEngine: Bool { arguments == RandomMac.service }
    /// Whether macOS runs programs like this by itself, and slows some of them down.
    var isOfSystem: Bool {
      path.hasPrefix("/usr/libexec/") || path.hasPrefix("/Applications/") || path.contains(".xpc/")
    }
  }

  static let daemon = "/usr/libexec/exampled"
  static let application = "/Applications/Example.app/Contents/MacOS/Example"
  /// A part of it that macOS starts, so it does not hang below the application.
  static let service =
    "/Applications/Example.app/Contents/XPCServices/Sync.xpc/Contents/MacOS/Sync"
  static let programs = [
    "/opt/bin/worker", "/opt/bin/worker", "/opt/bin/node", "/opt/bin/java", "/bin/zsh",
    "/usr/bin/make", daemon, application,
  ]

  var random: FixedRandom
  private let isPlain: Bool
  private(set) var specs: [Spec] = []
  /// How long the Mac has been awake.
  private(set) var awake: TimeInterval = 1000
  /// How much its clock is ahead of that.
  private var clockAhead: TimeInterval = 0
  /// Who ends while the next list is made.
  private var ending: Int32?
  private var nextPID: Int32 = 100
  /// Who has started whom, also when they are gone.
  private var starters: [Int32: Int32] = [:]

  var now: TimeInterval { awake + clockAhead }

  /// - Parameter isPlain: Whether nothing on it is beyond the reach of the app: no program of root or
  ///   macOS, and no clock that is set back.
  init(seed: UInt64, isPlain: Bool) {
    random = FixedRandom(seed: seed)
    self.isPlain = isPlain
    for _ in 0..<Int.random(in: 4...16, using: &random) {
      awake += Double.random(in: 0...60, using: &random)
      start(below: random.hits(80) ? specs.last : specs.randomElement(using: &random))
    }
    startApplication()
  }

  func spec(_ pid: Int32) -> Spec? { specs.first { $0.pid == pid } }

  func spec(_ key: ProcessRecord.Key) -> Spec? {
    spec(key.pid).flatMap { $0.key == key ? $0 : nil }
  }

  mutating func change(_ pid: Int32, _ change: (inout Spec) -> Void) {
    if let place = specs.firstIndex(where: { $0.pid == pid }) { change(&specs[place]) }
  }

  // MARK: What happens on it

  /// Lets time go by, and things happen in it.
  ///
  /// - Parameter busy: How many things happen, at most.
  mutating func goOn(for seconds: TimeInterval, busy: Int) {
    let end = awake + seconds
    let moments = (0..<Int.random(in: 0...busy, using: &random)).map { _ in
      // Most of the trouble comes from what happens just before a list is made.
      random.hits(25)
        ? end - Double.random(in: 0...0.02, using: &random)
        : Double.random(in: awake...end, using: &random)
    }
    for moment in moments.sorted() where moment > awake {
      awake = moment
      happen()
    }
    awake = max(awake, end)
  }

  private mutating func happen() {
    let slow = specs.filter { if case .byApp = $0.slowness { true } else { false } }
    let anybody = (random.hits(65) ? slow : specs).randomElement(using: &random)
    guard let anybody else { return }
    switch Int.random(in: 0..<100, using: &random) {
    case 0..<38: start(below: anybody)
    case 38..<50: detach(from: anybody)
    case 50..<78: end(anybody.pid)
    case 78..<84: runByLaunchd()
    case 84..<88: startEngine(below: anybody)
    case 88..<91: slowByHand()
    case 91..<93:
      change(anybody.pid) { $0.group = $0.pid }
    case _ where isPlain: return
    case 93..<97: start(below: anybody, user: 0)
    default:
      clockAhead += [-3600, -1, 1, 3600].randomElement(using: &random)!
    }
  }

  @discardableResult
  private mutating func start(
    below parent: Spec?, user: UInt32? = nil, path: String? = nil, arguments: [String] = []
  ) -> Int32 {
    let pid = nextPID
    nextPID += 1
    var spec = Spec(
      pid: pid, parent: parent?.pid ?? 1,
      group: random.hits(65) ? parent?.group ?? pid : pid,
      path: path ?? Self.programs.prefix(isPlain ? 6 : 8).randomElement(using: &random)!,
      arguments: arguments,
      started: now, bornAt: awake)
    // Whoever runs for root starts the shell of the person again.
    spec.user = user ?? (random.hits(70) ? 501 : parent?.user ?? 501)
    spec.slowness = parent?.slowness ?? .no
    starters[pid] = parent?.pid
    spec.isBeyondReach = parent?.isBeyondReach ?? false
    spec.passesForSlow =
      parent.map { $0.slowness == .no && ($0.user != 501 || $0.passesForSlow) } ?? false
    spec.wasAsked = parent?.wasAsked ?? false
    spec.isBelowRoot = parent.map { $0.user != 501 || $0.isBelowRoot && !$0.wasSeen } ?? false
    specs.append(spec)
    return pid
  }

  /// As a daemon does it: it is started by a process that ends at once.
  private mutating func detach(from parent: Spec) {
    let between = start(below: parent)
    awake += 0.001
    let daemon = start(below: spec(between))
    if random.hits(70) { change(daemon) { $0.group = $0.pid } }
    if random.hits(30) { start(below: spec(daemon)) }
    end(between)
    if random.hits(20) { end(parent.pid) }
  }

  private mutating func startEngine(below parent: Spec) {
    guard specs.filter(\.isEngine).count < 2 else { return }
    let engine = start(below: parent, path: "/opt/bin/opencode", arguments: RandomMac.service)
    change(engine) {
      $0.group = $0.pid
      $0.user = 501
    }
    if random.hits(50) { start(below: spec(engine)) }
    if random.hits(40) { end(parent.pid) }
  }

  @discardableResult
  private mutating func startApplication() -> Int32 {
    start(below: nil, path: Self.service)
    return start(below: nil, path: Self.application)
  }

  private mutating func runByLaunchd() {
    let isItem = random.hits(50)
    let pid =
      !isItem && random.hits(50)
      ? startApplication() : start(below: nil, path: isItem ? "/opt/bin/worker" : Self.daemon)
    let isSlow = random.hits(50)
    change(pid) {
      $0.label = isItem ? "com.example.item\(pid)" : nil
      if isSlow { $0.slowness = .byOther }
    }
  }

  private mutating func slowByHand() {
    guard let spec = specs.randomElement(using: &random), spec.slowness == .no else { return }
    change(spec.pid) { $0.slowness = .byOther }
  }

  mutating func end(_ pid: Int32) {
    specs.removeAll { $0.pid == pid }
    for place in specs.indices where specs[place].parent == pid { specs[place].parent = 1 }
  }

  // MARK: What the app does to it

  /// A person wants these to be slow, with all that runs below them.
  mutating func markAsAsked(_ keys: [ProcessRecord.Key]) {
    for spec in specs where keys.contains(spec.key) && !spec.wasAsked { markAsAsked(spec.pid) }
  }

  private mutating func markAsAsked(_ pid: Int32) {
    change(pid) { $0.wasAsked = true }
    for child in specs where child.parent == pid && !child.wasAsked { markAsAsked(child.pid) }
  }

  /// A process can end before the app gets to it.
  ///
  /// - Returns: How slow it was. Nil when it is not there any more.
  mutating func set(_ key: ProcessRecord.Key, _ slowness: Slowness) -> Slowness? {
    guard let spec = spec(key), spec.user == 501 else { return nil }
    change(key.pid) {
      $0.slowness = slowness
      guard slowness != .no else { return }
      $0.wasAsked = true
      $0.isBeyondReach = false
    }
    return spec.slowness
  }

  /// Lists the processes, as good as the system can.
  ///
  /// - Parameter isLook: Whether this is for a look that knows the records. No look learns who has
  ///   started whom from the lists that are made while something is slowed down.
  mutating func list(isLook: Bool = true) -> [ProcessRecord] {
    if let ending { end(ending) }
    ending = nil
    // One of them ends meanwhile, and what it has started names it as its parent.
    if random.hits(15) { ending = specs.randomElement(using: &random)?.pid }
    // Whatever is being started is not in there yet, nor is what that has started.
    var hidden: Set<Int32> = []
    for spec in specs where spec.bornAt > awake - 0.006 {
      if hidden.contains(spec.parent) || random.hits(50) { hidden.insert(spec.pid) }
    }
    let listed = specs.filter { $0.pid != ending && !hidden.contains($0.pid) }
    if isLook { markReach(in: listed) }
    return [Self.launchd] + listed.map(\.record)
  }

  /// It has run since the Mac was started.
  private static let launchd = ProcessRecord.make(
    1, parent: 0, path: "/sbin/launchd", user: 0, startedAfter: 0)

  /// What the system does with those that name it follows right away.
  mutating func finishList() {
    if let ending { end(ending) }
    ending = nil
  }

  var launch: LaunchState {
    LaunchState(
      readAt: epoch.addingTimeInterval(now),
      person: .init(
        labelByPID: Dictionary(
          uniqueKeysWithValues: specs.compactMap { spec in spec.label.map { (spec.pid, $0) } })))
  }

  // MARK: What the app cannot know

  /// Whoever has lost their parent before any list has shown the two together may have come from
  /// anybody. Of a program of macOS or an application nobody says so, because macOS slows some of
  /// those down itself. And nobody can give full speed to a program of root.
  private mutating func markReach(in listed: [Spec]) {
    for spec in listed.sorted(by: { $0.pid < $1.pid }) where !spec.wasSeen {
      let parent = listed.first { $0.pid == spec.parent }.flatMap { self.spec($0.pid) }
      let isLost = spec.user != 501 || spec.isOfSystem && spec.group == spec.pid
      // One whose parent has ended meanwhile is decided when the next list is made, and so is
      // whatever that has started.
      if spec.parent > 1, parent?.wasSeen != true { continue }
      change(spec.pid) {
        $0.wasSeen = true
        $0.couldBeSlow = parent?.couldBeSlow ?? !isLost
      }
      if parent == nil, isLost { markBeyondReach(spec.pid) }
    }
  }

  /// Nobody finds whatever this one has started, except below whoever is written down.
  mutating func markBeyondReach(_ pid: Int32, except written: Set<ProcessRecord.Key> = []) {
    for spec in specs where spec.pid == pid || hasStarted(pid, spec.pid) {
      guard spec.pid == pid || !isBelow(written, spec) else { continue }
      change(spec.pid) { $0.isBeyondReach = true }
    }
  }

  /// Whether one has started the other, or somebody who has, also when they are gone by now.
  private func hasStarted(_ pid: Int32, _ other: Int32) -> Bool {
    var next = other
    while let starter = starters[next] {
      if starter == pid { return true }
      next = starter
    }
    return false
  }

  /// An engine that nobody has found hands on nothing of what is above it.
  private func isBelow(_ keys: Set<ProcessRecord.Key>, _ spec: Spec) -> Bool {
    if keys.contains(spec.key) { return true }
    if spec.isEngine, spec.isBeyondReach { return false }
    return self.spec(spec.parent).map { isBelow(keys, $0) } ?? false
  }

  /// The app has crashed, and with it goes what it has seen.
  ///
  /// - Parameter records: What it has written down.
  mutating func forgetWhatWasSeen(except records: [Slowdown]) {
    let written = Set(records.flatMap(\.members))
    for place in specs.indices where !written.contains(specs[place].key) {
      specs[place].wasSeen = false
      specs[place].couldBeSlow = false
    }
  }

  /// Only the clock tells whether somebody is younger than a slowdown of an earlier run of the app,
  /// when they have no parent or must not be slow. It is no help when it was set back in between.
  mutating func markWhoLooksOlder(than records: [Slowdown]) {
    guard let first = records.map(\.since).min() else { return }
    let written = Set(records.flatMap(\.members))
    for spec in specs where spec.parent == 1 || spec.isEngine {
      // The clock may have been set back between two of them.
      let since = records.first { spec.slowness == .byApp($0.id) }?.since ?? first
      guard !written.contains(spec.key), spec.record.startedAt <= since.addingTimeInterval(-1)
      else { continue }
      markBeyondReach(spec.pid, except: written)
    }
  }
}
