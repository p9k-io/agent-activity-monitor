import AAMCore

/// What a person has chosen in the card that offers to keep the Mac tidy. Nothing of it holds until
/// they close the card with it.
public struct TidyChoice: Sendable, Equatable {
  /// One of the switches.
  public enum Offer: Sendable, CaseIterable {
    /// Both Cleanup rules at once.
    case cleanUp
    case remind
    case tellOfOverload
  }

  /// Only what they have touched. The others go on showing what is set.
  private var chosen: [Offer: Bool] = [:]

  public init() {}

  public mutating func set(_ offer: Offer, to isOn: Bool) { chosen[offer] = isOn }

  /// Whether the switch is on.
  public func isOn(_ offer: Offer, in settings: AppSettings) -> Bool {
    chosen[offer] ?? settings.has(offer)
  }
}

extension AppSettings {
  fileprivate func has(_ offer: TidyChoice.Offer) -> Bool {
    switch offer {
    case .cleanUp: cleanupRules.enabled == Set(CleanupRule.allCases)
    case .remind: reminder.isOn
    case .tellOfOverload: overloadAlertEnabled
    }
  }

  /// These settings once the person has closed the card. It does not come back.
  ///
  /// What the card has not changed stays as it is, also when that is more than a switch can show:
  /// one rule of two.
  ///
  /// - Parameter choice: Nothing, when they do not want any of it now.
  public func closingTidyCard(with choice: TidyChoice) -> AppSettings {
    var settings = self
    settings.isTidyCardClosed = true
    for offer in TidyChoice.Offer.allCases where choice.isOn(offer, in: self) != has(offer) {
      let isOn = choice.isOn(offer, in: self)
      switch offer {
      case .cleanUp: settings.cleanupRules.enabled = isOn ? Set(CleanupRule.allCases) : []
      // The card promises every morning, which is what the defaults say.
      case .remind where isOn: settings.reminder = ReminderSettings(isOn: true)
      case .remind: settings.reminder.isOn = false
      case .tellOfOverload: settings.overloadAlertEnabled = isOn
      }
    }
    return settings
  }
}
