import Foundation

/// A slowdown with what the looks have found out about it besides what is written down.
struct SlowdownCourse: Sendable {
  var slowdown: Slowdown
  /// Who ran already before anything was slowed down. Everybody else may have inherited it.
  let ranBefore: Set<ProcessRecord.Key>
  /// The process groups its members were in then, as far as anybody knows.
  let groups: Set<Int32>
  /// Whether an earlier run of the app has slowed this down. It is not there any more to undo it.
  let isInherited: Bool
  /// Members the looks have found. They stay members also when that could not be written down.
  var joined: Set<ProcessRecord.Key> = []
  /// Whether the look before knew of it as well.
  var isFollowed = false
  /// Whether everybody is to get their full speed back.
  var isEnding = false
  /// Whether that is because a person has asked for it.
  var isUnwanted = false
  /// At how many looks since then no member was slow any more.
  var looksWithoutMembers = 0
  /// How long the Mac had been awake at the first of the looks since then that found nobody at all
  /// who may be slow. Nil when the last one has found somebody.
  var quietSince: Duration?

  /// - Parameters:
  ///   - last: What ran when the record was not there yet. Nil when no look has seen that.
  ///   - snapshot: What runs now.
  init(_ slowdown: Slowdown, after last: Snapshot?, in snapshot: Snapshot, isInherited: Bool) {
    self.slowdown = slowdown
    self.isInherited = isInherited
    let members = Set(slowdown.members)
    let before = isInherited ? nil : last
    groups = Set(
      ((before?.processes ?? []) + snapshot.processes).lazy.filter { members.contains($0.key) }
        .map(\.groupID))
    if let before {
      // It is written down before anything is slowed down.
      ranBefore = Set(before.processes.map(\.key))
    } else {
      // Only the clock can tell. A process can be a little older than a list it is missing from.
      let limit = slowdown.since.addingTimeInterval(-1)
      ranBefore = Set(snapshot.processes.lazy.filter { $0.startedAt <= limit }.map(\.key))
    }
  }

  var id: Slowdown.ID { slowdown.id }

  /// Whether nobody counts any more who turns up without a parent. At first it may have been
  /// started at the last moment, by a member or by whoever went back after those. Each time that
  /// takes a process that ends before anybody has seen it, so after a while it is somebody else.
  var isClosed: Bool { looksWithoutMembers >= 30 }

  func isOlder(than process: ProcessRecord) -> Bool { !ranBefore.contains(process.key) }
}

/// What every process of a look has to do with the slowdowns.
struct SlowedFamily: Sendable {
  enum Standing: Sendable, Equatable {
    /// Nothing.
    case outside
    /// It is slow, and a person has wanted that.
    case member(Slowdown.ID)
    /// It has become slow because of one of these and must not be.
    case exempt(Set<Slowdown.ID>)
    /// It has lost its parent before anybody has seen the two together. It may be slow because of
    /// one of these.
    case stray(Set<Slowdown.ID>)
    /// Its parent has ended while the list was made. The next look can tell whether it may be slow
    /// because of one of these.
    case undecided(Set<Slowdown.ID>)

    func isExempt(from id: Slowdown.ID) -> Bool {
      if case .exempt(let ids) = self { ids.contains(id) } else { false }
    }
  }

  /// Who is in a process group.
  struct Company: Sendable {
    /// The slowdowns somebody in there may be slow because of, now or at a look before.
    fileprivate(set) var slowdowns: Set<Slowdown.ID> = []
    fileprivate(set) var hasOutsider = false
    private var owners: Set<Slowdown.ID> = []
    private var hasOthers = false

    /// The slowdown all of them are members of.
    var slowdown: Slowdown.ID? { owners.count == 1 && !hasOthers ? owners.first : nil }

    fileprivate init(_ slowdowns: Set<Slowdown.ID>?) { self.slowdowns = slowdowns ?? [] }

    fileprivate mutating func add(_ standing: Standing) {
      if case .member(let id) = standing { owners.insert(id) } else { hasOthers = true }
      switch standing {
      case .member(let id): slowdowns.insert(id)
      case .exempt(let ids), .stray(let ids): slowdowns.formUnion(ids)
      case .outside: hasOutsider = true
      case .undecided: break
      }
    }
  }

  fileprivate(set) var standings: [ProcessRecord.Key: Standing] = [:]
  fileprivate(set) var companies: [Int32: Company] = [:]
}

