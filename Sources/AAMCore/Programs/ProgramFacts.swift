/// What the path and the command line of a process tell about it. None of that changes while the
/// process runs its program, so it is worked out once, however often somebody asks.
final class ProgramFacts: Sendable {
  let program: Program
  let note: ProgramNote?
  let kind: ProcessKind
  /// The path of the application the file is part of.
  let application: String?
  /// The interpreter or package runner it runs in, by its family.
  let interpreter: String?
  /// The path of the script it was asked to run, when the command line gives one.
  let script: String?
  /// Whether macOS has the program for itself.
  let isForMacOS: Bool

  private let path: String
  private let arguments: [String]
  private let workingDirectory: String?

  init(
    _ process: ProcessRecord, program: Program, note: ProgramNote?, kind: ProcessKind,
    application: String?, interpreter: String?, script: String?, isForMacOS: Bool
  ) {
    self.program = program
    self.note = note
    self.kind = kind
    self.application = application
    self.interpreter = interpreter
    self.script = script
    self.isForMacOS = isForMacOS
    path = process.executablePath
    arguments = process.arguments
    workingDirectory = process.workingDirectory
  }

  /// Whether they are still those of this process. It can replace its program and stay the same
  /// process.
  func fits(_ process: ProcessRecord) -> Bool {
    path == process.executablePath && arguments == process.arguments
      && workingDirectory == process.workingDirectory
  }
}
