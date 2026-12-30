/// What the path and the command line of a process tell about it. None of that changes while the
/// process runs its program, so it is worked out once, however often somebody asks.
final class ProgramFacts: Sendable {
  let program: Program
  let note: ProgramNote?
  let kind: ProcessKind
  let watchOnly: Bool
  /// Whether it is called like a database without being one the app knows.
  let soundsLikeDatabase: Bool
  /// The path of the application the file is part of.
  let application: String?
  /// The interpreter or package runner it runs in, by its family.
  let interpreter: String?
  /// The path of the script it was asked to run, when the command line gives one.
  let script: String?
  let resolution: CommandShape.Resolution
  /// Whether macOS has the program for itself.
  let isForMacOS: Bool

  private let origin: ProcessRecord.Origin

  init(
    _ process: ProcessRecord, program: Program, note: ProgramNote?, kind: ProcessKind,
    watchOnly: Bool, soundsLikeDatabase: Bool, application: String?, interpreter: String?,
    script: String?,
    resolution: CommandShape.Resolution, isForMacOS: Bool
  ) {
    self.program = program
    self.note = note
    self.kind = kind
    self.watchOnly = watchOnly
    self.soundsLikeDatabase = soundsLikeDatabase
    self.application = application
    self.interpreter = interpreter
    self.script = script
    self.resolution = resolution
    self.isForMacOS = isForMacOS
    origin = process.origin
  }

  /// Whether they are still those of this process. It can replace its program and stay the same
  /// process.
  func fits(_ process: ProcessRecord) -> Bool {
    origin == process.origin
  }
}
