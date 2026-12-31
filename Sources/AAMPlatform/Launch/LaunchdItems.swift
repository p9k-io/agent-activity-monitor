import AAMCore
import Foundation
import Synchronization

/// Asks launchd what it runs, and reads from the property lists what that is and when it starts.
public final class LaunchdItems: LaunchItemSource {
  /// All that launchd is ever asked. Nothing here changes what it runs.
  public static let list = reader()
  // ToolRunner rejects a second request while busy. Give each independent consumer a
  // single runner so the first sampler look cannot hide registrations from Startup or Services.
  static let startupList = reader()
  public static let inventoryList = reader()
  static let servicesList = reader()
  package static let controlList = reader()

  private static func reader() -> ToolRunner {
    ToolRunner(
      URL(fileURLWithPath: "/bin/launchctl"), arguments: ["list"])
  }

  private let root: String
  private let home: String
  private let user: String
  private let tool: ToolRunner
  private let systemJobs: @Sendable () -> LaunchState.Domain?
  private let inventoryJobs: @Sendable () -> LaunchState.Domain?
  /// What the folders held the last time, by their paths.
  private let known = Mutex<[String: Contents]>([:])

  /// - Parameters:
  ///   - root: The disk all folders but the home folder are looked for on.
  ///   - tool: Prints what launchd runs for whoever is logged in.
  public convenience init(
    root: URL = URL(fileURLWithPath: "/"),
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    tool: ToolRunner = LaunchdItems.list
  ) {
    self.init(
      root: root, home: home, user: NSUserName(), tool: tool, systemJobs: SystemJobs.domain,
      inventoryJobs: { SystemJobs.domain(includeWaiting: true) })
  }

  /// - Parameters:
  ///   - user: The account name of whoever has this home folder.
  ///   - systemJobs: Tells what launchd runs for the whole Mac, without what describes it.
  init(
    root: URL, home: URL, user: String, tool: ToolRunner,
    systemJobs: @escaping @Sendable () -> LaunchState.Domain?,
    inventoryJobs: (@Sendable () -> LaunchState.Domain?)? = nil
  ) {
    self.root = root.path == "/" ? "" : root.path
    self.home = home.path
    self.user = user
    self.tool = tool
    self.systemJobs = systemJobs
    self.inventoryJobs = inventoryJobs ?? systemJobs
  }

  public func inventory(registrationsOnly: Bool = false) -> LaunchInventory {
    current(registrationsOnly: registrationsOnly, serviceFiles: nil)
  }

  /// Off the sampler path. Read files once per request without resolving any program paths.
  func services(_ files: ServiceFiles) -> LaunchInventory {
    current(registrationsOnly: false, serviceFiles: files)
  }

  private func current(registrationsOnly: Bool, serviceFiles: ServiceFiles?) -> LaunchInventory {
    let readAt = Date.now
    return inventory(
      readAt: readAt, listing: tool.output(), registrationsOnly: registrationsOnly,
      serviceFiles: serviceFiles
    ) {
      let table = KernelProcessTable.read()
      guard !table.isEmpty else { return nil }
      return table.compactMap { $0.isZombie ? nil : $0.key }
    }
  }

  func inventory(
    readAt: Date, listing: String?, processes: [ProcessRecord.Key]?,
    registrationsOnly: Bool = false,
    serviceFiles: ServiceFiles? = nil
  ) -> LaunchInventory {
    inventory(
      readAt: readAt, listing: listing, registrationsOnly: registrationsOnly,
      serviceFiles: serviceFiles
    ) {
      processes
    }
  }

