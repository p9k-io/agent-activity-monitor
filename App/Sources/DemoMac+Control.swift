#if DEBUG
  import AAMCleanup
  import AAMCore
  import AAMPlatform
  import Foundation

  /// What a person does in demo mode. It takes about as long as on a real Mac, so that there is
  /// something to see of it, and it ends the same way as `Terminator` does it.
  nonisolated extension DemoMac: ProcessControl {
    /// How long an application is waited for that was asked to quit.
    private static let patienceWithApplications = Duration.seconds(10)

    func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
      guard confirmed.means == .endProcesses else { return CleanupResult() }
      return await end(
        confirmed.targets.map(\.id), asking: confirmed.applications,
        leaving: confirmed.leftToApplications.map(\.key), byForce: true)
    }

    func end(_ processes: [ProcessRecord.Key], byForce: Bool) async -> CleanupResult {
      await end(processes, asking: [], leaving: [], byForce: byForce)
    }

    /// - Parameters:
    ///   - applications: What a person was told is only asked to quit.
    ///   - companions: What they were told ends with these applications.
    private func end(
      _ keys: [ProcessRecord.Key], asking applications: [ProcessRecord.Key],
      leaving companions: [ProcessRecord.Key], byForce: Bool
    ) async -> CleanupResult {
      let look = snapshot()
      let running = look.processes
      // A virtual machine ends with the application that holds it, although macOS has started it.
      let tree = ProcessTree(
        running, parents: DemoLinker(loads: scene.loads).parents(in: look))
      let planner = CleanupPlanner(ownUser: getuid(), protectingAppIn: tree)
      var result = CleanupResult()

      // Whoever is gone by now is refused, and nobody ends who is not in the list.
      let given = planner.plan(for: keys, in: tree, includingDescendants: false)
      let named = planner.plan(for: applications, in: tree, includingDescendants: false)
      let isThere = Set(running.map(\.key))
      result.refused =
        named.refused + given.refused
        + companions.filter { !isThere.contains($0) }.map { .init(process: $0, reason: .gone) }
      let listed = Set(keys)
      let asked = Set(applications).intersection(named.ending.map(\.key))
        .union(given.applications.filter(listed.contains))
      let left = (companions + given.leftToApplications.map(\.key).filter(listed.contains))
        .filter(isThere.contains)
      let signalled = given.targets.filter { listed.contains($0.key) && !asked.contains($0.key) }

      // They go first, and what they have started goes with them or stays with them.
      for key in named.ending.map(\.key) + given.applications where asked.contains(key) {
        let family = [key] + tree.descendants(of: key.pid).map(\.key).filter(left.contains)
        if await quit(family) {
          result.ended += family
        } else {
          result.survived += family
        }
      }

      try? await Task.sleep(for: .milliseconds(600))
      result.ended += inside { $0.end(signalled.filter { !$0.ignoresPoliteRequest }.map(\.key)) }
      let stubborn = signalled.filter(\.ignoresPoliteRequest).map(\.key)
      guard !stubborn.isEmpty else { return result }
      try? await Task.sleep(for: CleanupProposal.patience)
      if byForce {
        result.endedByForce = inside { $0.end(stubborn) }
      } else {
        result.survived += stubborn
      }
      return result
    }

    /// Asks an application to quit. One that has unsaved work stays until somebody has answered it.
    ///
    /// - Parameter family: The application, and what ends with it.
    /// - Returns: Whether it has quit while somebody waited.
    private func quit(_ family: [ProcessRecord.Key]) async -> Bool {
      let stays = inside { state in
        family.first.flatMap { state.running[$0.pid]?.process.staysFor }
      }
      guard let stays else {
        try? await Task.sleep(for: .milliseconds(900))
        _ = inside { $0.end(family) }
        return true
      }
      try? await Task.sleep(for: Self.patienceWithApplications)
      inside { $0.quitLater(family, after: stays) }
      return false
    }

    func shutDownSimulator(device: String) async -> Bool {
      try? await Task.sleep(for: .seconds(2))
      let load = scene.loads.first { $0.kind == .simulator(device: device) }
      return inside { state in
        !state.end((load?.processes ?? []).compactMap { state.running[$0]?.key }).isEmpty
      }
    }

    func slowDown(
      _ slowdown: Slowdown, from look: Snapshot, store: Store?
    ) async -> Slowdown? {
      guard let written = try? store?.save(slowdown) else { return nil }
      setSpeed(of: written.members, to: Self.slowSpeed)
      return written
    }

    func followUp(on sample: Sample, of sampler: Sampler) async {
      guard !sample.fullSpeed.isEmpty else { return }
      setSpeed(of: sample.fullSpeed, to: 1)
      await sampler.didGiveFullSpeed(to: sample.fullSpeed, at: awake)
    }

    /// The made-up Mac goes with the app, and so does everybody who is slow on it.
    func endAllSlowdowns(with sampler: Sampler) async -> Bool { true }
  }
#endif
