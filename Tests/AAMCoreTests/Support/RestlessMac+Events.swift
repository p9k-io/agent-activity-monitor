import AAMCore
import Foundation

/// What happens on it.
extension RestlessMac {
  enum Event: CaseIterable {
    case work, stir, request, connect, disconnect, wake, suspend, pause
    case start, end, session
    // One of them becomes something else.
    case user, dockIcon, list, terminal, openPort, exec, replace
    case keep, release, rules, blind, sleep, stall
    // As if it had been so all along: one of them is something no rule may take, or a person has
    // set that nothing becomes Stale for a day.
    case disguise, patience
  }

  /// Each as often as it is in here.
  private static let events: [Event] =
    [
      (.work, 5), (.stir, 4), (.request, 3), (.connect, 6), (.disconnect, 8), (.wake, 3),
      (.suspend, 2), (.pause, 1), (.start, 3), (.end, 4), (.session, 4), (.user, 1),
      (.dockIcon, 1), (.list, 1), (.terminal, 1), (.openPort, 1), (.exec, 1), (.replace, 1),
      (.keep, 2), (.release, 2), (.rules, 1), (.blind, 2), (.sleep, 1), (.stall, 1),
    ].flatMap { Array(repeating: $0, count: $1) }

  // MARK: Time

  /// Lets some time pass until the next look.
  ///
  /// - Parameters:
  ///   - events: What happens meanwhile. Nil when anything may.
  ///   - time: How long it takes. Nil when it may take any time.
  mutating func pass(with events: [Event]? = nil, for time: TimeInterval? = nil) {
    // Only what is about to end needs to be looked at closely.
    let lengths: [TimeInterval] = isClose ? [3, 5, 10, 10, 15, 20] : [30, 45, 60, 60]
    let step = time ?? lengths.randomElement(using: &random)!
    let end = awake + step
    let schedule = schedule(events, until: end)
    // It may have begun a moment before the last look. What a look cannot count is left for a later
    // one, and nobody knows how long that takes.
    let isCounted = blind.isEmpty && !schedule.contains { $0.1 == .blind }
    window = (isCounted ? min(step, 60) : 60) + 10
    for (moment, event) in schedule {
      goOn(to: moment)
      happen(event)
    }
    goOn(to: end)
    for kind in Blindness.allCases {
      blind[kind] = blind[kind].flatMap { $0 > 1 ? $0 - 1 : nil }
    }
    for place in windows.indices where windows[place].looksUntilKnown > 0 {
      windows[place].looksUntilKnown -= 1
    }
  }

  private mutating func schedule(
    _ events: [Event]?, until end: TimeInterval
  ) -> [(TimeInterval, Event)] {
    var chosen = events ?? []
    while events == nil, random.hits(restlessness), chosen.count < 4 {
      chosen.append(Self.events.randomElement(using: &random)!)
    }
    let moments = chosen.map { _ in
      Double.random(in: awake + 0.01..<end - 0.01, using: &random)
    }
    return Array(zip(moments.sorted(), chosen))
  }

  /// Whatever goes on goes on until then.
  private mutating func goOn(to moment: TimeInterval) {
    guard moment > awake else { return }
    let isNewMinute = Int(moment / 60) > Int(awake / 60)
    now += moment - awake
    awake = moment
    guard isNewMinute else { return }
    for spec in specs where spec.isLooking { stir(spec) }
  }

  private mutating func happen(_ event: Event) {
    switch event {
    case .work: pick().map { work($0) }
    case .stir: pick { !$0.program.isTestBrowser }.map { stir($0) }
    case .request: request()
    case .connect: connect()
    case .disconnect: disconnect()
    case .start: startSomething()
    case .end:
      if let zombie = specs.first(where: \.isZombie), random.hits(50) {
        collect(zombie)
      } else {
        pick { $0.program.taboo != .application }.map { end($0.pid) }
      }
    case .wake: toggleWakefulness()
    case .suspend: pickOrdinary().map { change($0.pid) { $0.isSuspended.toggle() } }
    case .pause: pickOrdinary().map { _ = start(Self.pause, by: $0.owner, below: $0.pid) }
    case .keep: keepSomething()
    case .release: kept = []
    case .session: changeSessions()
    // As `sudo` does. What nobody has started would not be found any more.
    case .user:
      pick { $0.program.taboo == nil && $0.parent != 1 }.map { change($0.pid) { $0.user = 0 } }
    case .dockIcon: pickOrdinary().map { change($0.pid) { $0.isInDock.toggle() } }
    case .list: pickOrdinary().map { change($0.pid) { $0.isListed.toggle() } }
    case .terminal: pickOrdinary().map { change($0.pid) { $0.hasTerminal.toggle() } }
    case .openPort: pickOrdinary().map { change($0.pid) { $0.isOpenToAll.toggle() } }
    case .exec: pickOrdinary().map { becomeAnother($0) }
    case .replace: pickOrdinary().map { replace($0) }
    case .disguise:
      // It has to rest for as long as before.
      var program = anyTaboo()
      pickOrdinary().map { spec in
        program.offer = spec.program.isTestBrowser ? nil : spec.program.offer
        var other = spec
        other.program = program
        change(spec.pid) { [awake] in $0.goOn(as: other, at: awake) }
      }
    case .patience:
      thresholds.idleDevServer = .seconds(24 * 3600)
      thresholds.orphan = .seconds(24 * 3600)
    case .blind:
      let kind = Blindness.allCases.randomElement(using: &random)!
      blind[kind] = Int.random(in: 2...5, using: &random)
      unreadable = pick()?.pid ?? 0
    case .sleep:
      now += Double.random(in: 60...30_000, using: &random)
      watchedSince = awake
    case .stall:
      // The app was held up, and nobody has looked meanwhile.
      goOn(to: awake + Double.random(in: 61...900, using: &random))
      watchedSince = awake
    case .rules: switchRule()
    }
  }

