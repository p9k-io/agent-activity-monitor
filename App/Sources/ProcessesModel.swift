import AAMCore
import Observation

/// What a person has chosen in the section Processes.
///
/// It lives as long as the app, so that another section can point to a process, and whoever comes
/// back to this one finds it as they left it.
@Observable
final class ProcessesModel {
  var selection: ProcessRecord.Key?
  /// A name, a Project, a process identifier, or a port as `:3000`.
  var search = ""
}
