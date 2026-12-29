import Foundation

/// The processes of a group, the way they are listed below it.
public struct GroupMembers: Sendable, Equatable {
  /// What a row says about one of them.
  public struct Row: Sendable, Equatable, Identifiable {
    public let id: ProcessRecord.Key
    public let name: String
    public let verdict: Verdict
    /// Whether a person has slowed it down.
    public let isSlowed: Bool
    public let part: LoadList.Part
  }

  /// More of them than this are not listed.
  fileprivate static let most = 20

  public let rows: [Row]
  /// How many of them have no row.
  let unlisted: Int
}

extension LoadList {
  /// - Parameter processes: Those of one group, in the order they are listed.
  public func members(
    _ processes: [ProcessProfile], locale: Locale = .current
  ) -> GroupMembers {
    let listed = processes.prefix(GroupMembers.most)
    return GroupMembers(
      rows: listed.map {
        GroupMembers.Row(
          id: $0.id, name: $0.program.label, verdict: $0.verdict, isSlowed: $0.isSlowed,
          part: part(of: $0.amount(of: resource), locale: locale))
      }, unlisted: processes.count - listed.count)
  }
}
