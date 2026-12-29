extension CleanupProposal {
  /// What a person agreed to by saying yes to `shown`, as it is now.
  ///
  /// The proposal is made again when they do, because the dialog may have been open for an hour.
  /// What has ended since is left out, and nothing is added that they have not seen: what has
  /// started meanwhile may be the very work the program does to end cleanly.
  ///
  /// - Returns: Nil when there is something they were not told, so they have to be asked again.
  func confirmed(as shown: CleanupProposal) -> CleanupProposal? {
    guard means == shown.means, cautions.allSatisfy(shown.tells) else { return nil }
    let seen = Set(shown.ending.map(\.id))
    let signalled = Set(shown.targets.map(\.id))
    // Whoever was told that something is only asked, or ends with what is asked, has not agreed to
    // a signal. To ask it takes nothing away from them, whatever they have agreed to.
    let applications = applications.filter(seen.contains)
    let targets = targets.filter { signalled.contains($0.id) }
    let left = applications.isEmpty ? [] : leftToApplications.filter { seen.contains($0.key) }
    let going = Set(targets.map(\.id) + applications + left.map(\.key))
    return CleanupProposal(
      id: id, title: title, message: message, cautions: cautions, calledStale: calledStale,
      means: means, asked: asked, ending: ending.filter { going.contains($0.id) },
      things: things.map { $0.intersection(going) }.filter { !$0.isEmpty }, targets: targets,
      applications: applications,
      stoppingContainers: stoppingContainers.intersection(applications), leftToApplications: left,
      stubborn: stubborn.intersection(targets.map(\.id)), staysRunning: staysRunning,
      refused: refused, resume: resume, command: command, request: request, takenAt: takenAt)
  }

  /// Whether a person who was shown this has been told something, in these or in stronger words.
  /// What works right now did so a moment ago as well, and whoever ends a Session in the middle of
  /// its work ends what it runs in the middle of that.
  private func tells(_ caution: Caution) -> Bool {
    let parts = caution.key.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    let stronger: [Substring] =
      switch parts[0] {
      case "recent": ["busy", "working", "background"]
      case "busy": ["working", "background"]
      default: []
      }
    let keys = [caution.key] + stronger.map { "\($0):\(parts.last ?? "")" }
    return cautions.contains { keys.contains($0.key) }
  }
}
