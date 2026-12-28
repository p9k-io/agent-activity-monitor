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

  /// What launchd calls it. It comes from the file and not from the name of the file, which may be
  /// another one.
  public let label: String
  /// The path of the property list that describes it.
  public let file: String
  /// The path of the program. Nil when the file gives only a name.
  public let program: String?
  /// The path of the script the program runs, when it is an interpreter.
  public let script: String?
  public let restart: Restart
  /// The time from one start to the next.
  public let everySeconds: Int?
  /// Whether it starts at certain times.
  public let hasSchedule: Bool
  /// Whether macOS came with it.
  public let isApple: Bool
  /// Whether it runs for the whole Mac, whoever is logged in.
  public let isSystemWide: Bool
  /// Whether it runs for the whole Mac and still under the account of the person who asks. Which
  /// process that is `launchctl` tells nobody but the administrator.
  public let isPersonal: Bool
  /// Whether its command line fetches something from the internet or unpacks something.
  public let fetchesOrDecodes: Bool

  public var id: String { label }
  /// Whether it starts, does its work and ends again, over and over.
  var isScheduled: Bool { everySeconds != nil || hasSchedule }

  public init(
    label: String, file: String, program: String?, script: String? = nil,
    restart: Restart = .never, everySeconds: Int? = nil, hasSchedule: Bool = false,
    isApple: Bool = false, isSystemWide: Bool = false, isPersonal: Bool = false,
    fetchesOrDecodes: Bool = false
  ) {
    self.label = label
    self.file = file
    self.program = program
    self.script = script
    self.restart = restart
    self.everySeconds = everySeconds
    self.hasSchedule = hasSchedule
    self.isApple = isApple
    self.isSystemWide = isSystemWide
    self.isPersonal = isPersonal
    self.fetchesOrDecodes = fetchesOrDecodes
  }

  /// Whether launchd has started a process for it, as far as the command line tells.
  func hasStarted(_ process: ProcessRecord) -> Bool {
    guard process.parentPID == 1 else { return false }
    let running = CommandShape(process).reading.script?.path
    if let script { return running == script }
    // launchd passes the name of the program on as it is written in the file. That may be a link,
    // and a script goes on as its interpreter.
    return program.map {
      [process.executablePath, process.arguments.first, running].contains($0)
    } ?? false
  }

  /// The command that ends the item and keeps it from starting again. A person copies it into a
  /// terminal, so there is none for a label that does not show there what it is. Nor is there one
  /// for a part of macOS: that is nothing to switch off.
  public var stopCommand: String? {
    guard !isApple, let quoted = ShellText.quoted(label) else { return nil }
    let rights = isSystemWide ? "sudo " : ""
    let domain = isSystemWide ? "system" : "gui/$(id -u)"
    return "\(rights)launchctl bootout \(domain)/\(quoted); "
      + "\(rights)launchctl disable \(domain)/\(quoted)"
  }
}

/// What launchd ran in the background at one moment, for the person who is logged in.
public struct LaunchState: Sendable, Equatable {
  /// When launchd was asked. What it started later is not in the answer.
  public let readAt: Date
  /// The label of each process it started and keeps an eye on. Applications a person opened are
  /// started by launchd as well. They are no items, and are left out.
  public let labelByPID: [Int32: String]
  /// How each item ended the last time, by its label: with this code, or by the signal with this
  /// number when it is below zero.
  public let lastExit: [String: Int32]
  /// Every item there is a readable file for, by its label, whether it runs or not.
  public let items: [String: LaunchItem]
  /// Those that may run without `launchctl` saying so.
  let personal: [LaunchItem]

  public init(
    readAt: Date, labelByPID: [Int32: String] = [:], lastExit: [String: Int32] = [:],
    items: [String: LaunchItem] = [:]
  ) {
    self.readAt = readAt
    self.labelByPID = labelByPID
    self.lastExit = lastExit
    self.items = items
    personal = items.values.filter(\.isPersonal).sorted { $0.label < $1.label }
  }

  /// The label launchd runs a process under. Nil for one that started after launchd was asked,
  /// because its number may have been that of another process then.
  public func label(of process: ProcessRecord) -> String? {
    guard process.startedAt <= readAt else { return nil }
    return labelByPID[process.pid] ?? personal.first { $0.hasStarted(process) }?.label
  }

  /// The item launchd runs a process for. Nil as well when there is no file that describes it.
  public func item(of process: ProcessRecord) -> LaunchItem? {
    label(of: process).flatMap { items[$0] }
  }
}
