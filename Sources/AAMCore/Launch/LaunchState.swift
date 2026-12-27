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
  /// Whether its command line fetches something from the internet or unpacks something.
  public let fetchesOrDecodes: Bool

  public var id: String { label }

  public init(
    label: String, file: String, program: String?, script: String? = nil,
    restart: Restart = .never, everySeconds: Int? = nil, hasSchedule: Bool = false,
    isApple: Bool = false, isSystemWide: Bool = false, fetchesOrDecodes: Bool = false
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
    self.fetchesOrDecodes = fetchesOrDecodes
  }

  /// The command that ends the item and keeps it from starting again. A person copies it into a
  /// terminal, so there is none for a label that does not show there what it is. Nor is there one
  /// for a part of macOS: that is nothing to switch off.
  public var stopCommand: String? {
    guard !isApple, label.unicodeScalars.allSatisfy(Self.isShown) else { return nil }
    let rights = isSystemWide ? "sudo " : ""
    let domain = isSystemWide ? "system" : "gui/$(id -u)"
    // A shell takes everything between two of these as it is, except for the mark itself.
    let quoted = "'" + label.replacing("'", with: #"'\''"#) + "'"
    return "\(rights)launchctl bootout \(domain)/\(quoted); "
      + "\(rights)launchctl disable \(domain)/\(quoted)"
  }

  /// Whether a character stands for itself, and neither ends the line nor hides or turns around
  /// what is next to it.
  private static func isShown(_ character: Unicode.Scalar) -> Bool {
    switch character.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: false
    default: true
    }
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

  public init(
    readAt: Date, labelByPID: [Int32: String] = [:], lastExit: [String: Int32] = [:],
    items: [String: LaunchItem] = [:]
  ) {
    self.readAt = readAt
    self.labelByPID = labelByPID
    self.lastExit = lastExit
    self.items = items
  }

  /// The label launchd runs a process under. Nil for one that started after launchd was asked,
  /// because its number may have been that of another process then.
  public func label(of process: ProcessRecord) -> String? {
    process.startedAt <= readAt ? labelByPID[process.pid] : nil
  }

  /// The item launchd runs a process for. Nil as well when there is no file that describes it.
  public func item(of process: ProcessRecord) -> LaunchItem? {
    label(of: process).flatMap { items[$0] }
  }
}
