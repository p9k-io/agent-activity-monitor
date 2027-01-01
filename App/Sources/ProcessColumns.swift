import AAMCore
import Observation
import SwiftUI

/// Which columns of the table a person wants to see, how wide and in which order. It is kept for the
/// next start.
///
/// The table tells about every width, many times a second while somebody pulls at the edge of the
/// window. It would be gone through line by line each time if that was to be seen from outside. So
/// only a column that comes or goes makes itself felt.
@Observable
final class ProcessColumns {
  typealias Column = ProcessOrder.Column
  typealias Customization = TableColumnCustomization<ProcessRow>

  private static let key = "processColumns"

  /// Whether a person wants to see each column, as far as they have said so.
  private(set) var visibility: [Column: Visibility]
  @ObservationIgnored private var customization: Customization
  /// The same as `visibility` when the widths were fitted in last.
  @ObservationIgnored private var fitted: [Column: Visibility]
  @ObservationIgnored private let defaults: UserDefaults

  init(in defaults: UserDefaults) {
    self.defaults = defaults
    let kept = defaults.data(forKey: Self.key).flatMap {
      try? JSONDecoder().decode(Customization.self, from: $0)
    }
    let customization = kept ?? Customization()
    let visibility = Self.visibility(in: customization)
    self.customization = customization
    self.visibility = visibility
    fitted = visibility
  }

  /// For the table.
  var binding: Binding<Customization> {
    Binding(get: { self.customization }, set: { self.take($0) })
  }

  /// The names give way a little to a column that a person has switched on, so that a window of the
  /// usual size has room for the PID.
  var narrowestName: CGFloat {
    [.belongsTo, .pid].contains { visibility[$0] == .visible } ? 118 : 140
  }

  /// Fits the columns into the table again after one of them came or went. AppKit leaves a table that
  /// was too wide for a moment that wide for good. At any other time they stay as a person has pulled
  /// them.
  ///
  /// - Parameter visibility: Which columns there are now. Whoever draws the table reads that, so
  ///   that it is drawn anew when it changes.
  func fit(_ visibility: [Column: Visibility], into table: NSTableView) {
    guard visibility != fitted else { return }
    fitted = visibility
    table.sizeToFit()
  }

  private func take(_ customization: Customization) {
    self.customization = customization
    defaults.set(try? JSONEncoder().encode(customization), forKey: Self.key)
    let visibility = Self.visibility(in: customization)
    if visibility != self.visibility { self.visibility = visibility }
  }

  private static func visibility(in customization: Customization) -> [Column: Visibility] {
    Dictionary(
      uniqueKeysWithValues: Column.allCases.map { ($0, customization[visibility: $0.rawValue]) })
  }
}
