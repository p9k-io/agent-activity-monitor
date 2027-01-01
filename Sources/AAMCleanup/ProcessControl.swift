import AAMCore
import AAMPlatform

/// What the app does to the processes of a Mac, once a person has agreed to it.
///
/// That is the Mac it runs on. In demo mode it is a made-up one, so that nothing a person tries out
/// there gets to a real process.
public protocol ProcessControl: Sendable {
  /// Carries out what a person has confirmed, and tells of everything they were shown what became
  /// of it.
  func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult

  /// Ends exactly the processes given, and nothing they have started since.
  ///
  /// - Parameter byForce: Whether what does not exit in time is ended by force.
  func end(_ processes: [ProcessRecord.Key], byForce: Bool) async -> CleanupResult

  /// - Returns: Whether the simulator was shut down.
  func shutDownSimulator(device: String) async -> Bool

  /// Slows down what a person has asked for, and writes it down before that.
  ///
  /// - Parameters:
  ///   - look: The look the slowdown was made from.
  ///   - store: Nothing is slowed down without it.
  /// - Returns: Who is slow now. Nil when nobody could be slowed down.
  func slowDown(_ slowdown: Slowdown, from look: Snapshot, store: Store?) async -> Slowdown?

  /// Gives their full speed back to everybody a look has named, and tells the Sampler who has it.
  func followUp(on sample: Sample, of sampler: Sampler) async

  /// Ends everything that is slowed down, before the app quits.
  ///
  /// - Returns: Whether nobody is slow any more.
  func endAllSlowdowns(with sampler: Sampler) async -> Bool
}

/// Does all of it to the Mac the app runs on.
public struct SystemControl: ProcessControl {
  private let terminator: Terminator
  private let throttle: Throttle
  private let simulators = SimulatorControl()

  public init(source: SystemProcessSource = SystemProcessSource(markerNames: [])) {
    self.init(terminator: Terminator(source: source), throttle: Throttle(source: source))
  }

  init(terminator: Terminator, throttle: Throttle) {
    self.terminator = terminator
    self.throttle = throttle
  }

  public func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
    await terminator.carryOut(confirmed)
  }

  public func end(_ processes: [ProcessRecord.Key], byForce: Bool) async -> CleanupResult {
    await terminator.end(processes, byForce: byForce)
  }

  /// A tool of Xcode does it, and that takes a while.
  @concurrent
  public func shutDownSimulator(device: String) async -> Bool {
    simulators.shutDown(device: device)
  }

  public func slowDown(
    _ slowdown: Slowdown, from look: Snapshot, store: Store?
  ) async -> Slowdown? {
    await throttle.start(slowdown, from: look, store: store)
  }

  public func followUp(on sample: Sample, of sampler: Sampler) async {
    await throttle.followUp(on: sample, of: sampler)
  }

  public func endAllSlowdowns(with sampler: Sampler) async -> Bool {
    await throttle.endAll(with: sampler)
  }
}
