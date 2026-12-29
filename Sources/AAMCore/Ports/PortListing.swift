import Foundation

/// What the section Ports shows for one look and one search.
///
/// It holds nothing that is not on show, so it is the same after a look at which nothing has
/// happened.
public struct PortListing: Sendable, Equatable {
  /// What stands in place of the lines when there are none.
  public struct Nothing: Sendable, Equatable {
    public let title: String
    /// Nil when the title says it all.
    public let text: String?
    /// Whether the words a person has typed match nothing. Otherwise it says something about ports.
    public let isFailedSearch: Bool
  }

  /// The two halves of the headline, as `PortList` words them.
  public let takenText: String
  public let reachText: String?
  /// Whether a person should notice the second half.
  public let isReachable: Bool
  /// What there is to know about the ports of other users.
  public let foreignText: String
  public let rows: [PortRow]
  /// Nil when there are lines.
  public let nothing: Nothing?

  /// - Parameters:
  ///   - text: What a person has typed to find a port.
  ///   - ownUser: The account of the person.
  public init(
    of list: PortList, searching text: String, sortedBy order: PortOrder, ownUser: UInt32, now: Date
  ) {
    let search = PortSearch(text)
    takenText = list.takenText
    reachText = list.reachText
    isReachable = list.isReachable
    foreignText = list.foreignText
    rows = list.taken.filter(search.finds)
      .map { PortRow($0, ownUser: ownUser, now: now) }
      .sorted(using: order)
    nothing = rows.isEmpty ? list.nothing(for: search, typedAs: text) : nil
  }
}

extension PortList {
  /// A search for a port that nobody holds is a question, and this is where it gets its answer.
  fileprivate func nothing(for search: PortSearch, typedAs text: String) -> PortListing.Nothing {
    if search.isEmpty {
      return PortListing.Nothing(
        title: "No ports", text: "Programs that wait for connections show up here.",
        isFailedSearch: false)
    }
    if let port = search.port, let answer = state(of: port).answer(for: port) {
      return PortListing.Nothing(title: answer.text, text: answer.more, isFailedSearch: false)
    }
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return PortListing.Nothing(
      title: "Nothing found", text: "No port\(isComplete ? "" : " of yours") matches \"\(text)\".",
      isFailedSearch: true)
  }
}
