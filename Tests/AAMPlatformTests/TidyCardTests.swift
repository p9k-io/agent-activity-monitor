import AAMCore
import AAMPlatform
import Testing

/// What the card in Overview makes of the settings. It can switch on something that ends processes
/// while nobody is looking, so it must change nothing a person has not chosen.
struct TidyCardTests {
  /// Everything the card offers is on, with values of their own.
  static let allOn: AppSettings = {
    var settings = AppSettings()
    settings.cleanupRules = CleanupRules(
      enabled: Set(CleanupRule.allCases), leftoversAfter: .seconds(60))
    settings.reminder = ReminderSettings(isOn: true, frequency: .everyMonday, hour: 7)
    settings.overloadAlertEnabled = true
    return settings
  }()

  /// These settings after a person has closed the card.
  static func closed(_ settings: AppSettings, _ change: (inout AppSettings) -> Void = { _ in })
    -> AppSettings
  {
    var expected = settings
    change(&expected)
    expected.isTidyCardClosed = true
    return expected
  }

  @Test func `the card shows what is on already`() {
    let choice = TidyChoice()

    #expect(TidyChoice.Offer.allCases.allSatisfy { !choice.isOn($0, in: AppSettings()) })
    #expect(TidyChoice.Offer.allCases.allSatisfy { choice.isOn($0, in: Self.allOn) })
  }

  @Test func `nothing is written before the card is closed`() {
    let settings = AppSettings()
    var choice = TidyChoice()

    choice.set(.cleanUp, to: true)

    #expect(choice.isOn(.cleanUp, in: settings))
    #expect(!choice.isOn(.remind, in: settings))
    #expect(settings == AppSettings())
  }

  @Test func `closing it without a choice changes nothing else`() {
    for settings in [AppSettings(), Self.allOn] {
      #expect(settings.closingTidyCard(with: TidyChoice()) == Self.closed(settings))
    }
  }

  @Test func `each switch turns on what it says`() {
    func settings(after offer: TidyChoice.Offer) -> AppSettings {
      var choice = TidyChoice()
      choice.set(offer, to: true)
      return AppSettings().closingTidyCard(with: choice)
    }

    #expect(
      settings(after: .cleanUp)
        == Self.closed(AppSettings()) {
          $0.cleanupRules.enabled = [.leftovers, .idleDevServers]
        })
    #expect(
      settings(after: .remind)
        == Self.closed(AppSettings()) { $0.reminder = ReminderSettings(isOn: true) })
    #expect(
      settings(after: .tellOfOverload)
        == Self.closed(AppSettings()) { $0.overloadAlertEnabled = true })
  }

  @Test func `each switch turns off what was on`() {
    var choice = TidyChoice()
    for offer in TidyChoice.Offer.allCases { choice.set(offer, to: false) }

    #expect(
      Self.allOn.closingTidyCard(with: choice)
        == Self.closed(Self.allOn) {
          $0.cleanupRules.enabled = []
          $0.reminder.isOn = false
          $0.overloadAlertEnabled = false
        })
  }

  /// The switch stands for both rules, so with one of them on it is off.
  @Test func `one rule that is on stays on, unless the person switches on both`() {
    var settings = AppSettings()
    settings.cleanupRules.enabled = [.leftovers]
    var choice = TidyChoice()

    #expect(!choice.isOn(.cleanUp, in: settings))
    #expect(settings.closingTidyCard(with: choice) == Self.closed(settings))
    choice.set(.cleanUp, to: true)
    #expect(
      settings.closingTidyCard(with: choice).cleanupRules.enabled == [.leftovers, .idleDevServers])
    // They have thought better of it.
    choice.set(.cleanUp, to: false)
    #expect(settings.closingTidyCard(with: choice) == Self.closed(settings))
  }

  /// The card says "every morning", whatever they had once chosen before they switched it off.
  @Test func `the reminder it switches on comes every morning`() {
    var settings = Self.allOn
    settings.reminder.isOn = false
    var choice = TidyChoice()
    choice.set(.remind, to: true)

    #expect(settings.closingTidyCard(with: choice).reminder == ReminderSettings(isOn: true))
  }

  /// It is still open while the person changes something in Settings.
  @Test func `what was switched on somewhere else meanwhile is neither hidden nor undone`() {
    var choice = TidyChoice()
    choice.set(.tellOfOverload, to: true)

    #expect(choice.isOn(.remind, in: Self.allOn))
    #expect(Self.allOn.closingTidyCard(with: choice) == Self.closed(Self.allOn))
  }
}
