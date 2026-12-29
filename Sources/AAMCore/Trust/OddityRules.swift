import Foundation

/// What is known about odd things from before the look.
public struct OddityHistory: Sendable, Equatable {
  /// When each background item was seen for the first time. Those that were there when the app ran
  /// for the first time are left out: nobody knows for how long they had been.
  public var appeared: [LaunchItem.ID: Date]
  /// The background items that a `FailureWatch` has found failing.
  public var failing: Set<LaunchItem.ID>
  /// What a person said is fine.
  public var dismissed: Set<Oddity.ID>

  public init(
    appeared: [LaunchItem.ID: Date] = [:], failing: Set<LaunchItem.ID> = [],
    dismissed: Set<Oddity.ID> = []
  ) {
    self.appeared = appeared
    self.failing = failing
    self.dismissed = dismissed
  }
}

/// Finds what a person may want to look at among the programs that run and the background items.
///
/// It tells facts, and what they mean is up to the person. Whatever is ordinary on the Mac of a
/// developer is left out: nobody goes through a list that is full of it.
public struct OddityRules {
  /// For how long a background item is new, in seconds.
  private static let newness: TimeInterval = 7 * 24 * 3600
  /// What the programs of macOS are called, without the names others use as well: for a router, for
  /// a compiler, for whatever lets people log in, and for one that lists files.
  private static let namesOfApple = Set(ProgramCatalog.standard.system.flatMap(\.files))
    .subtracting(["bird", "dmd", "login", "lsd"])
  /// How identifiers begin that look like Apple's and that Apple has not signed all the same: the
  /// debugger, which many editors bring along, what runs the tests in Xcode, and what a person makes
  /// with Automator, with Script Editor, with Shortcuts and from a website in Safari.
  private static let sharedIdentifiers = [
    "com.apple.debugserver", "com.apple.lldb", "com.apple.xctest", "com.apple.automator.",
    "com.apple.ScriptEditor.id.", "com.apple.shortcuts.", "com.apple.Safari.WebApp.",
  ]

  private let catalog: ProgramCatalog
  private let projects: any ProjectResolver

  /// - Parameters:
  ///   - catalog: Quicker to ask about the processes it has learned.
  ///   - projects: Tells whether a file belongs to a repository.
  public init(
    catalog: ProgramCatalog = .standard, projects: any ProjectResolver = DirectoryAsProject()
  ) {
    self.catalog = catalog
    self.projects = projects
  }

  /// - Parameters:
  ///   - index: Knows the Projects in which Sessions have worked.
  ///   - signature: Tells who signed the program of a process. Nil when nobody has read that yet.
  ///   - signatureOfFile: Tells the same of a file that a background item runs, by its path. It is
  ///     asked only when the answer matters.
  /// - Returns: What is odd about a program is there once for each process that runs it, always
  ///   with the same `Oddity.id`.
  public func judge(
    _ reading: Reading, launch: LaunchState?, index: AttributionIndex, history: OddityHistory,
    now: Date, signature: (ProcessRecord) -> CodeSignature?,
    signatureOfFile: (String) -> CodeSignature?
  ) -> [Oddity] {
    let programs = oddPrograms(in: reading, launch: launch, index: index, signature: signature)
    let items =
      launch.map { launch in
        oddItems(in: launch, index: index, history: history, now: now) { item in
          reading.snapshot.processes.contains {
            launch.item(of: $0)?.id == item.id
              && Self.isMadeByApple($0.executablePath, signature($0))
          } || Self.isMadeByApple(item, signatureOfFile)
        }
      } ?? []
    return (programs + items).filter { !history.dismissed.contains($0.id) }.sorted {
      ($0.kind.rank, $0.subject, $0.id, $0.process?.pid ?? 0)
        < ($1.kind.rank, $1.subject, $1.id, $1.process?.pid ?? 0)
    }
  }

  // MARK: Programs

