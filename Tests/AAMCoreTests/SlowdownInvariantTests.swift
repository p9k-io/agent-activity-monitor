import AAMCore
import Foundation
import Testing

/// What must hold whatever starts and ends while something is slowed down, and whenever the app
/// crashes.
///
/// Hundreds of made-up Macs are searched for one where it does not. They are the same in every
/// run, and who is slow is told by the Mac, not by the code that is tested.
struct SlowdownInvariantTests {
  /// How often something came up that a rule is there for.
  struct Tally {
    var slowdowns = 0
    /// Slowdowns with a part that does not hang below what was asked for.
    var scattered = 0
    var joined = 0
    var over = 0
    var gave = 0
    var gaveOrphans = 0
    var engines = 0
    var crashes = 0
    var dropped = 0
    var unreadable = 0
    /// Who was slow because of somebody else, and was left alone.
    var spared = 0
    /// Who stays slow because nobody can tell, or nobody can do anything about it.
    var beyondReach = 0

    /// A search that never meets something proves nothing about it.
    var hasMetEverything: Bool {
      [
        slowdowns, scattered, joined, over, gave, gaveOrphans, engines, crashes, dropped,
        unreadable, spared,
      ].allSatisfy { $0 > 0 }
    }
  }

  enum Giving { case confirmed, dropped, crashes }

  /// The app, as far as it has to do with slowing down.
  struct App {
    let seed: UInt64
    var mac: SlowedMac
    var tally: Tally
    var problems: [String] = []
    private(set) var records: [Slowdown] = []
    private var watch = SlowdownWatch()
    private var reading: Reading?
    private var slowed: Set<ProcessRecord.Key> = []
    private var launch: (state: LaunchState, awake: TimeInterval)?
    /// What launchd had said by the latest look.
    private var told: (state: LaunchState, awake: TimeInterval)?
    /// Whether the latest look could read the records.
    private var couldRead = false
    /// Whether a look could read them since the app was started, and what it has read about.
    private var hasRead = false
    private var known: Set<Slowdown.ID> = []
    /// Who was to get their full speed back, and nobody can tell whether they have it.
    private var unconfirmed: Set<ProcessRecord.Key> = []
    /// How long the Mac had been awake when a slowdown was written down.
    private var savedAt: [Slowdown.ID: TimeInterval] = [:]
    /// Whether a slowdown is written down, but not carried out yet.
    private var isStarting = false
    /// What was written down when the app crashed. Nobody can tell how far it had got with that.
    private var inherited: Set<Slowdown.ID> = []
    private let planner = CleanupPlanner(ownUser: 501, protected: [])
    private let hasLaunchd: Bool

    init(seed: UInt64, isPlain: Bool = false, tally: Tally) {
      self.seed = seed
      self.tally = tally
      mac = SlowedMac(seed: seed, isPlain: isPlain)
      hasLaunchd = mac.random.hits(85)
    }

    private mutating func report(_ problem: String) {
      problems.append("Mac \(seed) at \(Int(mac.awake)): \(problem)")
    }

    // MARK: Looks

    mutating func look(
      isReadable: Bool = true, isWritable: Bool = true, _ giving: Giving = .confirmed
    ) {
      // Whoever has just written to the table can read it as well.
      let isReadable =
        isReadable || hasRead && records.contains { !known.contains($0.id) }
      let processes = mac.list(isLook: isReadable || hasRead)
      mac.finishList()
      if isReadable, !hasRead { mac.markWhoLooksOlder(than: records) }
      let engines = processes.filter { $0.arguments == RandomMac.service }
      let reading = Reading.of(
        processes, at: epoch.addingTimeInterval(mac.now), awake: .seconds(mac.awake),
        engines: engines.map { Engine(root: $0.key, harness: .openCode, comesBack: true) })
      let judgement = watch.judge(
        isReadable ? records : nil, at: reading, launch: launch?.state, planner: planner)
      couldRead = isReadable
      if isReadable {
        hasRead = true
        known = Set(records.map(\.id))
      }
      check(judgement, at: reading)
      unconfirmed = Set(judgement.fullSpeed)
      self.reading = reading
      slowed = judgement.slowed
      if !isReadable { tally.unreadable += 1 }
      if isWritable { write(judgement) }
      told = launch
      if hasLaunchd, judgement.needsYoungerLaunchState || mac.random.hits(5) {
        launch = (mac.launch, mac.awake)
      }
      if giving == .dropped { tally.dropped += 1 }
      if giving != .dropped { give(judgement, giving) }
    }

