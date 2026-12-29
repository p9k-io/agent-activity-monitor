// What a person is told when a Cleanup is over.

extension CleanupReport {
  /// So many of what was started meanwhile are named.
  private static let mostNames = 5

  /// What has ended and what has not, in a sentence or a few. Nil when the application it was about
  /// says all of it.
  public var text: String? {
    if case .shutDownSimulator = confirmed.means { return textAboutSimulator }
    var sentences: [String] = []
    if !isAboutOneApplication {
      guard !ended.isEmpty else { return outcome.text }
      sentences.append(
        gone.isEmpty
          ? CleanupWording.ended(outcome, held: heldBytes)
          : CleanupWording.gone(
            things == 1 ? "1 thing" : "\(things) things", outcome.exits, held: heldBytes,
            isOne: things == 1 && ended.allSatisfy { gone[0].contains($0.key) },
            isSingular: things == 1))
    }
    sentences += CleanupWording.left(running: runningByItself, alone: outcome.refused)
    return sentences.isEmpty ? nil : sentences.joined(separator: " ")
  }

  /// Its processes tell better than the tool whether it is off: somebody else may have been quicker.
  private var textAboutSimulator: String {
    guard hasShutDown || !gone.isEmpty else {
      return ended.isEmpty ? "The simulator could not be shut down." : outcome.text
    }
    return "The simulator was shut down."
      + (heldBytes > 0 ? " It held \(Format.memory(heldBytes))." : "")
  }

  /// The memory in use before and after. Nil until both are known.
  public var memoryText: String? {
    guard let usedBefore, let usedAfter else { return nil }
    return "Memory in use on this Mac: \(Format.memory(usedBefore)) before, "
      + "\(Format.memory(usedAfter)) now"
  }

  /// What still runs although nobody was asked about it. Nil when nothing does.
  public var startedText: String? {
    let count = startedMeanwhile.count
    guard count > 0 else { return nil }
    var names: [String] = []
    for newcomer in startedMeanwhile where !names.contains(newcomer.name) {
      names.append(newcomer.name)
    }
    let more = names.count - Self.mostNames
    return "\(Format.processes(count)) \(confirmed.things.count == 1 ? "it" : "they") "
      + "started meanwhile \(count == 1 ? "is" : "are") still running: "
      + names.prefix(Self.mostNames).joined(separator: ", ")
      + (more > 0 ? " and \(more) more." : ".")
  }
}

extension CleanupReport.Application {
  /// What became of it, in a sentence or two.
  public var text: String {
    guard !hasQuit else {
      return "\(name) has quit." + (heldBytes.map { " It held \(Format.memory($0))." } ?? "")
    }
    return "\(name) is still running. "
      + (stopsContainers
        ? "Stopping its containers can take a while." : "It probably asks about unsaved work.")
  }

  /// Whether it may be waiting for a person, who has to find its window for that.
  public var mayAsk: Bool { !hasQuit && !stopsContainers }
}

/// What the sentences about a Cleanup have in common, whoever has decided it.
enum CleanupWording {
  /// - Parameters:
  ///   - things: What is gone, such as `3 leftovers`.
  ///   - exits: How many processes that were.
  ///   - isOne: Whether all the memory was held by one thing.
  ///   - isSingular: Whether one thing is gone.
  static func gone(
    _ things: String, _ exits: String, held: UInt64, isOne: Bool, isSingular: Bool
  ) -> String {
    "\(things) \(isSingular ? "is" : "are") gone: \(exits). "
      + "\(isOne ? "It" : "They") held \(Format.memory(held))."
  }

  /// The same when nothing is gone as a whole, and some of it has ended all the same.
  static func ended(_ outcome: CleanupRequest.Outcome, held: UInt64) -> String {
    let isSingular = outcome.ended + outcome.endedByForce == 1
    return "\(outcome.exits). \(isSingular ? "It" : "They") held \(Format.memory(held))."
  }

  /// What did not end, as sentences.
  static func left(running: Int, alone: Int) -> [String] {
    [
      running == 0
        ? nil : "\(Format.processes(running)) \(running == 1 ? "is" : "are") still running.",
      alone == 0 ? nil : "\(Format.processes(alone)) \(alone == 1 ? "was" : "were") left alone.",
    ].compactMap(\.self)
  }
}

extension CleanupRequest.Outcome {
  /// How many processes have ended, and how: `29 processes exited, 2 were ended by force`.
  fileprivate var exits: String {
    let force = endedByForce == 1 ? "was ended by force" : "were ended by force"
    return switch (ended, endedByForce) {
    case (_, 0): "\(Format.processes(ended)) exited"
    case (0, _): "\(Format.processes(endedByForce)) \(force)"
    default: "\(Format.processes(ended)) exited, \(endedByForce) \(force)"
    }
  }
}
