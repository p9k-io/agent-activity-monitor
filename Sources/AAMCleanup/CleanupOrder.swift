import AAMCore
import AAMPlatform
import Darwin
import Foundation

extension ProcessControl {
  /// Carries out what the Cleanup rules have decided at a look. Exactly that ends, and nothing of it
  /// by force: a program that has not finished may have a reason, and nobody is there to ask.
  ///
  /// The Sampler hears what goes on all the same. It is left to a person from then on, or it would
  /// be asked again every minute.
  ///
  /// - Parameters:
  ///   - sample: The look that has just been taken.
  ///   - now: What time it is. An order that is not fresh is dropped, and the rules give another one
  ///     when it still is time.
  /// - Returns: What became of it. Nil when there was nothing to carry out.
  @concurrent
  public func carryOutOrder(
    on sample: Sample, of sampler: Sampler, at now: Date
  ) async -> CleanupOrderReport? {
    guard let order = sample.cleanup.order, order.isFresh(at: now) else { return nil }
    let result = await end(order.targets.map(\.key), byForce: false)
    await sampler.didCarryOut(order, left: result.left)
    let tree = sample.observation.tree
    return CleanupOrderReport(
      of: order, in: tree, planner: CleanupPlanner(ownUser: getuid(), protectingAppIn: tree),
      ended: result.ended, survived: result.survived, refused: result.refused)
  }
}