  private func oddPrograms(
    in reading: Reading, launch: LaunchState?, index: AttributionIndex,
    signature signatureOf: (ProcessRecord) -> CodeSignature?
  ) -> [Oddity] {
    lazy var strangers = Self.strangers(in: reading, launch: launch)
    return reading.snapshot.processes.flatMap { process -> [Oddity] in
      let path = process.executablePath
      guard let signature = signatureOf(process), signature.signer != .apple,
        // Of a file nobody could read there is nothing to say.
        let file = signature.file,
        // A process goes on with the file it was started from. A younger file is another one.
        file.modifiedAt <= process.startedAt,
        // Nobody can change what macOS came with.
        !SystemPlaces.isPartOfMacOS(path)
      else { return [] }
      // Agents build programs and give them names all day long, and so do the people beside them.
      func isOwnWork() -> Bool {
        !strangers.contains(process.pid) || isInProject(path, index: index)
      }

      var kinds: [Oddity.Kind] = []
      if let flaw = Self.flaw(of: signature.signer, at: path), !isOwnWork() { kinds.append(flaw) }
      if Self.isLikeApple(signature.identifier)
        || Self.namesOfApple.contains(process.name) && !Self.saysWhoMadeIt(path, signature)
          && !isOwnWork(),
        !Self.isBuiltFromSourcesOfApple(path, signature)
      {
        kinds.append(.poses)
      }
      return kinds.map { kind in
        Oddity(
          id: Oddity.id(kind, path, file), kind: kind, subject: subject(process),
          explanation: kind == .poses
            ? Oddity.poses : Oddity.explanation(of: signature.signer),
          process: process.key)
      }
    }
  }

  /// The processes no Session has anything to do with, by their identifiers.
  ///
  /// A folder alone ties a process to a Project when nobody knows where else it comes from. Of what
  /// a background item runs, launchd says that itself.
  private static func strangers(in reading: Reading, launch: LaunchState?) -> Set<Int32> {
    let background = BackgroundWork(tree: reading.tree, launch: launch)
    let inFolders = reading.inventory.projects.flatMap(\.loose)
      .filter { $0.evidence == .inferred && !$0.isOwnerUnknown }.map(\.process)
    return Set(
      (reading.inventory.unattributed + inFolders.filter { background.job(around: $0) != nil })
        .map(\.pid))
  }

  /// What there is to say about a signature that is broken or missing. Nil where that is ordinary.
  private static func flaw(of signer: CodeSigner, at path: String) -> Oddity.Kind? {
    switch signer {
    case .invalid where !ProgramPlace.isForBuilds(path): .invalidSignature
    case .unsigned where !ProgramPlace.isSeldomSigned(path): .unsigned
    default: nil
    }
  }

  private static func isLikeApple(_ identifier: String?) -> Bool {
    guard let identifier, identifier.hasPrefix("com.apple.") else { return false }
    return !sharedIdentifiers.contains(where: identifier.hasPrefix)
  }

  /// WebKit, Swift and many a tool are open source. Whoever builds them does not give their parts
  /// new names.
  private static func isBuiltFromSourcesOfApple(
    _ path: String, _ signature: CodeSignature
  ) -> Bool {
    SystemPlaces.isTestBrowser(path) || path.containsBytes(of: ".xctoolchain/")
      || ProgramPlace.isBuiltByPackageManager(path) || isWebKitOfBrowser(path, signature)
  }

  /// Whether it is a part of the WebKit that a browser brings along in place of the one of macOS.
  /// Whoever has made the browser answers for it: signed by nobody Apple knows, or anywhere else,
  /// the same name could be meant to deceive.
  private static func isWebKitOfBrowser(_ path: String, _ signature: CodeSignature) -> Bool {
    signature.identifier?.hasPrefix("com.apple.WebKit.") == true
      && path.containsBytes(of: "/WebKit.framework/") && isInApplicationOfDeveloper(path, signature)
  }

  /// Whether everything but the name of a program tells who has made it. Others call an application
  /// like a part of macOS too, and Apple has checked who they are.
  private static func saysWhoMadeIt(_ path: String, _ signature: CodeSignature) -> Bool {
    signature.identifier?.hasPrefix("com.apple.") != true
      && isInApplicationOfDeveloper(path, signature)
  }

  /// Whether it lies in an application, and somebody Apple knows has signed it.
  private static func isInApplicationOfDeveloper(
    _ path: String, _ signature: CodeSignature
  ) -> Bool {
    guard case .developer = signature.signer else { return false }
    return SystemPlaces.application(around: path) != nil
  }

  /// The signature is that of the file, so what an interpreter runs does not matter.
  private func subject(_ process: ProcessRecord) -> String {
    let facts = catalog.facts(about: process)
    return facts.application == nil ? process.name : facts.program.label
  }

  /// Whether a file belongs to a Project a Session has worked in, or to any repository.
  private func isInProject(_ path: String, index: AttributionIndex) -> Bool {
    // The way the resolver gives a path back when there is no repository around it.
    let path = "/" + path.split(separator: "/").joined(separator: "/")
    let repository = projects.project(for: path)
    return index.project(containing: path).map { !ProgramCatalog.isTooWide($0) } ?? false
      || repository.root != path && !ProgramCatalog.isTooWide(repository)
  }

