import AAMCore
import Darwin

extension CleanupProposer {
  /// Words a Cleanup of what a look of the Sampler has found.
  ///
  /// - Parameter requests: The Cleanup requests there are.
  public init(of sample: Sample, requests: [CleanupRequest]) {
    self.init(
      reading: sample.observation,
      planner: CleanupPlanner(ownUser: getuid(), protectingAppIn: sample.observation.tree),
      memory: sample.memory, findings: sample.findings, groups: sample.groups, requests: requests,
      facts: sample.facts, catalog: sample.catalog)
  }
}