/// Finds out what every process of one look has to do with the slowdowns.
///
/// A slow process hands that on to whatever it starts. Who has started whom is known best when a
/// process is seen first, because later its parent may be gone. So everybody is judged then, and
/// that holds for as long as they run.
struct SlowedFamilyPass {
  /// What a look has found, as far as it matters here.
  struct Look {
    let snapshot: Snapshot
    let tree: ProcessTree
    let engines: Set<ProcessRecord.Key>
    let planner: CleanupPlanner
    let catalog: ProgramCatalog
    let background: BackgroundWork
  }

  private let look: Look
  private let courses: [SlowdownCourse]
  private let previous: SlowedFamily?
  private let settled: Set<ProcessRecord.Key>
  private let slowdownOf: [ProcessRecord.Key: Slowdown.ID]
  private var family = SlowedFamily()

  /// - Parameters:
  ///   - previous: What the look before has found out, when something was slowed down by then.
  ///   - settled: Who had their full speed back for a while when that look was taken. They have
  ///     nothing to do with it any more, nor does whatever they have started since.
  init(
    _ look: Look, courses: [SlowdownCourse], after previous: SlowedFamily?,
    settled: Set<ProcessRecord.Key>
  ) {
    self.look = look
    self.courses = courses
    self.previous = previous
    self.settled = settled
    // What is written down goes first. Whoever was found may have been slowed down again since.
    let written = courses.flatMap { course in course.slowdown.members.map { ($0, course.id) } }
    let found = courses.flatMap { course in course.joined.map { ($0, course.id) } }
    slowdownOf = Dictionary(written + found, uniquingKeysWith: { first, _ in first })
  }

  mutating func run() -> SlowedFamily {
    for process in look.snapshot.processes {
      let standing = standing(of: process)
      guard !process.isZombie else { continue }
      let group = process.groupID
      let before = previous?.companies[group]?.slowdowns
      family.companies[group, default: SlowedFamily.Company(before)].add(standing)
    }
    return family
  }

  private mutating func standing(of process: ProcessRecord) -> SlowedFamily.Standing {
    if let known = family.standings[process.key] { return known }
    // Nobody is above themselves, unless the list is broken. Then it ends here.
    family.standings[process.key] = .undecided([])
    let standing = judge(process)
    family.standings[process.key] = standing
    return standing
  }

  private mutating func judge(_ process: ProcessRecord) -> SlowedFamily.Standing {
    if settled.contains(process.key) { return .outside }
    let before = previous?.standings[process.key]
    if let id = slowdownOf[process.key] { return judge(process, memberOf: id, before: before) }
    // What was found out once holds, except for a slowdown nobody knew of at the look before.
    switch before {
    case .exempt(let ids)?:
      let known = Set(courses.map(\.id)).intersection(ids)
      return known.isEmpty ? .outside : .exempt(known)
    case .stray(let ids)?: return stray(process, of: mayComeFrom(process, ids))
    // It is written down nowhere, because nobody can give it back.
    case .member(let id)? where process.userID != look.planner.ownUser: return .member(id)
    // The last of these could not be slowed down.
    case .outside?, .undecided?, nil, .member?: break
    }

    let open = courses.filter { !($0.isFollowed && before == .outside) }
    guard !open.isEmpty else { return .outside }
    if process.parentPID > 1, let parent = look.tree.process(process.parentPID) {
      return inherit(process, from: parent, among: open)
    }
    if case .undecided(let ids)? = before {
      return judge(orphan: process, among: mayComeFrom(process, ids))
    }
    let starters = open.filter { mayHaveStarted(process, because: $0) }
    guard process.parentPID > 1, !starters.isEmpty else {
      return judge(orphan: process, among: starters)
    }
    return .undecided(Set(starters.map(\.id)))
  }

  /// The slowdowns the look before has named for somebody, and those it did not know of.
  private mutating func mayComeFrom(
    _ process: ProcessRecord, _ ids: Set<Slowdown.ID>
  ) -> [SlowdownCourse] {
    courses.filter {
      ids.contains($0.id) || !$0.isFollowed && mayHaveStarted(process, because: $0)
    }
  }

  /// Somebody who is written down, or was found by an earlier look.
  private mutating func judge(
    _ process: ProcessRecord, memberOf id: Slowdown.ID, before: SlowedFamily.Standing?
  ) -> SlowedFamily.Standing {
    // This one a person has chosen, whatever it is.
    guard process.key != id else { return .member(id) }
    // It was not known for an engine yet, or for a part of one.
    if look.engines.contains(process.key) || before?.isExempt(from: id) == true {
      return .exempt([id])
    }
    if process.parentPID > 1, let parent = look.tree.process(process.parentPID),
      standing(of: parent).isExempt(from: id)
    {
      return .exempt([id])
    }
    return .member(id)
  }

