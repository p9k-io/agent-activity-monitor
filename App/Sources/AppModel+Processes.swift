import AAMCore
import AAMPlatform

// What the section Processes needs of the model.

extension AppModel {
  /// What the section goes by. Nil until a look has told about each process.
  var processesLook: ProcessesModel.Look? {
    guard let shown, !shown.sample.profiles.isEmpty else { return nil }
    return ProcessesModel.Look(
      sample: shown.sample, proposer: shown.proposer, cannotRemember: cannotRemember)
  }

  /// Where the terminal is that the Session of a process lives in, when its Host could be told.
  func place(of process: ProcessProfile) -> HostPlace? {
    guard case .session(let session, _, _) = process.belonging else { return nil }
    return place(of: session)
  }

  /// What a person can do about a process right now. Nil for what has to stay.
  func choices(for process: ProcessProfile) -> ProcessChoices? {
    proposer?.choices(for: process, cannotRemember: cannotRemember)
  }
}
