import AAMCore
import Foundation
import Testing

/// How a person chooses when they are reminded.
struct ReminderChoiceTests {
  @Test func `whether and how often is one choice`() {
    #expect(ReminderChoice.allCases.map(\.label) == ["Off", "Every day", "Every Monday"])
    #expect(ReminderSettings().choice == .off)
    #expect(ReminderSettings(isOn: true).choice == .everyDay)
    #expect(ReminderSettings(isOn: true, frequency: .everyMonday).choice == .everyMonday)
    #expect(ReminderSettings(isOn: false, frequency: .everyMonday).choice == .off)
  }

  @Test func `choosing one changes nothing else`() {
    var settings = ReminderSettings(hour: 17)

    settings.choice = .everyMonday
    #expect(settings == ReminderSettings(isOn: true, frequency: .everyMonday, hour: 17))
    settings.choice = .everyDay
    #expect(settings == ReminderSettings(isOn: true, frequency: .daily, hour: 17))
    settings.choice = .off
    #expect(settings == ReminderSettings(isOn: false, frequency: .daily, hour: 17))
  }

  @Test func `an hour is written the way the clock is read in the region`() {
    func hours(_ locale: Locale) -> [String] {
      // The clock of the system puts a space of its own before the letters.
      [0, 9, 17].map { Format.hour($0, locale: locale).replacing("\u{202f}", with: " ") }
    }

    #expect(hours(MomentWordingTests.british) == ["0:00", "9:00", "17:00"])
    #expect(hours(MomentWordingTests.american) == ["12:00 AM", "9:00 AM", "5:00 PM"])
  }

  /// A reminder that somebody has written with another number comes within the day all the same.
  @Test func `an hour no day has is the nearest one`() {
    #expect(Format.hour(24, locale: MomentWordingTests.british) == "23:00")
    #expect(Format.hour(-1, locale: MomentWordingTests.british) == "0:00")
  }
}
