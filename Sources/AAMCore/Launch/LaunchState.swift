import Foundation

/// Something launchd starts and keeps an eye on in the background, for whoever is logged in or for
/// the whole Mac.
public struct LaunchItem: Sendable, Equatable, Identifiable {
  /// When launchd starts an item again after it has ended.
  public enum Restart: String, Sendable {
    case always
    /// Unless it ended by itself and without an error.
    case unlessCleanExit
    case afterCrash
    /// As long as something else holds, for example that a file exists.
    case onCondition
    case never
  }

  /// What launchd waits for to start an item, by the key in the property list that says so.
  public enum Trigger: String, Sendable, CaseIterable {
    /// Somebody logs in or, for what runs for the whole Mac, the Mac starts.
    case load = "RunAtLoad"
    case changedFile = "WatchPaths"
    case filledFolder = "QueueDirectories"
    case mountedDisk = "StartOnMount"
    case connection = "Sockets"
    /// Another program asks for a service that the item offers.
    case request = "MachServices"
    /// Something in macOS happens that is described in the file.
    case event = "LaunchEvents"
  }

  /// What launchd calls it. It comes from the file and not from the name of the file, which may be
  /// another one.
  public let label: String
  /// The path of the property list that describes it.
  public let file: String
  /// The path of the program. Nil when the file gives only a name.
  public let program: String?
  /// The path of the script the program runs, when it is an interpreter.
  public let script: String?
  /// The paths of what else its command line runs, as `LaunchCommand` finds them.
  public let otherPrograms: [String]
  /// Where such a file really lies, by the path the item has for it, when that is another one, as
  /// behind a link. A link can be made to lead somewhere else without any change to the item.
  public package(set) var links: [String: String]
  public let restart: Restart
  /// The time from one start to the next.
  public let everySeconds: Int?
  /// Whether it starts at certain times.
  public let hasSchedule: Bool
  /// What starts it besides a clock and the end of its last run.
  public let triggers: Set<Trigger>
  /// Whether macOS came with it.
  public let isApple: Bool
  /// Whether it runs for the whole Mac, whoever is logged in.
  public let isSystemWide: Bool
  /// Whether it also runs for somebody who is logged in without a desktop, for example over SSH.
  public let runsWithoutDesktop: Bool
  /// Whether its command line fetches something from the internet or unpacks something.
  public let fetchesOrDecodes: Bool
  /// The property list as it was when it was read.
  public let stamp: FileStamp?
  /// When the property list was put where it is, or changed there for the last time.
  public let changedAt: Date?

  /// The same label can stand for something else in another folder.
  public var id: String { file }
  /// Whether an application brought it along. It is up to the person then to switch it on.
  var isInApplication: Bool { SystemPlaces.application(around: file) != nil }
  /// Whether it starts, does its work and ends again, over and over.
  var isScheduled: Bool { everySeconds != nil || hasSchedule }
  /// The path of every file it runs, its own program first.
  package var programs: [String] { [program, script].compactMap(\.self) + otherPrograms }
  /// Where each of them really lies.
  package var places: [String] { programs.map { links[$0] ?? $0 } }

  public init(
    label: String, file: String, program: String?, script: String? = nil,
    otherPrograms: [String] = [], links: [String: String] = [:], restart: Restart = .never,
    everySeconds: Int? = nil, hasSchedule: Bool = false, triggers: Set<Trigger> = [],
    isApple: Bool = false, isSystemWide: Bool = false, runsWithoutDesktop: Bool = false,
    fetchesOrDecodes: Bool = false, stamp: FileStamp? = nil, changedAt: Date? = nil
  ) {
    self.label = label
    self.file = file
    self.program = program
    self.script = script
    self.otherPrograms = otherPrograms
    self.links = links
    self.restart = restart
    self.everySeconds = everySeconds
    self.hasSchedule = hasSchedule
    self.triggers = triggers
    self.isApple = isApple
    self.isSystemWide = isSystemWide
    self.runsWithoutDesktop = runsWithoutDesktop
    self.fetchesOrDecodes = fetchesOrDecodes
    self.stamp = stamp
    self.changedAt = changedAt
  }

