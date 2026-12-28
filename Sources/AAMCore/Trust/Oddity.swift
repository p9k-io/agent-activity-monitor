/// Something about a program or a background item that a person may want to look at. It is no
/// verdict: most of what is odd is harmless.
public struct Oddity: Sendable, Equatable, Identifiable {
  public enum Kind: String, Sendable, Codable, CaseIterable {
    /// The file is not what was signed.
    case invalidSignature
    case unsigned
    /// It is called like a part of macOS and is none.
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
  /// The label of the background item.
  public let item: String?

  public init(
    id: String, kind: Kind, subject: String, explanation: String,
    process: ProcessRecord.Key? = nil, item: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.subject = subject
    self.explanation = explanation
    self.process = process
    self.item = item
  }
}
