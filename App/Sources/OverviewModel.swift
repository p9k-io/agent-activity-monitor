import AAMCore
import AAMPlatform
import Foundation
import Observation

/// What a person has chosen in Overview and in the panel under the menu bar icon.
///
/// It lives as long as the app, so that new data changes nothing about it, and whoever comes back
/// finds it as they left it.
@Observable
final class OverviewModel {
  /// What the programs are listed by.
  var resource = Resource.cpu
  /// The groups that show their processes.
  var open: Set<LoadGroup.ID> = []
  /// What they have chosen in the card so far.
  var tidy = TidyChoice()

  /// The overload the list was turned to, by the moment it began.
  @ObservationIgnored private var followed: Date?

  /// Lists the programs by what the Mac is short of, once for each overload. Call it when a view
  /// appears: a list must not turn while a person reads it.
  func follow(_ overload: Overload?) {
    guard let overload, overload.beganAt != followed else { return }
    followed = overload.beganAt
    resource = overload.resource
  }
}