  /// The command that ends the item and keeps it from starting again. A person copies it into a
  /// terminal, so there is none for a label that could mean something else there. Nor is there one
  /// for a part of macOS: that is nothing to switch off.
  public var stopCommand: String? {
    // `launchctl` ends the label at a slash. Without a label, the command would end everything that
    // runs for the person.
    guard !isApple, !label.isEmpty, !label.utf8.contains(UInt8(ascii: "/")),
      let quoted = ShellText.quoted(label)
    else { return nil }
    let rights = isSystemWide ? "sudo " : ""
    let domain = isSystemWide ? "system" : "gui/$(id -u)"
    // Nobody can tell in which of the two places launchd runs such an item, and where it is not, the
    // command only says so. What is switched off is one list for both.
    let domains = runsWithoutDesktop && !isSystemWide ? [domain, "user/$(id -u)"] : [domain]
    return domains.map { "\(rights)launchctl bootout \($0)/\(quoted); " }.joined()
      + "\(rights)launchctl disable \(domain)/\(quoted)"
  }
}

/// What launchd ran in the background at one moment.
public struct LaunchState: Sendable, Equatable {
  /// What it runs for one of those it works for: for the person, or for the whole Mac. The same
  /// label can stand for something else in the other one.
  public struct Domain: Sendable, Equatable {
    /// The label of each process it started and keeps an eye on. Applications a person opened are
    /// started by launchd as well. They are no items, and are left out.
    public let labelByPID: [Int32: String]
    /// How each item ended the last time, by its label: with this code, or by the signal with this
    /// number when it is below zero.
    public let lastExit: [String: Int32]
    /// Every item there is a readable file for, by its label, whether it runs or not.
    public let items: [String: LaunchItem]
    /// Only requested by Startup. Some jobs have neither a PID nor an exit status.
    package var waitingLabels: Set<String> = []

    public init(
      labelByPID: [Int32: String] = [:], lastExit: [String: Int32] = [:],
      items: [String: LaunchItem] = [:]
    ) {
      self.labelByPID = labelByPID
      self.lastExit = lastExit
      self.items = items
    }

    /// The items that somebody has added to those of macOS.
    public var added: [LaunchItem] { items.values.filter { !$0.isApple && isInUse($0) } }

    /// Whether launchd has loaded an item. One it has not loaded never starts.
    func hasLoaded(_ item: LaunchItem) -> Bool {
      lastExit[item.label] != nil || labelByPID.values.contains(item.label)
    }

    /// Whether an item is more than a file.
    func isInUse(_ item: LaunchItem) -> Bool { !item.isInApplication || hasLoaded(item) }
  }

  /// When launchd was asked. What it started later is not in the answer.
  public let readAt: Date
  /// What it runs for the person who is logged in.
  public let person: Domain
  /// What it runs for the whole Mac, whoever is logged in, and under whatever account. Nil when it
  /// did not say so.
  public let system: Domain?
  /// Whether there is a file that has it run something for the whole Mac under the account of the
  /// person.
  public let hasDaemonOfPerson: Bool
  /// What the items run that did not come with macOS, by path, as far as it is there.
  public let programs: [String: FileStamp]

  public init(
    readAt: Date, person: Domain = Domain(), system: Domain? = Domain(),
    hasDaemonOfPerson: Bool = false, programs: [String: FileStamp] = [:]
  ) {
    self.readAt = readAt
    self.person = person
    self.system = system
    self.hasDaemonOfPerson = hasDaemonOfPerson
    self.programs = programs
  }

  /// The label launchd runs a process under. Nil for one that started after launchd was asked,
  /// because its number may have been that of another process then.
  public func label(of process: ProcessRecord) -> String? { job(process)?.label }

  /// The item launchd runs a process for. Nil as well when there is no file that describes it.
  public func item(of process: ProcessRecord) -> LaunchItem? { job(process)?.item }

  /// The item with this identity, whichever domain it is in.
  public func item(withID id: LaunchItem.ID) -> LaunchItem? {
    domains.lazy.compactMap { domain in domain.items.values.first { $0.id == id } }.first
  }

  /// Those launchd has told something about.
  var domains: [Domain] { [person, system].compactMap(\.self) }

  /// What launchd runs a process as.
  func job(_ process: ProcessRecord) -> (label: String, item: LaunchItem?)? {
    guard process.startedAt <= readAt else { return nil }
    for domain in domains {
      if let label = domain.labelByPID[process.pid] { return (label, domain.items[label]) }
    }
    return nil
  }
}
