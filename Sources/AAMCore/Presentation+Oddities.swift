import Foundation

// How what is odd is worded, so that the app and the command line tool say the same. These are
// facts. Whether a program does any harm nobody here knows, so nothing here says so.

extension Oddity {
  static let poses = "It carries an Apple name, but Apple did not sign it."
  static let oddPlace = "A background item runs it from a temporary or hidden folder."
  static let fetchesOnStart =
    "A background item downloads or decodes something each time it starts."

  /// What a signature that is broken or missing comes to.
  static func explanation(of signer: CodeSigner) -> String {
    switch signer {
    case .invalid(let status):
      switch status {
      case fileChanged: "Its signature is broken: the file was changed after it was signed."
      case descriptionChanged:
        "Its signature is broken: the application was changed after it was signed."
      case certificateRevoked: "Apple has taken back the certificate it was signed with."
      default: "Its signature is broken: macOS does not accept it."
      }
    default: "Nobody signed it, so nothing says who made it."
    }
  }

  /// What macOS calls `errSecCSSignatureFailed`.
  private static let fileChanged: Int32 = -67061
  /// What macOS calls `errSecCSInfoPlistFailed`. It has not looked at the program itself then.
  private static let descriptionChanged: Int32 = -67030
  /// What macOS calls `CSSMERR_TP_CERT_REVOKED`.
  private static let certificateRevoked: Int32 = -2_147_409_652

  static func appeared(at date: Date, now: Date) -> String {
    // Nobody counts the hours of something that has been there for days.
    "This background item appeared \(Format.span(from: date, to: now).prefix { $0 != " " }) ago."
  }

  /// How the last run of an item ended, and when the next one is. launchd tells nothing about those
  /// before, so this does not say that it always ends like that.
  static func failed(_ item: LaunchItem, with exit: Int32) -> String {
    let end =
      exit < 0
      ? "The last run crashed with signal \(-exit)." : "The last run ended with exit code \(exit)."
    let next =
      if let seconds = item.everySeconds {
        "It runs \(Format.every(seconds))."
      } else if item.hasSchedule {
        "It runs on a schedule."
      } else {
        switch item.restart {
        // To launchd an error is no crash.
        case .afterCrash where exit > 0: "launchd starts it again when it crashes."
        // What that depends on is written in its file, and nobody has read that.
        case .onCondition: "launchd may start it again."
        default: "launchd starts it again by itself."
        }
      }
    return "\(end) \(next)"
  }
}