  private func inventory(
    readAt: Date, listing: String?, registrationsOnly: Bool, serviceFiles: ServiceFiles?,
    keys: () -> [ProcessRecord.Key]?
  ) -> LaunchInventory {
    let person = listing.flatMap(LaunchctlOutput.parse).map {
      LaunchState.Domain(labelByPID: $0.labelByPID, lastExit: $0.lastExit)
    }
    let system = inventoryJobs()
    // Read after both listings so a PID reused since either cannot supply a start.
    let processes = keys()
    if registrationsOnly {
      return LaunchInventory(
        readAt: readAt, person: person, system: system, files: nil, keys: processes,
        incompleteFiles: false)
    }
    var incomplete = false
    var items: [LaunchItem] = []
    let folders = places(serviceFiles: serviceFiles, onFailure: { incomplete = true })
    for folder in folders {
      let names = Self.names(
        in: folder.path, endingWith: ".plist", serviceFiles: serviceFiles,
        onFailure: { incomplete = true })
      for name in names {
        let path = folder.path + "/" + name
        if let serviceFiles {
          guard let (info, data) = serviceFiles.read(path),
            let item = Self.serviceItem(data, stamp: FileStamp(info), path: path, folder: folder)
          else {
            incomplete = true
            continue
          }
          items.append(item)
          continue
        }
        guard let data = FileManager.default.contents(atPath: path),
          let fields = try? PropertyListDecoder().decode(StartupPropertyList.self, from: data),
          !fields.label.isEmpty
        else {
          incomplete = true
          continue
        }
        items.append(
          LaunchItem(
            label: fields.label, file: path, program: nil, restart: fields.restart,
            everySeconds: fields.everySeconds, hasSchedule: fields.hasSchedule,
            triggers: fields.triggers, isApple: folder.isApple, isSystemWide: folder.isSystemWide,
            runsWithoutDesktop: fields.runsWithoutDesktop))
      }
    }
    return LaunchInventory(
      readAt: readAt, person: person, system: system, files: items, keys: processes,
      incompleteFiles: incomplete)
  }

