#if DEBUG
  import AAMCleanup
  import AAMCore
  import AAMPlatform

  /// What a person does in demo mode. It takes about as long as on a real Mac, so that there is
  /// something to see of it.
  nonisolated extension DemoMac: ProcessControl {
    func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
      await end(confirmed.ending.map(\.id), stubborn: confirmed.stubborn, byForce: true)
    }

    func end(_ processes: [ProcessRecord.Key], byForce: Bool) async -> CleanupResult {
      let stubborn = scene.processes.filter(\.ignoresPoliteRequest).map(\.key)
      return await end(processes, stubborn: Set(stubborn), byForce: byForce)
    }

    private func end(
      _ processes: [ProcessRecord.Key], stubborn: Set<ProcessRecord.Key>, byForce: Bool
    ) async -> CleanupResult {
      var result = CleanupResult()
      try? await Task.sleep(for: .milliseconds(600))
      result.ended = leave(processes.filter { !stubborn.contains($0) })
      let left = processes.filter(stubborn.contains)
      guard !left.isEmpty else { return result }
      try? await Task.sleep(for: CleanupProposal.patience)
      if byForce {
        result.endedByForce = leave(left)
      } else {
        result.survived = left
      }
      return result
    }

    func shutDownSimulator(device: String) async -> Bool {
      try? await Task.sleep(for: .seconds(2))
      let load = scene.inducedLoad.first { $0.kind == .simulator(device: device) }
      return !leave(load?.processes ?? []).isEmpty
    }

    func slowDown(
      _ slowdown: Slowdown, from look: Snapshot, store: Store?
    ) async -> Slowdown? {
      guard let written = try? store?.save(slowdown) else { return nil }
      setSpeed(of: written.members, to: 0.3)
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
