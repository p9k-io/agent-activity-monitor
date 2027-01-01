/// Something about a program or a background item that a person may want to look at. It is no
/// verdict: most of what is odd is harmless.
public struct Oddity: Sendable, Equatable, Identifiable {
  public enum Kind: String, Sendable, Codable, CaseIterable {
    /// The file is not what was signed.
    case invalidSignature
    case unsigned
    /// A program or a background item that is called like a part of macOS and is none.
    case poses
    /// A background item whose program lies where programs usually do not.
    case oddPlace
    /// A background item that fetches or unpacks something when it starts.
    case fetchesOnStart
    /// A background item that has not been there for long.
    case newItem
    /// A background item whose last run ended with an error.
    case failing
  }

  /// The same for as long as the reason is the same. It changes with the file it is about.
  public let id: String
  public let kind: Kind
  /// What it is about, by the name a person knows.
  public let subject: String
  public let explanation: String
  public let process: ProcessRecord.Key?
  /// The background item it is about. A label would not tell which one: launchd can run one for
  /// the person and another one for the whole Mac under the same.
  public let item: LaunchItem.ID?

  public init(
    id: String, kind: Kind, subject: String, explanation: String,
    process: ProcessRecord.Key? = nil, item: LaunchItem.ID? = nil
  ) {
    self.id = id
    self.kind = kind
    self.subject = subject
    self.explanation = explanation
    self.process = process
    self.item = item
  }
}