  /// Something that runs, and most often something that is about to end.
  private mutating func pick(_ isRight: (Spec) -> Bool = { _ in true }) -> Spec? {
    let living = specs.filter { !$0.isZombie && isRight($0) }
    let near = living.filter { focus.contains($0.pid) }
    return (random.hits(attention) ? near.randomElement(using: &random) : nil)
      ?? living.randomElement(using: &random)
  }

  /// The same, but for what no rule may take in any case.
  private mutating func pickOrdinary() -> Spec? { pick { $0.program.taboo == nil } }

  /// Something that is about to end, and somebody else, or both the other way round. The other
  /// one is often something the rules watch as well.
  private mutating func pickTwo() -> (Spec, Spec)? {
    guard let one = pick() else { return nil }
    let others = specs.filter { !$0.isZombie && $0.pid != one.pid }
    let watched = Set(found.filter { !$0.contains(one.key) }.joined())
    let near = random.hits(40) ? others.filter { watched.contains($0.key) } : []
    guard let other = (near.isEmpty ? others : near).randomElement(using: &random)
    else { return nil }
    return random.hits(50) ? (one, other) : (other, one)
  }

  // MARK: What they do

  private mutating func note(_ cause: Cause, of pid: Int32) {
    change(pid) { [awake] in $0.past.moments[cause] = awake }
  }

  /// It has done something. That may have been with whoever is connected with it.
  private mutating func note(_ cause: Cause, by pid: Int32) {
    note(cause, of: pid)
    for link in links where link.joins(pid) {
      if let other = link.client == pid ? link.server : link.client { note(.connection, of: other) }
    }
  }

  mutating func noteChange(above spec: Spec) {
    for above in above(spec) { note(.change, of: above.pid) }
  }

  /// It does something, and often hardly more than what still counts as that.
  private mutating func work(_ spec: Spec) {
    let milliseconds = Int.random(in: 300...3000, using: &random)
    let little = Int.random(in: 5000...9000, using: &random)
    let megabytes = Int.random(in: 20...200, using: &random)
    switch Int.random(in: 0..<5, using: &random) {
    case 0: change(spec.pid) { $0.cpu += .milliseconds(milliseconds) }
    case 1: change(spec.pid) { $0.cpu += .microseconds(little) }
    // Something it has started was there only between two looks.
    case 2: change(spec.pid) { $0.collected += .microseconds(little) }
    // A file that is mapped into memory is read without a call.
    case 3: change(spec.pid) { $0.disk += UInt64(megabytes) << 20 }
    default: ask(spec, upTo: 141)
    }
    note(.work, by: spec.pid)
  }

  /// It does so little that only its calls tell.
  private mutating func stir(_ spec: Spec) {
    ask(spec, upTo: 0)
    note(.smallCalls, by: spec.pid)
  }

  /// It asks something, or answers. That takes a server more calls than it makes by itself, and
  /// anybody else a single one. What Bun does by itself hides fewer than seven.
  ///
  /// - Parameter most: How many calls it may take, if that is more than it has to.
  private mutating func ask(_ spec: Spec, upTo most: Int) {
    let halfMinutes = Int(window / 30) + 1
    let least =
      if spec.program.isServer {
        spec.noise > 0 ? 30 : 8 * halfMinutes
      } else {
        spec.program.runsInBun ? 7 : 1
      }
    let calls = Int.random(in: least...max(least + 5, most), using: &random)
    let time = Int.random(in: 50...1000, using: &random)
    change(spec.pid) {
      $0.calls += calls
      $0.cpu += .microseconds($0.program.isTestBrowser ? 5000 : time)
    }
  }