    /// It takes the app a moment to get to it.
    private mutating func give(_ judgement: SlowdownWatch.Judgement, _ giving: Giving) {
      mac.goOn(for: Double.random(in: 0.02...0.3, using: &mac.random), busy: 2)
      var done: [ProcessRecord.Key] = []
      for key in judgement.fullSpeed {
        if giving == .crashes, mac.random.hits(20) { break }
        // The tool could not be started.
        if mac.random.hits(3) { continue }
        done.append(key)
        guard let spec = mac.spec(key) else { continue }
        tally.gave += 1
        if spec.parent == 1 { tally.gaveOrphans += 1 }
        if mac.set(key, .no) == .byOther, !canBeMistaken(spec) {
          report("\(spec.pid) \(spec.path) was sped up, and somebody else had slowed it down")
        }
      }
      if giving == .crashes { return crash() }
      watch.didGiveFullSpeed(to: done, at: .seconds(mac.awake))
      unconfirmed.subtract(done)
    }

    /// Whether a person has slowed it down in the app as well, or nobody can tell who has started
    /// it and it is younger than a slowdown.
    private func canBeMistaken(_ spec: SlowedMac.Spec) -> Bool {
      if spec.wasAsked { return true }
      // When the clock was set back, what launchd says looks older than the process, or younger.
      let isUntold =
        told.map { $0.awake < spec.bornAt || spec.record.startedAt > $0.state.readAt } ?? true
      return spec.couldBeSlow && (spec.label == nil || isUntold)
    }

    private mutating func write(_ judgement: SlowdownWatch.Judgement) {
      for change in judgement.changes {
        guard let place = records.firstIndex(where: { $0.id == change.id }) else { continue }
        if change.isOver {
          tally.over += 1
          records.remove(at: place)
        } else {
          tally.joined += change.joined.count
          records[place].members.removeAll {
            change.left.contains($0) || change.joined.contains($0)
          }
          records[place].members += change.joined
        }
      }
      let over = Set(judgement.changes.filter(\.isOver).map(\.id))
      guard !over.isEmpty else { return }
      check(over, knowing: judgement.slowed.union(judgement.fullSpeed))
    }

    /// Whoever is slow because of a slowdown that is over has to be known for another one.
    private mutating func check(
      _ over: Set<Slowdown.ID>, knowing known: Set<ProcessRecord.Key>
    ) {
      let going = Set(records.map(\.id))
      for pid in mac.specs.map(\.pid) {
        guard let spec = mac.spec(pid), case .byApp(let id) = spec.slowness, !going.contains(id),
          !known.contains(spec.key)
        else { continue }
        // One that was started after another slowdown may be found because of that one. Nobody can
        // do anything about a program of root.
        if spec.user == 501, records.contains(where: { savedAt[$0.id, default: 0] < spec.bornAt }) {
          continue
        }
        // It is being started right now, below a program of root or by somebody who is gone already.
        let isJustStarted = !spec.wasSeen && (spec.isBelowRoot || spec.parent == 1)
        if spec.user != 501 || spec.isBeyondReach || isJustStarted {
          if over.contains(id) {
            tally.beyondReach += 1
          }
          mac.markBeyondReach(spec.pid)
        } else {
          report("\(spec.pid) \(spec.path) below \(spec.parent) stays slow")
        }
      }
    }

    // MARK: What a look says

    private mutating func check(_ judgement: SlowdownWatch.Judgement, at reading: Reading) {
      let named = Set(judgement.fullSpeed)
      let roots = Set(records.map(\.root))
      let isInDoubt = records.contains { inherited.contains($0.id) }
      for process in reading.snapshot.processes where process.userID == 501 {
        guard let spec = mac.spec(process.key) else { continue }
        let isSlow = if case .byApp = spec.slowness { true } else { false }
        if judgement.slowed.contains(spec.key), spec.slowness == .no, !spec.passesForSlow,
          !isStarting, !isInDoubt,
          !unconfirmed.contains(spec.key)
        {
          report("\(spec.pid) counts as slow and is not")
        }
        if spec.isEngine, isSlow, hasRead, !roots.contains(spec.key), !spec.isBeyondReach {
          tally.engines += 1
          let isDecided = reading.tree.ancestors(of: process.pid).last?.pid == 1
          if isDecided, !named.contains(spec.key) { report("engine \(spec.pid) stays slow") }
        }
        if spec.slowness == .byOther, !named.contains(spec.key) { tally.spared += 1 }
      }
    }

    // MARK: What a person does