  private mutating func inherit(
    _ process: ProcessRecord, from parent: ProcessRecord, among courses: [SlowdownCourse]
  ) -> SlowedFamily.Standing {
    let standing = standing(of: parent)
    switch standing {
    case .outside, .undecided: return standing
    case .stray(let ids): return stray(process, of: courses.filter { ids.contains($0.id) })
    case .member, .exempt: break
    }
    let mustBeFast = mustBeFast(process)
    // Nobody is older than their parent. And whatever a member had started when an earlier run of
    // the app has slowed it down is written down, unless it must not be slow.
    let older = courses.filter {
      $0.isOlder(than: process) || $0.isOlder(than: parent) || $0.isInherited && !mustBeFast
    }.map(\.id)
    if case .member(let id) = standing {
      guard older.contains(id) else { return .outside }
      return mustBeFast ? .exempt([id]) : .member(id)
    }
    let ids = older.filter(standing.isExempt)
    return ids.isEmpty ? .outside : .exempt(Set(ids))
  }

  // MARK: Without a parent

  /// Whether somebody of a slowdown may have started a process that has no parent any more.
  private mutating func mayHaveStarted(
    _ process: ProcessRecord, because course: SlowdownCourse
  ) -> Bool {
    guard course.isOlder(than: process), !course.isClosed else { return false }
    return process.groupID == process.pid || !belongsToOutsider(process.groupID, for: course)
  }

  /// Launchd is above whoever has lost their parent, and above all it runs itself.
  private mutating func judge(
    orphan process: ProcessRecord, among courses: [SlowdownCourse]
  ) -> SlowedFamily.Standing {
    guard process.userID == look.planner.ownUser else { return .outside }
    if process.groupID == process.pid {
      // Launchd may run it: whatever it runs leads a process group. And nobody was in there before,
      // even if the group of somebody who has ended had the same number.
      return isOfSystem(process) ? .outside : stray(process, of: courses)
    }
    // At the first look it may have been started before anybody was slow, while a person decided.
    if let id = slowdown(ofGroup: process.groupID),
      courses.contains(where: { $0.id == id && $0.isFollowed })
    {
      return mustBeFast(process) ? .exempt([id]) : .member(id)
    }
    return stray(process, of: courses)
  }

  private func stray(
    _ process: ProcessRecord, of courses: [SlowdownCourse]
  ) -> SlowedFamily.Standing {
    // What launchd runs has not inherited anything. Once its item has ended, nobody can tell.
    guard !courses.isEmpty, look.background.isPartOfItem(process) != .yes else { return .outside }
    let ids = Set(courses.map(\.id))
    return mustBeFast(process) ? .exempt(ids) : .stray(ids)
  }

  /// The slowdown whose members alone can have started something in a process group: nobody else
  /// was in there at the look before, or a member has made the group.
  private mutating func slowdown(ofGroup group: Int32) -> Slowdown.ID? {
    if let id = previous?.companies[group]?.slowdown { return id }
    guard let leader = look.tree.process(group), case .member(let id) = standing(of: leader),
      courses.contains(where: { $0.id == id && $0.isOlder(than: leader) })
    else { return nil }
    return id
  }

  /// Whether a process group is that of somebody who has nothing to do with a slowdown, and
  /// nobody of the slowdown was ever seen in there.
  private mutating func belongsToOutsider(_ group: Int32, for course: SlowdownCourse) -> Bool {
    // Nobody can tell who was in there before the app was started.
    guard course.isFollowed || !course.isInherited else { return false }
    let company = previous?.companies[group]
    guard !course.groups.contains(group), company?.slowdowns.contains(course.id) != true else {
      return false
    }
    return company?.hasOutsider == true
      || look.tree.process(group).map { standing(of: $0) == .outside } == true
  }

  /// Whether macOS has started something for itself, for an application or for an extension of
  /// one. Some of these it slows down itself.
  ///
  /// It starts nothing but what a bundle is for. Whatever else lies in there was started by another
  /// process, and has inherited it when that one was slow.
  private func isOfSystem(_ process: ProcessRecord) -> Bool {
    let facts = look.catalog.facts(about: process)
    if facts.isForMacOS { return true }
    guard let bundle = SystemPlaces.bundle(startedAs: process.executablePath) else { return false }
    // The browser of a test tool is called like an application and is none.
    return !bundle.hasSuffix(".app") || facts.application != nil
  }

  // MARK: Who must not be slow

  /// An engine does the work of other Sessions, and the app has to undo all of this.
  private func mustBeFast(_ process: ProcessRecord) -> Bool {
    look.engines.contains(process.key) || look.planner.refusal(of: process) == .protected
  }
}