  // MARK: Who is connected with whom

  /// Both do something for a connection.
  private mutating func talk(over link: Link) {
    for spec in [link.client, link.server].compactMap({ $0.flatMap { spec($0) } }) {
      ask(spec, upTo: 141)
      note(.work, by: spec.pid)
    }
  }

  /// Somebody asks something and hangs up before the next look.
  private mutating func request() {
    guard let (client, server) = pickTwo(), !client.program.isTestBrowser else { return }
    let link = Link(
      client: client.pid, server: server.program.isServer ? server.pid : nil, way: .port)
    talk(over: link)
  }

  private mutating func connect() {
    guard links.count < 6, let (client, server) = pickTwo() else { return }
    var link = Link(client: client.pid, isUnnoticed: random.hits(50))
    if random.hits(80) {
      link.server = server.pid
      link.way = way(to: server)
    }
    links.append(link)
    if !link.isUnnoticed { talk(over: link) }
  }

  private mutating func disconnect() {
    let near = links.indices.filter { place in focus.contains { links[place].joins($0) } }
    guard
      let place = near.randomElement(using: &random) ?? links.indices.randomElement(using: &random)
    else { return }
    // It may have been the last thing it has worked for.
    if random.hits(40), let client = spec(links[place].client) { work(client) }
    finish(links[place])
    links.remove(at: place)
  }

  /// What nobody has noticed is no connection either, so by its end somebody has done something.
  private mutating func finish(_ link: Link) {
    if link.isUnnoticed { talk(over: link) }
  }

  private mutating func toggleWakefulness() {
    if let awake = keepAwake.sorted().first, random.hits(50) {
      keepAwake.remove(awake)
    } else if let spec = pick() {
      keepAwake.insert(spec.pid)
    }
  }

  // MARK: What comes and goes

  private mutating func startSomething() {
    if let engine = specs.first(where: isEngine), random.hits(20) {
      // Half of it lets go of the engine at once and runs by itself.
      startInBackground(by: engine)
      return
    }
    let parent = pick { $0.program.taboo == nil && $0.user == 501 }
    if let parent, random.hits(65) {
      if random.hits(15), leftBehind.contains(where: { $0.pid == parent.pid }),
        let guest = windows.randomElement(using: &random)
      {
        // A Session makes use of something another one has left behind.
        start(anyProgram(hidesMarkers: false), by: .session(guest.name), below: parent.pid)
      } else {
        start(by: parent.owner, below: parent.pid)
      }
      return
    }
    let owners = windows.map { Owner.session($0.name) } + [.person, .item, .unseen]
    let owner = owners.randomElement(using: &random)!
    start(by: owner)
  }

  /// It ends, and what it has started goes on.
  mutating func end(_ pid: Int32) {
    guard let spec = spec(pid) else { return }
    for link in links where link.joins(pid) { finish(link) }
    links.removeAll { $0.joins(pid) }
    keepAwake.remove(pid)
    noteChange(above: spec)
    for below in below(pid) { note(.change, of: below.pid) }
    let isItem = spec.owner == .item && spec.parent == 1
    // launchd ends the rest of an item as well.
    for child in children(of: pid) where isItem { end(child.pid) }
    for child in children(of: pid) {
      child.isZombie ? specs.removeAll { $0.pid == child.pid } : change(child.pid) { $0.parent = 1 }
    }
    for place in specs.indices where specs[place].owner == .engine && !isEngine(specs[place]) {
      // What an engine ran is a leftover like any other, of whatever Session it has the marker of.
      // Without one nobody can tell any more, as soon as it hangs below nothing.
      if isEngine(spec) || specs[place].parent == 1 && specs[place].marker == nil {
        specs[place].owner = specs[place].marker.map(Owner.session) ?? .person
      }
    }
    if spec.parent != 1, random.hits(8) {
      change(pid) {
        $0.isZombie = true
        $0.isOpenToAll = false
      }
    } else {
      collect(spec)
    }
    windows.firstIndex { $0.pid == pid }.map { close(at: $0) }
    if isItem, random.hits(70) { start(spec.program, by: .item) }
  }

  /// Whoever has started it learns that it has ended, and gets its times.
  private mutating func collect(_ spec: Spec) {
    let used = self.spec(spec.pid).map { $0.cpu + $0.collected } ?? .zero
    change(spec.parent) { $0.collected += used }
    noteChange(above: spec)
    specs.removeAll { $0.pid == spec.pid }
  }

  /// The Session is over. Some of what it has started ends with it.
  private mutating func close(at place: Int) {
    let name = windows.remove(at: place).name
    for child in specs where child.parent == 1 && child.owner == .session(name) && random.hits(30) {
      if !windows.contains(where: { $0.pid == child.pid }) { end(child.pid) }
    }
  }