  // MARK: Background items

  /// Whether a program shows that Apple has made what it is there for. One that comes with macOS
  /// shows nothing: it does the work of anybody.
  private static func isMadeByApple(_ path: String, _ signature: CodeSignature?) -> Bool {
    guard !SystemPlaces.isPartOfMacOS(path) else { return false }
    // Nobody has read the signature of a program that was only just found. Until then nothing is
    // said, as about any program. Without a path nobody ever will.
    return signature.map { $0.signer == .apple } ?? path.hasPrefix("/")
  }

  /// Whether the programs in the file of an item show that. Most items run only when somebody asks
  /// for them, so it does not matter whether they do. Beside a program of somebody else, one of
  /// Apple shows nothing.
  private static func isMadeByApple(
    _ item: LaunchItem, _ signatureOf: (String) -> CodeSignature?
  ) -> Bool {
    let telling = item.places.filter { !SystemPlaces.isPartOfMacOS($0) }
    return !telling.isEmpty && telling.allSatisfy { isMadeByApple($0, signatureOf($0)) }
  }

  /// - Parameter isMadeByApple: Whether an item is there for something that Apple has made.
  private func oddItems(
    in launch: LaunchState, index: AttributionIndex, history: OddityHistory, now: Date,
    isMadeByApple: (LaunchItem) -> Bool
  ) -> [Oddity] {
    let failures = launch.failures
    return launch.domains.flatMap { domain in
      domain.items.values.flatMap { item -> [Oddity] in
        guard !item.isApple else { return [] }
        var odd: [Oddity] = []
        /// - Parameter program: What the item runs, by its path on the command line and by the one
        ///   that makes it odd.
        func add(
          _ kind: Oddity.Kind, _ explanation: String,
          about program: (path: String, place: String)? = nil
        ) {
          let stamp = program.flatMap { launch.programs[$0.path] }
          odd.append(
            Oddity(
              id: Oddity.id(kind, item.file, item.stamp, stamp), kind: kind,
              subject: program?.place.lastComponent ?? item.label, explanation: explanation,
              item: item.id))
        }

        if domain.hasLoaded(item) {
          if let program = oddProgram(of: item, index: index) {
            add(.oddPlace, Oddity.oddPlace, about: program)
          }
          if item.fetchesOrDecodes { add(.fetchesOnStart, Oddity.fetchesOnStart) }
        }
        if item.label.hasPrefix("com.apple."), domain.isInUse(item), !isMadeByApple(item) {
          add(.poses, Oddity.posesAsItem)
        }
        if let seenAt = history.appeared[item.id], domain.isInUse(item),
          now.timeIntervalSince(seenAt) < Self.newness
        {
          // When the app was not running it came before that, and its file knows when. One in an
          // application only knows since when that has been there.
          let changedAt = item.isInApplication ? nil : item.changedAt
          add(.newItem, Oddity.appeared(at: min(seenAt, changedAt ?? seenAt), now: now))
        }
        if let failure = failures[item.id], history.failing.contains(item.id) {
          add(.failing, Oddity.failed(item, with: failure.exit))
        }
        return odd
      }
    }
  }

  /// The first program from an odd place that an item runs: its path on the command line, and the
  /// one that is odd.
  private func oddProgram(
    of item: LaunchItem, index: AttributionIndex
  ) -> (path: String, place: String)? {
    // What anybody can read in the file comes before what only a link tells.
    let places =
      item.programs.map { ($0, $0) }
      + item.programs.compactMap { path in item.links[path].map { (path, $0) } }
    return places.first { isOddPlace($0.1, index: index) }
  }

  /// What a person keeps in a repository is hidden from nobody.
  private func isOddPlace(_ path: String, index: AttributionIndex) -> Bool {
    ProgramPlace.isTemporary(path)
      || ProgramPlace.isHidden(path) && !isInProject(path, index: index)
  }
}

extension Oddity {
  /// - Parameter files: The files it is about, as they are. When one of them changes, it is
  ///   another oddity, and what a person said about this one does not count.
  fileprivate static func id(_ kind: Kind, _ path: String, _ files: FileStamp?...) -> ID {
    let stamps = files.compactMap(\.self).map {
      "\($0.size) \($0.modifiedSeconds).\($0.modifiedNanoseconds)"
    }
    return ([kind.rawValue, ProgramPlace.lasting(path)] + stamps).joined(separator: " ")
  }
}

extension Oddity.Kind {
  /// Its place among the kinds.
  fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
