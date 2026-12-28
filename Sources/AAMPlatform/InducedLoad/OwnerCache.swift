import AAMCore
import Synchronization

/// Remembers, for helper processes, whom each one works for. Finding that out means listing a
/// helper's files, and a helper does not change hands.
final class OwnerCache<Owner: Sendable>: Sendable {
  private let owners = Mutex<[ProcessRecord.Key: Owner?]>([:])

  /// The owner of each helper, looked up with `find` only for helpers not seen before.
  /// Helpers that are gone are forgotten.
  ///
  /// - Parameter isFinal: Whether it stays that way when no owner is found. A helper that has only
  ///   just started may not have opened its files yet, and is asked again at the next look.
  func owners(
    of helpers: [ProcessRecord], find: (ProcessRecord) -> Owner?,
    isFinal: (ProcessRecord) -> Bool = { _ in true }
  ) -> [ProcessRecord.Key: Owner?] {
    var result: [ProcessRecord.Key: Owner?] = [:]
    var open: Set<ProcessRecord.Key> = []
    for helper in helpers {
      if let known = owners.withLock({ $0[helper.key] }) {
        result[helper.key] = known
      } else {
        let owner = find(helper)
        if owner == nil, !isFinal(helper) { open.insert(helper.key) }
        result[helper.key] = .some(owner)
      }
    }
    owners.withLock { $0 = result.filter { !open.contains($0.key) } }
    return result
  }
}

extension OpenFileListing {
  /// The first file a process holds open or has mapped that `matches`. Open files are few and
  /// cheap to list; mapped files are many, so they come second.
  func firstFile(of pid: Int32, where matches: (String) -> Bool) -> String? {
    openFiles(of: pid).first(where: matches) ?? firstMappedFile(of: pid, where: matches)
  }
}
