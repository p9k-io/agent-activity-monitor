import AAMCore
import Foundation
import Synchronization

/// Asks launchd what it runs, and reads from the property lists what that is and when it starts.
public final class LaunchdItems: LaunchItemSource {
  /// All that launchd is ever asked. Nothing here changes what it runs.
  public static let list = ToolRunner(
    URL(fileURLWithPath: "/bin/launchctl"), arguments: ["list"])

  private let root: String
  private let home: String
  private let user: String
  private let tool: ToolRunner
  /// What the folders held the last time, by their paths.
  private let known = Mutex<[String: Contents]>([:])

  /// - Parameters:
  ///   - root: The disk all folders but the home folder are looked for on.
  ///   - user: The account name of whoever has this home folder.
  ///   - tool: Prints what launchd runs.
  public init(
    root: URL = URL(fileURLWithPath: "/"),
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    user: String = NSUserName(),
    tool: ToolRunner = LaunchdItems.list
  ) {
    self.root = root.path == "/" ? "" : root.path
    self.home = home.path
    self.user = user
    self.tool = tool
  }

  /// This takes milliseconds, unless launchd does not answer. Then it takes until the tool runs
  /// out of time.
  public func state() -> LaunchState? {
    // Before the question, because a process that starts later may not be in the answer.
    let readAt = Date.now
    guard let listing = tool.output().flatMap(LaunchctlOutput.parse) else { return nil }
    return LaunchState(
      readAt: readAt, labelByPID: listing.labelByPID, lastExit: listing.lastExit, items: items())
  }

  // MARK: The folders

  /// A folder with property lists.
  private struct Place {
    let path: String
    var isApple = false
    var isSystemWide = false
    /// The path of the application it is part of.
    var application: String?
  }

  /// What was in a folder, and what tells whether it still is.
  private struct Contents {
    let stamp: FileStamp
    let names: [String]
    var items: [String: (stamp: FileStamp, item: LaunchItem?)] = [:]
  }

  /// When two items have the same label, the one from the later folder counts. `launchctl` tells
  /// only about those that run for whoever is logged in, so they come after those for the whole
  /// Mac. What macOS came with comes before the rest, because nobody may hide behind its labels.
  private var places: [Place] {
    let applications = Self.names(in: root + "/Applications", endingWith: ".app").map {
      root + "/Applications/" + $0
    }
    return [
      Place(path: root + "/System/Library/LaunchDaemons", isApple: true, isSystemWide: true),
      Place(
        path: root + "/Library/Apple/System/Library/LaunchDaemons", isApple: true,
        isSystemWide: true),
      Place(path: root + "/System/Library/LaunchAgents", isApple: true),
      Place(path: root + "/Library/Apple/System/Library/LaunchAgents", isApple: true),
      Place(path: root + "/Library/LaunchDaemons", isSystemWide: true),
    ]
      + applications.map { Place(path: $0 + "/Contents/Library/LaunchAgents", application: $0) }
      + [
        Place(path: root + "/Library/LaunchAgents"),
        Place(path: home + "/Library/LaunchAgents"),
      ]
  }

  private static func names(in folder: String, endingWith ending: String) -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    return names.filter { $0.hasSuffix(ending) }.sorted()
  }

  /// Every item there is a file for. There are about a thousand and hardly any ever changes, so
  /// a file is read again only when it or its folder has changed.
  private func items() -> [String: LaunchItem] {
    known.withLock { known in
      var items: [String: LaunchItem] = [:]
      var found: [String: Contents] = [:]
      for place in places {
        guard let stamp = FileStamp(path: place.path) else { continue }
        var contents =
          known[place.path].flatMap { $0.stamp == stamp ? $0 : nil }
          ?? Contents(stamp: stamp, names: Self.names(in: place.path, endingWith: ".plist"))
        for name in contents.names {
          let path = place.path + "/" + name
          guard let stamp = FileStamp(path: path) else { continue }
          if contents.items[name]?.stamp != stamp {
            contents.items[name] = (stamp, item(at: path, in: place))
          }
          if let item = contents.items[name]?.item { items[item.label] = item }
        }
        found[place.path] = contents
      }
      known = found
      return items
    }
  }

  // MARK: A property list

  /// The item a property list describes. The arguments in it can hold anything, passwords
  /// included, so they are looked at here and go nowhere.
  private func item(at path: String, in place: Place) -> LaunchItem? {
    guard let data = FileManager.default.contents(atPath: path),
      let fields = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any],
      let label = fields["Label"] as? String, !label.isEmpty
    else { return nil }

    let arguments = fields["ProgramArguments"] as? [String] ?? []
    let bundled = (fields["BundleProgram"] as? String).flatMap { program in
      place.application.map { $0 + "/" + program }
    }
    // Beside a program of its own, the first argument is only the name that one is given.
    let program = fields["Program"] as? String ?? bundled ?? arguments.first
    let command = LaunchCommand(
      [program].compactMap(\.self) + arguments.dropFirst(),
      in: fields["WorkingDirectory"] as? String)
    let seconds = fields["StartInterval"] as? Int ?? 0
    return LaunchItem(
      label: label,
      file: path,
      program: program.flatMap { $0.hasPrefix("/") ? $0 : nil },
      script: command.script,
      restart: Self.restart(fields),
      everySeconds: seconds > 0 ? seconds : nil,
      hasSchedule: Self.hasSchedule(fields["StartCalendarInterval"]),
      isApple: place.isApple,
      isSystemWide: place.isSystemWide,
      isPersonal: place.isSystemWide && !place.isApple && fields["UserName"] as? String == user,
      fetchesOrDecodes: command.fetchesOrDecodes)
  }

  private static func restart(_ fields: [String: Any]) -> LaunchItem.Restart {
    if let conditions = fields["KeepAlive"] as? [String: Any] {
      // Any one that holds is enough, so the one that holds most often is what counts.
      if conditions["SuccessfulExit"] as? Bool == false { return .unlessCleanExit }
      return conditions["Crashed"] as? Bool == true ? .afterCrash : .onCondition
    }
    // `OnDemand` is how the opposite was written before there was `KeepAlive`.
    let isKept = fields["KeepAlive"] as? Bool ?? (fields["OnDemand"] as? Bool).map { !$0 }
    return isKept == true ? .always : .never
  }

  /// One time it starts at, or a list of them.
  private static func hasSchedule(_ times: Any?) -> Bool {
    times is [String: Any] || (times as? [Any])?.isEmpty == false
  }
}