    mutating func slowDown() {
      // Nobody can write to a table that could not be read just now.
      guard couldRead, let reading,
        let target = reading.snapshot.processes.randomElement(using: &mac.random)
      else { return }
      // An application is slowed down with the parts that macOS has started for it.
      let groups =
        mac.random.hits(25) ? CulpritRanker().groups(in: reading.inventory, usage: Usage([:])) : []
      let group = groups.first { $0.kind == .application }
      let proposer = CleanupProposer(
        reading: reading, planner: planner, memory: .empty, findings: [], groups: groups,
        requests: [], facts: MachineFacts(slowed: slowed))
      let subject =
        group.map { CleanupSubject.group($0.id) } ?? .process(target.key, withWhatItStarted: true)
      guard let slowdown = proposer.slowdown(of: subject) else { return }
      tally.slowdowns += 1
      let isScattered = slowdown.members.contains { key in
        key != slowdown.root
          && !reading.tree.ancestors(of: key.pid).contains { $0.key == slowdown.root }
      }
      if isScattered { tally.scattered += 1 }
      isStarting = true
      defer { isStarting = false }
      save(slowdown)
      savedAt[slowdown.id] = mac.awake
      mac.markAsAsked(slowdown.members)
      if mac.random.hits(5) { return crash() }
      // The app gives nothing back while it slows something down.
      if mac.random.hits(10) { look(.dropped) }
      // Whatever is written down has to be slow, also what was in there before.
      var done = Set(records.last?.members ?? [])
      for key in records.last?.members ?? [] where mac.set(key, .byApp(slowdown.id)) != nil {
        if mac.random.hits(3) { return crash() }
      }
      for _ in 0..<4 {
        mac.goOn(for: 0.02, busy: 1)
        if mac.random.hits(10) { look(.dropped) }
        guard let place = records.firstIndex(where: { $0.id == slowdown.id }) else { return }
        let snapshot = Snapshot(
          takenAt: epoch.addingTimeInterval(mac.now), processes: mac.list(isLook: false))
        mac.finishList()
        let late = records[place].startedSince(reading.snapshot, in: snapshot, planner: planner)
          .filter { !done.contains($0) }
        guard !late.isEmpty else { return }
        records[place].members += late.filter { !records[place].members.contains($0) }
        done.formUnion(late)
        for key in late { _ = mac.set(key, .byApp(slowdown.id)) }
      }
    }

    /// Everybody is in one record only, the latest one a person has asked for.
    private mutating func save(_ slowdown: Slowdown) {
      let earlier = records.firstIndex { $0.id == slowdown.id }.map { records.remove(at: $0) }
      let slowdown = slowdown.after(earlier)
      for place in records.indices {
        records[place].members.removeAll(where: slowdown.members.contains)
      }
      records.append(slowdown)
    }

    mutating func giveFullSpeed() {
      guard let record = records.randomElement(using: &mac.random),
        let member = record.members.randomElement(using: &mac.random)
      else { return }
      watch.end([member])
      look()
    }

    /// Whoever starts the app next knows nothing but the records.
    mutating func crash() {
      tally.crashes += 1
      watch = SlowdownWatch()
      couldRead = false
      hasRead = false
      known = []
      reading = nil
      slowed = []
      launch = nil
      inherited = Set(records.map(\.id))
      isStarting = false
      mac.forgetWhatWasSeen(except: records)
      mac.goOn(for: Double.random(in: 1...200, using: &mac.random), busy: 6)
    }

    // MARK: A while on this Mac

    mutating func run() {
      look()
      for _ in 0..<40 where problems.isEmpty {
        let isSoon = mac.random.hits(10)
        mac.goOn(for: isSoon ? 0.03 : Double.random(in: 1...10, using: &mac.random), busy: 7)
        switch Int.random(in: 0..<100, using: &mac.random) {
        case 0..<12: slowDown()
        case 12..<18: giveFullSpeed()
        case 18..<20: crash()
        case 20..<24: look(.dropped)
        case 24..<27: look(isReadable: false, isWritable: false)
        case 27..<30: look(isWritable: false)
        case 30..<32: look(.crashes)
        default: look()
        }
      }
      finish()
    }

    /// The app is about to quit.
    private mutating func finish() {
      watch.endAll()
      var looks = 0
      while looks < 40, problems.isEmpty, looks == 0 || !records.isEmpty {
        look()
        mac.goOn(for: Double.random(in: 0.3...4, using: &mac.random), busy: 5)
        looks += 1
      }
      if problems.isEmpty, !records.isEmpty { report("it never ends") }
    }
  }

  /// - Parameters:
  ///   - part: The Macs are searched side by side, twenty in each part.
  ///   - isPlain: Whether nothing on them is beyond the reach of the app.
  @Test(arguments: UInt64(0)..<10, [true, false])
  func `nothing stays slow, and nobody else is sped up, whatever happens`(
    part: UInt64, isPlain: Bool
  ) {
    var tally = Tally()
    var problems: [String] = []
    for seed in part * 20..<(part + 1) * 20 {
      var app = App(seed: seed, isPlain: isPlain, tally: tally)
      app.run()
      tally = app.tally
      problems += app.problems
    }

    #expect(problems.isEmpty)
    #expect(tally.hasMetEverything)
    if isPlain { #expect(tally.beyondReach == 0) }
  }
}
