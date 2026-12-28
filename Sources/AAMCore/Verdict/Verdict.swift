/// What ending a process would come to, with the reason in words. It is about the process together
/// with everything it has started, because ending it ends that as well.
public struct Verdict: Sendable, Equatable {
  public enum Kind: String, Sendable, Codable, CaseIterable {
    /// Nobody needs it any more, and nothing speaks against ending it.
    case canGo
    /// It can be ended, and only a person can know whether that is all right.
    case yourCall
    /// Something works with it right now.
    case inUse
    /// Ending it does not last, because something starts it again.
    case comesBack
    /// It cannot be ended, or must not be.
    case leaveIt
  }

  public let kind: Kind
  /// Why, as one or two sentences.
  public let reason: String
  /// What is gone when it ends, as a sentence. Nil when nothing is known to be.
  public let lost: String?
  /// What takes care of it better than ending it does: the command that switches a background item
  /// off, or the one that stops a tool the way it wants to be stopped.
  public let command: String?

  public init(_ kind: Kind, _ reason: String, lost: String? = nil, command: String? = nil) {
    self.kind = kind
    self.reason = reason
    self.lost = lost
    self.command = command
  }
}
