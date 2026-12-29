import AAMCore
import Foundation

/// What the app remembers from one look to the next to tell what is odd.
struct OddityMemory {
  var history = OddityHistory()
  var failures = FailureWatch()
  /// Nobody waits for it while no window is open.
  var signaturesAreDue = Recurrence(every: .seconds(3600))
  /// The background items that were gone when it was time to forget some the last time.
  var missing: Set<LaunchItem.ID> = []
  /// What the background items with a name of Apple run, as far as nobody had read it at the latest
  /// look. It takes that to tell whether Apple has made them.
  var unread: [String] = []
}

/// How the app finds what a person may want to look at. Nothing here changes any of it.
extension Sampler {
  /// What a look has to find out so that odd programs are known without a window as well. Once an
  /// hour that is who signed them, until every file was read.
  func oddityDetail(at awake: Duration) -> SampleDetail {
    oddities.signaturesAreDue.now(at: awake) || !builder.unread.isEmpty ? .signatures : []
  }

  /// - Parameter index: What attribution knows about the Sessions so far.
  func findOddities(in reading: Reading, index: AttributionIndex) -> [Oddity] {
    // When it cannot be read, what a person has said before still holds.
    if let dismissed = try? store?.dismissed() { oddities.history.dismissed = dismissed }
    oddities.unread = []
    return builder.oddities(
      in: reading, launch: launch, index: index, history: oddities.history,
      signature: builder.signature,
      signatureOfFile: { path in
        let known = builder.signature(ofFile: path)
        if known == nil { oddities.unread.append(path) }
        return known
      })
  }

  /// Takes in what launchd has just said.
  func follow(_ launch: LaunchState) {
    oddities.history.failing = oddities.failures.failing(in: launch)
    try? store?.note(launch)
    // When it cannot be read, nobody can tell a new item from one that has always been there.
    oddities.history.appeared = (try? store?.appeared()) ?? [:]
  }

  /// Forgets the background items that are gone. An update takes one away for a moment, so it has
  /// to be gone twice in a row.
  func forgetItems() {
    // Without an answer about the whole Mac every daemon would seem to be gone.
    guard let store, let launch, let system = launch.system, let noted = try? store.notedItems()
    else { return }
    let gone = noted.subtracting((launch.person.added + system.added).map(\.id))
    try? store.forget(gone.intersection(oddities.missing))
    oddities.missing = gone
  }
}
