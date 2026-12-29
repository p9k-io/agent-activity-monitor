// What the dialog of a Cleanup puts first, and what is new in it since something has changed.

extension CleanupFlow {
  // MARK: What a person must know

  /// Something a person must know before they say yes.
  public struct Sentence: Sendable, Equatable, Identifiable {
    public let text: String
    /// Whether they see it for the first time, because something has changed.
    public let isNew: Bool
    /// The command it announces, for a person to copy.
    public let command: String?

    public var id: String { text }

    /// How many lines it takes up. A command stands on its own, with a button beside it.
    fileprivate func lines(of width: Int) -> Int {
      (text.count + width - 1) / width + (command == nil ? 0 : 2)
    }
  }

  /// What a person must know, each sentence once, in the order they should read it.
  public var sentences: [Sentence] {
    guard let proposal else { return [] }
    let new = Set(proposal.cautions.filter(isNew).map(\.text))
    let announcing =
      proposal.command == nil
      ? nil : proposal.cautions.first { $0.key == "containers" }?.text
    return proposal.sentences.map {
      Sentence(
        text: $0, isNew: new.contains($0), command: $0 == announcing ? proposal.command : nil)
    }
  }

  /// The sentences in two parts, for a dialog that is too tall to be seen as a whole. What is new
  /// stays in view before anything else does, and then whatever comes first. Within each part they
  /// keep their order.
  ///
  /// - Parameters:
  ///   - lines: How much room there is for what stays in view. The first of them stays in any case.
  ///   - width: About how many characters fit into a line.
  public func sentences(
    inView lines: Int, of width: Int
  ) -> (inView: [Sentence], scrolling: [Sentence]) {
    let all = sentences
    let places = all.indices.filter { all[$0].isNew } + all.indices.filter { !all[$0].isNew }
    var staying: Set<Int> = []
    var room = lines
    for place in places {
      room -= all[place].lines(of: width)
      // A shorter one further down does not go before it.
      guard room >= 0 || staying.isEmpty else { break }
      staying.insert(place)
    }
    return (
      all.indices.filter(staying.contains).map { all[$0] },
      all.indices.filter { !staying.contains($0) }.map { all[$0] }
    )
  }

  // MARK: What ends

  private static let nothingText = "Nothing of it can be ended."

  /// Whether the message has told why nothing ends. It does when somebody has asked for one process
  /// or one Session. Of several things each has a reason of its own.
  var isExplained: Bool {
    guard let proposal, !proposal.canProceed, proposal.message != Self.nothingText,
      proposal.refused.count == 1
    else { return false }
    return switch subject {
    case .process, .session: true
    case .processes, .findings, .group, .request: false
    }
  }

  /// How much ends, as it stands above the list: `11 processes using 1.48 GB`. Nil when the message
  /// has said already that nothing does.
  public var summary: String? {
    guard let proposal else { return nil }
    guard proposal.canProceed else {
      return isExplained || proposal.message == Self.nothingText ? nil : Self.nothingText
    }
    return "\(Format.processes(proposal.ending.count)) using \(Format.memory(proposal.memoryBytes))"
  }

  /// Everything that ends, each process before the processes it started.
  public var rows: [CleanupProposal.Row] {
    guard let proposal else { return [] }
    let manners = proposal.manners
    return proposal.ending.map {
      CleanupProposal.Row(
        id: $0.id, name: $0.name, manner: manners[$0.id], place: $0.place(in: proposal),
        memoryBytes: $0.process.memoryBytes, isNew: isNew($0))
    }
  }

  /// Which processes a person sees for the first time: `2 processes are new: esbuild and node.` In a
  /// long list they can be out of sight. Nil when there are none.
  public var newProcessesText: String? {
    let new = rows.filter(\.isNew)
    guard !new.isEmpty else { return nil }
    var names: [String] = []
    for row in new where !names.contains(row.name) { names.append(row.name) }
    return "\(Format.processes(new.count)) \(new.count == 1 ? "is" : "are") new: "
      + Listing.text(names.prefix(3), of: names.count) + "."
  }

  // MARK: For whoever cannot see it

  /// What somebody has to hear who cannot see that the dialog says something else now. Nil as long
  /// as it is the one they have opened.
  public var announcement: String? {
    switch stage {
    case .running: return nil
    case .hasEnded: return Self.endedText
    case .proposed:
      guard hasChanged, let proposal else { return nil }
      let news = sentences.filter(\.isNew).map(\.text)
      let rest = proposal.canProceed ? newProcessesText : summary ?? proposal.message
      return ([Self.changedText] + news + [rest].compactMap(\.self)).joined(separator: " ")
    case .finished(let report):
      // The memory in use follows two seconds later, and nobody waits for that.
      return ([report.text] + report.applications.map(\.text) + [report.startedText])
        .compactMap(\.self).joined(separator: " ")
    }
  }
}