  // MARK: What changes

  private mutating func changeSessions() {
    let place = windows.indices.randomElement(using: &random)
    switch Int.random(in: 0..<10, using: &random) {
    case 0..<3:
      // Somebody goes on with one that is over, or begins another one.
      guard windows.count < 3 else { return }
      let past = specs.filter { !isOpen($0.owner) }
      let near = past.filter { focus.contains($0.pid) }.compactMap(\.sessionName)
      let names = near.isEmpty ? past.compactMap(\.sessionName) + ["gone"] : near
      let name = random.hits(70) ? Set(names).sorted().randomElement(using: &random) : nil
      open(name ?? "n\(nextPID)", looksUntilKnown: Int.random(in: 1...3, using: &random))
    case 3..<6: place.map { end(windows[$0].pid) }
    case 6:
      // It starts over under another name, and what it has started before is its own all the same.
      guard let place, windows[place].looksUntilKnown == 0 else { return }
      windows[place].name = "n\(nextPID)-\(windows[place].names.count)"
      windows[place].claims = [windows[place].name]
      windows[place].names.insert(windows[place].name)
    case 7:
      // It no longer tells of the agents it had.
      guard let place else { return }
      windows[place].claims = [windows[place].name]
    default:
      guard let place else { return }
      windows[place].state = SessionState.allCases.randomElement(using: &random)!
      windows[place].lastActivityAt = now
    }
  }

  /// The same process runs another program from now on.
  private mutating func becomeAnother(_ spec: Spec) {
    var other = spec
    other.program = anyProgram(isRareAsOften: true)
    makeNoisy(&other)
    change(spec.pid) { [awake] in
      $0.goOn(as: other, at: awake)
      // The least it takes to load one.
      $0.cpu += .microseconds(other.program.isTestBrowser ? 100_000 : 1900)
      $0.calls += 500
    }
    note(.work, by: spec.pid)
  }

  /// It ends, and the system gives its number to somebody else.
  private mutating func replace(_ spec: Spec) {
    end(spec.pid)
    guard self.spec(spec.pid) == nil else { return }
    let next = nextPID
    nextPID = spec.pid
    start(by: spec.owner == .engine ? .person : spec.owner, below: 1)
    nextPID = next
  }

  /// A person chooses to keep something that is about to end, or what that runs in.
  private mutating func keepSomething() {
    let near = found.filter { $0.contains { focus.contains($0.pid) } }
    let around = Set(near.joined().compactMap { spec($0.pid) }.flatMap(above).map(\.key))
    let outer = found.filter { !around.isDisjoint(with: $0) }
    let choice = !outer.isEmpty && random.hits(50) ? outer : near.isEmpty ? found : near
    choice.randomElement(using: &random).map { kept.formUnion($0) }
  }

  private mutating func switchRule() {
    let rule = CleanupRule.allCases.randomElement(using: &random)!
    if rules.enabled.remove(rule) == nil { rules.enabled.insert(rule) }
    // With both off nothing would happen any more.
    if rules.enabled.isEmpty { rules.enabled = [rule] }
  }

  // MARK: What the app does

  /// Most of what happens from now on happens to what is about to end.
  mutating func watch(_ judgement: AutomaticCleanup.Judgement) {
    attention = 60
    found = judgement.held.map(\.finding.processes)
    let near = judgement.held.filter { held in
      guard held.obstacles.count == 1 else { return false }
      return switch held.obstacles[0] {
      case .quiet(let time, let needed): time > needed * 0.85
      case .newlyWatched(let time, _): time > .seconds(530)
      default: false
      }
    }
    isClose = !near.isEmpty
    focus = Set((near.isEmpty ? judgement.held : near).flatMap(\.finding.processes).map(\.pid))
  }

  /// From now on whatever happens happens to what an order would end.
  mutating func aim(at order: AutomaticCleanup.Order) {
    found += CleanupRule.allCases.flatMap { order.findings[$0] ?? [] }.map(\.processes)
    focus = Set(order.targets.map(\.pid))
    attention = 100
    isClose = true
  }

  /// It does what it is told to, as far as the processes let it.
  mutating func carryOut(_ order: AutomaticCleanup.Order) {
    // An order that is too old is thrown away.
    guard random.hits(90) else { return }
    var left: Set<ProcessRecord.Key> = []
    for target in order.targets {
      if random.hits(65) { end(target.pid) } else { left.insert(target.key) }
    }
    tell(order, left: left)
    if random.hits(60) { leaveServerBehind() }
  }
}

extension RestlessMac.Spec {
  /// The Session it is of, if there was one that anybody has seen.
  fileprivate var sessionName: String? {
    if case .session(let name) = owner { name } else { nil }
  }
}
