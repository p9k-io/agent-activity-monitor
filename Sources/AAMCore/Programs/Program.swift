/// A program as a person knows it.
public struct Program: Sendable, Hashable {
  /// `vite`, `Docker Desktop`, `Spotlight`. It may come from a command line, as the name of a
  /// script does, so it is shown and never stored.
  public let name: String
  /// Which part of the program this process is: `page`, `helper`, `index storage`.
  public let part: String?
  /// The name that may be stored. It never comes from a command line alone: a script nobody knows
  /// is recorded as its interpreter.
  public let recordedName: String

  public init(name: String, part: String? = nil, recordedName: String) {
    self.name = name
    self.part = part
    self.recordedName = recordedName
  }
}

/// What is known about a program, in words a person understands.
public struct ProgramNote: Sendable, Equatable {
  /// How a program comes back after it was ended.
  public enum Return: Sendable {
    /// In a moment and by itself, so ending it is a pause and not a cure.
    case byItself
    /// With the next command that needs it.
    case withNextUse
  }

  /// What the program does for the person, as one sentence.
  public let summary: String
  /// When it is normal that the program works hard. Continues "Busy when".
  public var busyWhen: String?
  /// What is gone when the program ends, as a sentence.
  public var lost: String?
  /// What starts the program again, as a clause that fits after a comma: "the next build starts
  /// it again". It is there whenever `comesBack` is.
  public var startsAgain: String?
  /// A command that ends the program properly. Left out when the right one depends on where or
  /// how the program was started.
  public var stopCommand: String?
  public var comesBack: Return?

  public init(
    _ summary: String, busyWhen: String? = nil, lost: String? = nil, startsAgain: String? = nil,
    stopCommand: String? = nil, comesBack: Return? = nil
  ) {
    self.summary = summary
    self.busyWhen = busyWhen
    self.lost = lost
    self.startsAgain = startsAgain
    self.stopCommand = stopCommand
    self.comesBack = comesBack
  }
}
