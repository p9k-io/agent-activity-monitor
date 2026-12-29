/// How the table of processes is laid out.
public enum ProcessLayout: Sendable, CaseIterable, Identifiable {
  /// Each process for itself.
  case list
  /// Each process with what it has started below it.
  case tree

  public var id: Self { self }
}

/// Which processes the table is about.
public enum ProcessFilter: Sendable, CaseIterable, Identifiable {
  case all
  /// Those of the person's own account.
  case mine
  /// Those nobody needs any more, which is what the section Cleanup offers.
  case canGo
  /// Those a person has slowed down.
  case slowed

  public var id: Self { self }
}

/// What a person wants to see in the table of processes.
public struct ProcessQuestion: Sendable, Equatable {
  /// A line a person has closed although it leads to something they look for. It is closed for as
  /// long as they look for just that, and has nothing to do with what is open when they do not.
  private struct Fold: Hashable {
    let process: ProcessRecord.Key
    let filter: ProcessFilter
    let search: String
  }

  public var layout = ProcessLayout.tree
  public var filter = ProcessFilter.mine
  /// A name, whom something belongs to, a process identifier, or a port as `:3000`.
  public var search = ""
  public var order = ProcessOrder(by: .cpu)
  /// The processes whose line a person has opened in the tree, for as long as they run.
  private var opened: Set<ProcessRecord.Key> = []
  private var folds: Set<Fold> = []

  public init() {}

  // MARK: What it asks for

  /// Whether anything is looked for. Blanks alone are not.
  public var isSearching: Bool { !ProcessSearch(search).isEmpty }

  /// Whether a person looks for something in particular. All of that is on show then, however deep
  /// in the tree it is.
  var isNarrow: Bool { filter == .canGo || filter == .slowed || isSearching }

  /// Whether each of these is one a person has asked for.
  ///
  /// - Parameters:
  ///   - ownUser: The account of the person.
  ///   - offered: What the section Cleanup offers.
  func matches(
    in profiles: [ProcessProfile], ownUser: UInt32, offered: Set<ProcessRecord.Key>
  ) -> [Bool] {
    let search = ProcessSearch(search)
    return profiles.map { profile in
      let isIncluded =
        switch filter {
        case .all: true
        case .mine: profile.process.userID == ownUser
        case .canGo: offered.contains(profile.id)
        case .slowed: profile.isSlowed
        }
      return isIncluded && search.finds(profile)
    }
  }

  // MARK: What is open

  /// Whether what a process has started is on show below its line.
  ///
  /// - Parameter opensByItself: Whether it leads to something a person looks for.
  func isOpen(_ process: ProcessRecord.Key, opensByItself: Bool) -> Bool {
    opensByItself ? !folds.contains(fold(process)) : opened.contains(process)
  }

  /// Shows what a process has started below its line.
  ///
  /// - Parameters:
  ///   - listing: The one the line is in.
  ///   - isDeep: Whether everything further down opens as well.
  public mutating func open(
    _ row: ProcessRow, in listing: ProcessListing, withAllBelow isDeep: Bool = false
  ) {
    guard row.branch != .none else { return }
    if isDeep {
      open(listing.branch(of: row))
    } else if row.opensByItself {
      folds.remove(fold(row.process))
    } else {
      opened.insert(row.process)
    }
  }

  /// Hides it again.
  public mutating func close(
    _ row: ProcessRow, in listing: ProcessListing, withAllBelow isDeep: Bool = false
  ) {
    guard row.branch != .none else { return }
    if isDeep {
      let processes = listing.branch(of: row)
      folds.formUnion(processes.map(fold))
      opened.subtract(processes)
    } else if row.opensByItself {
      folds.insert(fold(row.process))
    } else {
      opened.remove(row.process)
    }
  }

  /// Opens every line above a process, so that it has one itself.
  public mutating func openAbove(_ process: ProcessRecord.Key, in tree: ProcessTree) {
    // The system gives the number of a process that has ended to another one.
    guard tree.process(process.pid)?.key == process else { return }
    open(tree.ancestors(of: process.pid).map(\.key))
  }

  mutating func open(_ processes: [ProcessRecord.Key]) {
    folds.subtract(processes.map(fold))
    opened.formUnion(processes)
  }

  private func fold(_ process: ProcessRecord.Key) -> Fold {
    Fold(process: process, filter: filter, search: search)
  }

  // MARK: Coming from elsewhere

  /// Changes as little as it takes for a process to have a line. A search is over in any case:
  /// whoever comes from elsewhere has not typed it for this.
  ///
  /// - Parameters:
  ///   - profiles: Every process of the look.
  ///   - findings: What the section Cleanup offers.
  ///   - ownUser: The account of the person.
  public mutating func reveal(
    _ process: ProcessRecord.Key, among profiles: [ProcessProfile], in tree: ProcessTree,
    offering findings: [StaleFinding], ownUser: UInt32
  ) {
    search = ""
    guard profiles.contains(where: { $0.id == process }) else { return }
    openAbove(process, in: tree)
    // What has a line and what has none is decided in one place, so that one is asked.
    let listing = ProcessListing(
      of: profiles, in: tree, offering: findings, for: self, ownUser: ownUser, now: .distantPast)
    if listing.place(of: process) == nil { filter = .all }
  }

  /// Looks for something among all processes.
  public mutating func look(for text: String) {
    search = text
    filter = .all
  }
}
