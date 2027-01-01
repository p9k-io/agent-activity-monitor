import Foundation

/// Follows from look to look who is slow because a person has wanted it, and who has to get their
/// full speed back.
///
/// macOS tells nobody who is slow, so it is told from who has started whom. Nobody may stay slow by
/// accident, and nobody may be sped up whom somebody else has slowed down.
public struct SlowdownWatch: Sendable {
  /// What one look says about everything that is slowed down.
  public struct Judgement: Sendable, Equatable {
    /// Who is slow because a person has wanted it.
    public fileprivate(set) var slowed: Set<ProcessRecord.Key> = []
    /// Who has to get their full speed back now, the oldest first. They are named at every look
    /// until somebody says that it is done.
    public fileprivate(set) var fullSpeed: [ProcessRecord.Key] = []
    /// What has to be written down.
    public fileprivate(set) var changes: [Change] = []
    /// Whether launchd has to say what it runs before it is known who else gets it back.
    public fileprivate(set) var needsYoungerLaunchState = false

    public init() {}
  }

  /// What has changed about a slowdown that is written down.
  public struct Change: Sendable, Equatable {
    public let id: Slowdown.ID
    /// Tells it from a later slowdown of the same process.
    public let since: Date
    public let joined: [ProcessRecord.Key]
    /// Who is no member any more, because they have ended or have their full speed back.
    public let left: Set<ProcessRecord.Key>
    /// Whether nothing is left of it.
    public let isOver: Bool

    public init(
      of slowdown: Slowdown, joined: [ProcessRecord.Key] = [], left: Set<ProcessRecord.Key> = [],
      isOver: Bool = false
    ) {
      id = slowdown.id
      since = slowdown.since
      self.joined = joined
      self.left = left
      self.isOver = isOver
    }
  }

  /// At how many looks to wait for launchd to say whether it runs something.
  private static let patience = 2
  /// The system does not list a process yet while it is being started. That took up to 6 ms on a
  /// busy Mac.
  private static let startTakes = Duration.milliseconds(250)

  /// Whether a slowdown had come to its end at the last look, and somebody may still be slow because
  /// of it.
  public private(set) var isEnding = false

  private var courses: [SlowdownCourse] = []
  private var family: SlowedFamily?
  /// The last look at which the records could be read.
  private var last: Snapshot?
  /// Who has their full speed back, and how long the Mac had been awake when they got it.
  private var given: [ProcessRecord.Key: Duration] = [:]
  /// Who of them had it for a while when the look before was taken.
  private var settled: Set<ProcessRecord.Key> = []
  /// Whom the look before has named for that.
  private var named: Set<ProcessRecord.Key> = []
  /// At how many looks somebody was left as they are because launchd may run them. Whoever hangs
  /// below them waits with them.
  private var waited: [ProcessRecord.Key: Int] = [:]
  /// What an earlier run of the app has slowed down. Nil until the records could be read.
  private var inherited: [Slowdown]?
  /// When the looks before that were taken. What was slowed down since then says one of these.
  private var takenBefore: Set<Date> = []
  /// Whom a person has asked to give full speed to since the look before.
  private var asked: Set<ProcessRecord.Key> = []
  private var endsAll = false

  public init() {}

  /// Ends every slowdown that one of these is a member of, with the next look.
  public mutating func end(_ members: some Sequence<ProcessRecord.Key>) {
    asked.formUnion(members)
  }

  /// Ends everything that is slowed down with the next look, and whatever turns up after that. The
  /// app is about to quit.
  public mutating func endAll() { endsAll = true }

  /// - Parameters:
  ///   - processes: Who has their full speed back by now.
  ///   - awake: How long the Mac has been awake by now.
  public mutating func didGiveFullSpeed(
    to processes: some Sequence<ProcessRecord.Key>, at awake: Duration
  ) {
    for process in processes { given[process] = awake }
  }

  /// - Parameters:
  ///   - records: Everything that is written down. Nil when it could not be read. What the look
  ///     before knew holds then.
  ///   - launch: What launchd runs. Nil when it has given no answer.
  ///   - catalog: Quicker to ask about the processes it has learned.
  public mutating func judge(
    _ records: [Slowdown]?, at reading: Reading, launch: LaunchState?, planner: CleanupPlanner,
    catalog: ProgramCatalog = .standard
  ) -> Judgement {
    judge(
      records,
      at: SlowedFamilyPass.Look(
        snapshot: reading.snapshot, tree: reading.tree, engines: Set(reading.engines.map(\.id)),
        planner: planner, catalog: catalog,
        background: BackgroundWork(tree: reading.tree, launch: launch)))
  }

