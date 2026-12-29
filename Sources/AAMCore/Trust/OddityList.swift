/// What the section Cleanup lists besides the findings: background items whose last run failed, and
/// whatever else is worth a look.
public struct OddityList: Sendable, Equatable {
  /// An Oddity with what a person can do about it.
  public struct Row: Sendable, Equatable, Identifiable {
    public let oddity: Oddity
    /// What the Finder can show: the file that describes a background item, or the program. A
    /// program can end while the row is on show, so its path is kept here. Nil when nobody knows it.
    public let file: String?
    /// The command that switches a background item off. Nil for a program, and for an item without
    /// one.
    public let stopCommand: String?

    public var id: Oddity.ID { oddity.id }

    /// What finding it fine does. That holds for an item that fails as well: one that runs only at
    /// login may be listed for weeks before it runs again. What lies in an odd place is a file of
    /// its own, and another one there is another matter.
    public var fineHelp: String {
      let subject = oddity.item == nil ? "program" : "background item"
      let change =
        switch oddity.kind {
        case .oddPlace: "\(subject) or what it runs changes"
        case .failing: "\(subject) changes, however its next runs end"
        default: "\(subject) changes"
        }
      return "It is not listed again until the \(change). Nothing takes this back."
    }
  }

  public let failing: [Row]
  public let worthLooking: [Row]

  /// - Parameters:
  ///   - oddities: Each of them once.
  ///   - launch: What launchd runs. Nil when it has given no answer.
  ///   - tree: Everything that ran at that look.
  public init(of oddities: [Oddity], launch: LaunchState?, tree: ProcessTree) {
    let rows = oddities.map { oddity in
      Row(
        oddity: oddity, file: oddity.item ?? oddity.process.flatMap { Self.file(of: $0, in: tree) },
        stopCommand: oddity.item.flatMap { launch?.item(withID: $0)?.stopCommand })
    }
    failing = rows.filter { $0.oddity.kind == .failing }
    worthLooking = rows.filter { $0.oddity.kind != .failing }
  }

  /// The application, when it is the program that one starts with: that is what a person knows.
  private static func file(of key: ProcessRecord.Key, in tree: ProcessTree) -> String? {
    guard let process = tree.process(key.pid), process.key == key,
      // Of some processes macOS tells only the name.
      process.executablePath.hasPrefix("/")
    else { return nil }
    let path = process.executablePath
    guard let application = SystemPlaces.application(of: path),
      SystemPlaces.isMainFile(path, of: application)
    else { return path }
    return application
  }
}
