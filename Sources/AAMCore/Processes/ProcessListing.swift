import Foundation

/// The lines of the table of processes, as they are for one look and one question.
///
/// It knows whom each of its lines stands for. Whoever is asked to do something with a line asks
/// the listing it was drawn from, because in a later one another process can stand there.
public struct ProcessListing: Sendable {
  /// What it answers.
  public let question: ProcessQuestion
  public let rows: [ProcessRow]
  /// How many processes there are of those a person has asked for, on show or not.
  public let count: Int
  /// The memory they hold.
  public let memoryBytes: UInt64
  /// How many processes a search that has found nothing would find without the filter.
  public let foundElsewhere: Int
  private let places: [ProcessRecord.Key: Int]
  /// Knows what is below a line that is closed.
  private let tree: ProcessTree

  /// - Parameters:
  ///   - profiles: Every process of the look.
  ///   - tree: Knows what has started what.
  ///   - ownUser: The account of the person.
  public init(
    of profiles: [ProcessProfile], in tree: ProcessTree, for question: ProcessQuestion,
    ownUser: UInt32, now: Date
  ) {
    let matches = question.matches(in: profiles, ownUser: ownUser)
    let lines = Lines(profiles: profiles, matches: matches, question: question, now: now)
    var rows =
      switch question.layout {
      case .list: lines.list()
      case .tree: lines.tree(in: tree)
      }
    for place in rows.indices { rows[place].id = place }
    self.question = question
    self.rows = rows
    self.tree = tree
    count = matches.count { $0 }
    memoryBytes = zip(profiles, matches).reduce(0) { sum, next in
      next.1 ? sum + next.0.process.memoryBytes : sum
    }
    foundElsewhere =
      rows.isEmpty && question.isSearching
      ? profiles.count(where: ProcessSearch(question.search).finds) : 0
    places = Dictionary(
      rows.lazy.map { ($0.process, $0.id) }, uniquingKeysWith: { first, _ in first })
  }

  /// Where a process stands. Nil when it is not on show.
  public func place(of process: ProcessRecord.Key) -> Int? { places[process] }

  /// The line of what has started the process of another one. Nil for a root.
  public func row(above row: ProcessRow) -> ProcessRow? {
    rows.prefix(row.id).last { $0.depth < row.depth }
  }

  /// The process of a line and everything below it, on show or not.
  func branch(of row: ProcessRow) -> [ProcessRecord.Key] {
    [row.process] + tree.descendants(of: row.process.pid).map(\.key)
  }
}

/// Puts the processes of a look in lines.
private struct Lines {
  let profiles: [ProcessProfile]
  /// Whether each of them is one a person has asked for.
  let matches: [Bool]
  let question: ProcessQuestion
  let isNarrow: Bool
  let now: Date

  init(profiles: [ProcessProfile], matches: [Bool], question: ProcessQuestion, now: Date) {
    self.profiles = profiles
    self.matches = matches
    self.question = question
    isNarrow = question.isNarrow
    self.now = now
  }

  func list() -> [ProcessRow] {
    zip(profiles, matches).filter(\.1).map { profile, _ in
      ProcessRow(profile, ProcessTotals(profile), detail: profile.detail(besides: []), now: now)
    }
    .sorted(using: question.order)
  }

  /// A line that waits for the lines before it, with what is needed for those below it.
  private struct Pending {
    let row: ProcessRow
    let place: Int
    /// Whether it is one a person has asked for, or something such a one has started.
    let isInside: Bool
    /// What the lines above those below it say.
    let said: [String]
  }

  func tree(in tree: ProcessTree) -> [ProcessRow] {
    let forest = ProcessForest(profiles.map(\.process), in: tree)
    var totals = profiles.map(ProcessTotals.init)
    // Whether something a person has asked for is somewhere below.
    var leads = Array(repeating: false, count: profiles.count)
    for place in forest.downwards.reversed() {
      guard let above = forest.parents[place] else { continue }
      totals[above].add(totals[place])
      if matches[place] || leads[place] { leads[above] = true }
    }

    /// What there is to see right below a process, or of the roots.
    func shown(_ places: [Int], isInside: Bool) -> [Int] {
      isInside ? places : places.filter { matches[$0] || leads[$0] }
    }

    /// What runs in a line that is closed, when that is one thing: the Session, the Project or the
    /// application that the nearest of those below it belong to, as long as no line above says it.
    func contents(of place: Int, besides said: [String]) -> String? {
      var contents: String?
      var pending = forest.children[place]
      while let next = pending.popLast() {
        guard let owner = profiles[next].belonging.distinction, !said.contains(owner) else {
          pending += forest.children[next]
          continue
        }
        guard contents == nil || contents == owner else { return nil }
        contents = owner
      }
      return contents
    }

    /// The lines of some that hang below the same process, the last one first.
    func lines(_ places: [Int], depth: Int, isInside: Bool, said: [String]) -> [Pending] {
      shown(places, isInside: isInside).map { place in
        let profile = profiles[place]
        let isInside = isInside || matches[place]
        let detail = profile.detail(besides: said)
        let opensByItself = leads[place] && (isNarrow || !matches[place])
        let isOpen = question.isOpen(profile.id, opensByItself: opensByItself)
        let hasMore = !shown(forest.children[place], isInside: isInside).isEmpty
        // A terminal has a line for each of its shells, and they would all read the same. A root
        // is hardly ever one of many.
        let needsContents = detail == nil && hasMore && !isOpen && depth > 0
        let row = ProcessRow(
          profile, totals[place], detail: detail,
          contents: needsContents ? contents(of: place, besides: said) : nil, depth: depth,
          branch: hasMore ? isOpen ? .open : .closed : .none, opensByItself: opensByItself,
          isMatch: matches[place], now: now)
        let more = [row.name, detail].compactMap(\.self).filter { !said.contains($0) }
        return Pending(row: row, place: place, isInside: isInside, said: said + more)
      }
      .sorted { question.order.compare($1.row, $0.row) == .orderedAscending }
    }

    // A chain of processes can be as long as macOS allows, so this does not call itself.
    var rows: [ProcessRow] = []
    var pending = lines(forest.roots, depth: 0, isInside: false, said: [])
    while let next = pending.popLast() {
      rows.append(next.row)
      if next.row.branch == .open {
        pending += lines(
          forest.children[next.place], depth: next.row.depth + 1, isInside: next.isInside,
          said: next.said)
      }
    }
    return rows
  }
}