  private mutating func judge(
    _ records: [Slowdown]?, at look: SlowedFamilyPass.Look
  ) -> Judgement {
    // The system could not list them. Nobody has ended because of that.
    guard !look.snapshot.processes.isEmpty else { return Judgement() }
    var judgement = Judgement()
    judgement.changes = follow(records, at: look)
    guard !courses.isEmpty else {
      isEnding = false
      family = nil
      given = [:]
      settled = []
      named = []
      waited = [:]
      return judgement
    }

    var pass = SlowedFamilyPass(look, courses: courses, after: family, settled: settled)
    let family = pass.run()
    var kin = Kin(family, at: look)
    // The work of these is done.
    for index in courses.indices where kin.members[courses[index].id] == nil {
      courses[index].isEnding = true
    }
    let ending = courses.filter(\.isEnding)
    let waiting = claim(kin.strays, for: Set(ending.map(\.id)), at: look, addingTo: &kin.due)
    var due = kin.due.values.reduce(into: Set()) { $0.formUnion($1) }
    for course in ending { due.formUnion(kin.members[course.id] ?? []) }
    judgement.fullSpeed = due.subtracting(given.keys)
      .sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
    judgement.slowed = slowed(among: kin.members)
    judgement.needsYoungerLaunchState = !waiting.isEmpty
    for index in courses.indices {
      let change = advance(
        &courses[index], with: kin, at: look, isWaiting: waiting.contains(courses[index].id))
      if let change { judgement.changes.append(change) }
    }
    let over = judgement.changes.filter(\.isOver).map(\.id)
    isEnding = courses.contains { $0.isEnding && !over.contains($0.id) }
    remember(family, at: look, naming: judgement.fullSpeed)
    return judgement
  }

  /// Once everybody is to get their full speed back, they have it a moment after the look. So they
  /// are not called slow any more, unless it has turned out that it did not work. What an earlier
  /// run of the app has slowed down is called that once, because nobody has asked for the end.
  private func slowed(
    among members: [Slowdown.ID: Set<ProcessRecord.Key>]
  ) -> Set<ProcessRecord.Key> {
    courses.reduce(into: Set()) { slowed, course in
      let slow = (members[course.id] ?? []).subtracting(given.keys)
      let isWanted = !course.isEnding || !course.isFollowed && !course.isUnwanted
      slowed.formUnion(isWanted ? slow : slow.intersection(named))
    }
  }

  // MARK: What is written down

  /// Takes over what is written down now.
  ///
  /// - Returns: What is over already.
  private mutating func follow(
    _ records: [Slowdown]?, at look: SlowedFamilyPass.Look
  ) -> [Change] {
    var outdated: [Change] = []
    if let records {
      let inherited = inherited ?? records.filter { !takenBefore.contains($0.since) }
      self.inherited = inherited
      courses = records.compactMap { record in
        if var course = courses.first(where: { $0.slowdown.isSame(as: record) }) {
          forget(Set(record.members).subtracting(course.slowdown.members + course.joined))
          course.slowdown = record
          return course
        }
        forget(record.members)
        let isInherited = inherited.contains(where: record.isSame)
        var course = SlowdownCourse(
          record, after: last, in: look.snapshot, isInherited: isInherited)
        // Whoever has slowed this down is not there any more to undo it.
        course.isEnding = isInherited
        guard isInherited, isFromBeforeRestart(record, in: look.snapshot) else { return course }
        outdated.append(Change(of: record, isOver: true))
        return nil
      }
      last = look.snapshot
    } else if inherited == nil {
      takenBefore.insert(look.snapshot.takenAt)
    }
    for index in courses.indices {
      let members = [courses[index].id] + courses[index].slowdown.members + courses[index].joined
      guard endsAll || !asked.isDisjoint(with: members) else { continue }
      courses[index].isEnding = true
      courses[index].isUnwanted = true
    }
    if records != nil { asked = [] }
    return outdated
  }

  /// These were slowed down just now, whatever has been before.
  private mutating func forget(_ processes: some Sequence<ProcessRecord.Key>) {
    for process in processes {
      given[process] = nil
      settled.remove(process)
    }
  }

  /// Whether the Mac was restarted since. Nothing is slow then, and all that runs is younger.
  private func isFromBeforeRestart(_ record: Slowdown, in snapshot: Snapshot) -> Bool {
    guard let first = snapshot.processes.first(where: { $0.pid == 1 }),
      first.startedAt > record.since
    else { return false }
    // When only the clock was set back, somebody looks older than the first of all.
    return !snapshot.processes.contains {
      $0.pid > 1 && ($0.startedAt < first.startedAt || record.members.contains($0.key))
    }
  }

  // MARK: Who runs

  /// Whoever of the slowdowns runs and can be given another speed by this user.
  private struct Kin {
    var members: [Slowdown.ID: Set<ProcessRecord.Key>] = [:]
    /// Who has to get their full speed back because of a slowdown.
    var due: [Slowdown.ID: Set<ProcessRecord.Key>] = [:]
    var strays: [(process: ProcessRecord, slowdowns: Set<Slowdown.ID>)] = []
    /// The slowdowns somebody may be slow because of whose parent has just ended.
    var undecided: Set<Slowdown.ID> = []