  private static func serviceItem(_ data: Data, stamp: FileStamp, path: String, folder: Place)
    -> LaunchItem?
  {
    guard
      let fields = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any], let label = fields["Label"] as? String, !label.isEmpty
    else { return nil }
    let program: String?
    if fields["Program"] != nil {
      program = fields["Program"] as? String
    } else if let relative = fields["BundleProgram"] as? String {
      program = folder.application.map { $0 + "/" + relative }
    } else {
      program = (fields["ProgramArguments"] as? [String])?.first
    }
    let seconds = fields["StartInterval"] as? Int ?? 0
    return LaunchItem(
      label: label, file: path,
      program: program.flatMap { $0.hasPrefix("/") && !$0.utf8.contains(0) ? $0 : nil },
      restart: restart(fields), everySeconds: seconds > 0 ? seconds : nil,
      hasSchedule: hasSchedule(fields["StartCalendarInterval"]),
      triggers: Set(LaunchItem.Trigger.allCases.filter { isSet(fields[$0.rawValue]) }),
      isApple: folder.isApple, isSystemWide: folder.isSystemWide,
      runsWithoutDesktop: runsWithoutDesktop(fields["LimitLoadToSessionType"]), stamp: stamp)
  }

  /// This takes milliseconds, unless launchd does not answer. Then it takes until the tool runs
  /// out of time.
  public func state() -> LaunchState? {
    // Before the question, because a process that starts later may not be in the answer.
    let readAt = Date.now
    guard let listing = tool.output().flatMap(LaunchctlOutput.parse) else { return nil }
    let system = systemJobs()
    let files = files()
    let current = files.map { Self.followingLinks($0.item) }
    func items(_ isWanted: (LaunchItem) -> Bool) -> [String: LaunchItem] {
      Dictionary(current.filter(isWanted).map { ($0.label, $0) }, uniquingKeysWith: { $1 })
    }
    return LaunchState(
      readAt: readAt,
      person: LaunchState.Domain(
        labelByPID: listing.labelByPID, lastExit: listing.lastExit,
        items: items { !$0.isSystemWide }),
      system: system.map {
        LaunchState.Domain(
          labelByPID: $0.labelByPID, lastExit: $0.lastExit, items: items(\.isSystemWide))
      },
      hasDaemonOfPerson: files.contains { $0.item.isSystemWide && $0.isOfPerson },
      programs: Self.programs(of: current))
  }

  /// What the items run that a person or an application has installed. A program is replaced
  /// without any change to the item, so this is looked up every time.
  private static func programs(of items: [LaunchItem]) -> [String: FileStamp] {
    var programs: [String: FileStamp] = [:]
    for item in items where !item.isApple {
      for path in item.programs { programs[path] = FileStamp(path: path) }
    }
    return programs
  }

  /// The item with what it knows about links as they are now. They change without the item as well.
  private static func followingLinks(_ item: LaunchItem) -> LaunchItem {
    guard !item.isApple else { return item }
    var item = item
    for path in item.programs {
      if let place = place(of: path), place != path { item.links[path] = place }
    }
    return item
  }

  /// Where a file lies, without any link in the path. Nil when it is not there.
  private static func place(of path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    let place = String(cString: resolved)
    // Everything a person installs has a second name that is no link.
    let volume = "/System/Volumes/Data"
    return place.hasPrefix(volume + "/") ? String(place.dropFirst(volume.count)) : place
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

  /// What a property list says.
  private struct File {
    let item: LaunchItem
    /// Whether it is to run under the account of the person.
    let isOfPerson: Bool
  }

  /// What was in a folder, and what tells whether it still is.
  private struct Contents {
    let stamp: FileStamp
    let names: [String]
    var files: [String: (stamp: FileStamp, file: File?)] = [:]
  }

  /// When two items of one domain have the same label, the one from the later folder counts. What
  /// macOS came with comes before the rest, because nobody may hide behind its labels.
  private func places(serviceFiles: ServiceFiles? = nil, onFailure: () -> Void = {}) -> [Place] {
    let applications = Self.names(
      in: root + "/Applications", endingWith: ".app", serviceFiles: serviceFiles,
      onFailure: onFailure
    ).map {
      root + "/Applications/" + $0
    }
    return [
      Place(path: root + "/System/Library/LaunchDaemons", isApple: true, isSystemWide: true),
      Place(
        path: root + "/Library/Apple/System/Library/LaunchDaemons", isApple: true,
        isSystemWide: true),
      Place(path: root + "/System/Library/LaunchAgents", isApple: true),
      Place(path: root + "/Library/Apple/System/Library/LaunchAgents", isApple: true),
    ]
      + applications.flatMap {
        [
          Place(
            path: $0 + "/Contents/Library/LaunchDaemons", isSystemWide: true, application: $0),
          Place(path: $0 + "/Contents/Library/LaunchAgents", application: $0),
        ]
      }
      + [
        Place(path: root + "/Library/LaunchDaemons", isSystemWide: true),
        Place(path: root + "/Library/LaunchAgents"),
        Place(path: home + "/Library/LaunchAgents"),
      ]
  }

  private static func names(
    in folder: String, endingWith ending: String, serviceFiles: ServiceFiles? = nil,
    onFailure: () -> Void = {}
  ) -> [String] {
    if let serviceFiles {
      guard let entries = serviceFiles.names(folder) else {
        onFailure()
        return []
      }
      return entries.filter { $0.hasSuffix(ending) }.sorted()
    }
    do {
      let names = try FileManager.default.contentsOfDirectory(atPath: folder)
      return names.filter { $0.hasSuffix(ending) }.sorted()
    } catch CocoaError.fileReadNoSuchFile {
      return []
    } catch {
      onFailure()
      return []
    }
  }

  /// Every file that describes an item. There are about a thousand and hardly any ever changes,
  /// so a file is read again only when it or its folder has changed.
  private func files() -> [File] {
    known.withLock { known in
      var files: [File] = []
      var found: [String: Contents] = [:]
      for place in places() {
        guard let stamp = FileStamp(path: place.path) else { continue }
        var contents =
          known[place.path].flatMap { $0.stamp == stamp ? $0 : nil }
          ?? Contents(stamp: stamp, names: Self.names(in: place.path, endingWith: ".plist"))
        for name in contents.names {
          let path = place.path + "/" + name
          guard let stamp = FileStamp(path: path) else { continue }
          if contents.files[name]?.stamp != stamp {
            contents.files[name] = (stamp, file(at: path, stamp, in: place))
          }
          if let file = contents.files[name]?.file { files.append(file) }
        }
        found[place.path] = contents
      }
      known = found
      return files
    }
  }

  // MARK: A property list

  /// The item a property list describes. The arguments in it can hold anything, passwords
  /// included, so they are looked at here and go nowhere.
  private func file(at path: String, _ stamp: FileStamp, in place: Place) -> File? {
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
    // macOS does not tell the names of accounts apart by their case.
    let owner = (fields["UserName"] as? String)?.lowercased()
    let isOfPerson = owner == user.lowercased()
    let command = LaunchCommand(
      [program].compactMap(\.self) + arguments.dropFirst(),
      in: fields["WorkingDirectory"] as? String,
      // Only what runs for the whole Mac can run for somebody else.
      home: isOfPerson || !place.isSystemWide ? home : Self.home(ofAccount: owner))
    let seconds = fields["StartInterval"] as? Int ?? 0
    let item = LaunchItem(
      label: label,
      file: path,
      program: program.flatMap { $0.hasPrefix("/") ? $0 : nil },
      script: command.script,
      // Nobody asks what else a part of macOS runs, and there are about a thousand of them.
      otherPrograms: place.isApple ? [] : command.otherPrograms,
      restart: Self.restart(fields),
      everySeconds: seconds > 0 ? seconds : nil,
      hasSchedule: Self.hasSchedule(fields["StartCalendarInterval"]),
      triggers: Set(LaunchItem.Trigger.allCases.filter { Self.isSet(fields[$0.rawValue]) }),
      isApple: place.isApple,
      isSystemWide: place.isSystemWide,
      runsWithoutDesktop: Self.runsWithoutDesktop(fields["LimitLoadToSessionType"]),
      fetchesOrDecodes: command.fetchesOrDecodes,
      stamp: stamp,
      changedAt: place.isApple ? nil : Self.changedAt(path))
    return File(item: item, isOfPerson: isOfPerson)
  }

  /// The home folder a daemon runs with. Nil when nobody here knows it.
  private static func home(ofAccount owner: String?) -> String? {
    owner == nil || owner == "root" ? "/var/root" : nil
  }

  /// When a file came to where it is, or when something about it was changed there for the last
  /// time. The other times of a file come with it when it is copied or unpacked.
  private static func changedAt(_ path: String) -> Date? {
    let values = try? URL(fileURLWithPath: path).resourceValues(
      forKeys: [.attributeModificationDateKey])
    return values?.attributeModificationDate
  }

  static func restart(_ fields: [String: Any]) -> LaunchItem.Restart {
    if let conditions = fields["KeepAlive"] as? [String: Any] {
      // Any one that holds is enough, so the one that holds most often is what counts.
      if conditions["SuccessfulExit"] as? Bool == false { return .unlessCleanExit }
      return conditions["Crashed"] as? Bool == true ? .afterCrash : .onCondition
    }
    // `OnDemand` is how the opposite was written before there was `KeepAlive`.
    let isKept = fields["KeepAlive"] as? Bool ?? (fields["OnDemand"] as? Bool).map { !$0 }
    return isKept == true ? .always : .never
  }

  /// Whether a key says yes or has something in it. What that is does not matter here.
  private static func isSet(_ value: Any?) -> Bool {
    switch value {
    case let answer as Bool: answer
    case let list as [Any]: !list.isEmpty
    case let fields as [String: Any]: !fields.isEmpty
    default: false
    }
  }

  /// One kind of login it is for, or a list of them. An item that names none needs a desktop.
  private static func runsWithoutDesktop(_ logins: Any?) -> Bool {
    (logins as? [String] ?? [logins as? String].compactMap(\.self)).contains("Background")
  }

  /// One time it starts at, or a list of them.
  private static func hasSchedule(_ times: Any?) -> Bool {
    times is [String: Any] || (times as? [Any])?.isEmpty == false
  }
}