    init(_ family: SlowedFamily, at look: SlowedFamilyPass.Look) {
      for process in look.snapshot.processes
      where process.userID == look.planner.ownUser && !process.isZombie {
        switch family.standings[process.key] {
        case .outside?, nil: break
        case .member(let id)?: members[id, default: []].insert(process.key)
        case .exempt(let ids)?: for id in ids { due[id, default: []].insert(process.key) }
        case .stray(let ids)?: strays.append((process, ids))
        case .undecided(let ids)?: undecided.formUnion(ids)
        }
      }
    }
  }

  /// Adds the strays that may be slow because of a slowdown that ends.
  ///
  /// - Returns: The slowdowns with a stray of which launchd has to say first whether it runs it.
  private mutating func claim(
    _ strays: [(process: ProcessRecord, slowdowns: Set<Slowdown.ID>)],
    for ending: Set<Slowdown.ID>, at look: SlowedFamilyPass.Look,
    addingTo due: inout [Slowdown.ID: Set<ProcessRecord.Key>]
  ) -> Set<Slowdown.ID> {
    var waiting: Set<Slowdown.ID> = []
    var asked: Set<ProcessRecord.Key> = []
    for (process, slowdowns) in strays {
      let ids = slowdowns.intersection(ending)
      guard !ids.isEmpty else { continue }
      if let top = mayBeRunByLaunchd(process, at: look),
        waited[top, default: 0] < Self.patience
      {
        asked.insert(top)
        waiting.formUnion(ids)
      } else {
        for id in ids { due[id, default: []].insert(process.key) }
      }
    }
    for top in asked { waited[top, default: 0] += 1 }
    return waiting
  }

  /// Whom launchd may run and has not said so yet: a process or somebody above it.
  private func mayBeRunByLaunchd(
    _ process: ProcessRecord, at look: SlowedFamilyPass.Look
  ) -> ProcessRecord.Key? {
    // Whatever launchd runs leads a process group. Whoever does not was left behind by somebody.
    let above = look.tree.ancestors(of: process.pid).filter { $0.pid > 1 }
    let top = above.last ?? process
    guard top.groupID == top.pid, look.background.isPartOfItem(process) == .notYet
    else { return nil }
    return top.key
  }

  // MARK: From one look to the next

  /// Takes a slowdown on to the next look.
  ///
  /// - Returns: What has to be written down about it. Nil when nothing has changed.
  private func advance(
    _ course: inout SlowdownCourse, with kin: Kin, at look: SlowedFamilyPass.Look,
    isWaiting: Bool
  ) -> Change? {
    let members = kin.members[course.id] ?? []
    let due = kin.due[course.id] ?? []
    let written = course.slowdown.members
    course.joined = members.subtracting(written)
    course.isFollowed = true
    if course.isEnding, members.isSubset(of: given.keys) { course.looksWithoutMembers += 1 }
    let isQuiet =
      course.isEnding && !isWaiting && !kin.undecided.contains(course.id)
      && members.union(due).isSubset(of: given.keys)
    course.quietSince = isQuiet ? course.quietSince ?? look.snapshot.awake : nil
    // At the first of these looks somebody may just have been started, by a process that was slow
    // until then. By now they are in the list.
    if let since = course.quietSince, look.snapshot.awake - since >= Self.startTakes {
      return Change(of: course.slowdown, isOver: true)
    }
    // The next run of the app goes by what is written down, so whoever is still slow stays in there.
    let joined = course.joined.subtracting(given.keys)
    guard !joined.isEmpty || written.contains(where: { isSettled($0, at: look) }) else {
      return nil
    }
    return Change(
      of: course.slowdown,
      joined: joined.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) },
      left: Set(written.filter { isSettled($0, at: look) || !look.tree.isRunning($0) }))
  }

  /// Whether a process had its full speed back for a while when a look was taken.
  private func isSettled(_ key: ProcessRecord.Key, at look: SlowedFamilyPass.Look) -> Bool {
    given[key].map { look.snapshot.awake - $0 >= Self.startTakes } ?? false
  }

  private mutating func remember(
    _ family: SlowedFamily, at look: SlowedFamilyPass.Look, naming named: [ProcessRecord.Key]
  ) {
    given = given.filter { family.standings[$0.key] != nil }
    settled = Set(given.keys.filter { isSettled($0, at: look) })
    self.named = Set(named)
    waited = waited.filter { family.standings[$0.key] != nil }
    self.family = family
  }
}

extension Slowdown {
  /// Whether these are records of the same thing. The same process can be slowed down again before
  /// anybody has looked.
  fileprivate func isSame(as other: Slowdown) -> Bool { id == other.id && since == other.since }
}

extension ProcessTree {
  /// Whether this very process runs and has not just ended.
  fileprivate func isRunning(_ key: ProcessRecord.Key) -> Bool {
    process(key.pid).map { $0.key == key && !$0.isZombie } ?? false
  }
}
