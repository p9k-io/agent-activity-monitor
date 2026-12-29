import AAMCore
import AAMPlatform
import Foundation
import Testing

/// What a person has chosen in the app. It decides what ends by itself, so whatever cannot be read
/// must not switch anything on.
final class AppSettingsTests {
  /// Nobody else has settings by this name.
  private let suite = "aam-tests-\(UUID().uuidString)"
  private let defaults: UserDefaults

  init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }

  deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

  /// What version 0.1.1 writes. Every value is another one than the default.
  static let saved = """
    "idleSessionHours": 48, "idleDevServerHours": 3, "quietProjectHours": 4, "orphanMinutes": 5,
    "culpritThreshold": 50, "alertsEnabled": true, "alertAfterMinutes": 20, "alertAboveCPU": 200
    """

  static var ofSaved: AppSettings {
    var settings = AppSettings()
    settings.idleSessionHours = 48
    settings.idleDevServerHours = 3
    settings.quietProjectHours = 4
    settings.orphanMinutes = 5
    settings.alertsEnabled = true
    settings.alertAfterMinutes = 20
    settings.alertAboveCPU = 200
    return settings
  }

  /// The settings when this is what was saved.
  func load(_ json: String) -> AppSettings {
    defaults.set(Data(json.utf8), forKey: "settings")
    return AppSettings.load(from: defaults)
  }

  /// What is saved, as it is written down.
  func saved() throws -> [String: NSObject] {
    let data = try #require(defaults.data(forKey: "settings"))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: NSObject])
  }

  func isNothingNewOn(_ settings: AppSettings) -> Bool {
    settings.cleanupRules == CleanupRules() && settings.cleanupRules.enabled.isEmpty
      && !settings.reminder.isOn && !settings.overloadAlertEnabled && !settings.isTidyCardClosed
  }

  // MARK: Nothing is on until somebody has said so

  @Test func `nothing ends by itself and nobody is told anything when nothing is saved`() {
    let settings = AppSettings.load(from: defaults)

    #expect(isNothingNewOn(settings))
    #expect(!settings.alertsEnabled)
    #expect(settings.samplerSettings.cleanupRules.enabled.isEmpty)
  }

  @Test func `what version 0_1_1 has saved is still there, and nothing new is on`() {
    let settings = load("{\(Self.saved)}")

    #expect(settings == Self.ofSaved)
    #expect(isNothingNewOn(settings))
  }

  /// In version 0.1.1 a person chose from how much CPU on something is a Culprit. The app does not list
  /// them any more, so all that number could still do is to hold back an alert.
  @Test func `a setting that is gone is left behind`() throws {
    load("{\(Self.saved)}").save(to: defaults)

    #expect(try saved()["idleSessionHours"] == 48 as NSNumber)
    #expect(try saved()["culpritThreshold"] == nil)
  }

  @Test func `what a person has chosen is there at the next start`() {
    var chosen = Self.ofSaved
    chosen.cleanupRules = CleanupRules(
      enabled: [.leftovers], leftoversAfter: .seconds(600), devServersAfter: .seconds(7200))
    chosen.reminder = ReminderSettings(isOn: true, frequency: .everyMonday, hour: 7)
    chosen.overloadAlertEnabled = true
    chosen.isTidyCardClosed = true

    chosen.save(to: defaults)

    #expect(AppSettings.load(from: defaults) == chosen)
  }

  // MARK: What cannot be read

  /// A later version has written it. What a person has agreed to there is not carried out by
  /// halves here.
  @Test func `a rule nobody knows switches all of them off`() {
    let settings = load(
      """
      {\(Self.saved), "cleanupRules": {"enabled": ["leftovers", "everything"],
       "leftoversAfter": 60, "devServersAfter": 60}, "overloadAlertEnabled": true}
      """)

    #expect(settings.cleanupRules == CleanupRules())
    #expect(settings.overloadAlertEnabled)
    #expect(settings.idleSessionHours == 48)
  }

  @Test(arguments: [
    "idleSessionHours", "idleDevServerHours", "quietProjectHours", "orphanMinutes",
    "alertsEnabled", "alertAfterMinutes", "alertAboveCPU", "cleanupRules", "reminder",
    "overloadAlertEnabled", "isTidyCardClosed",
  ])
  func `what is unreadable costs only itself`(key: String) throws {
    AppSettings().save(to: defaults)
    let fresh = try saved()
    var all = Self.ofSaved
    all.cleanupRules.enabled = [.idleDevServers]
    all.reminder.isOn = true
    all.overloadAlertEnabled = true
    all.isTidyCardClosed = true
    all.save(to: defaults)
    var values = try saved()
    #expect(values[key] != nil && values[key] != fresh[key])

    values[key] = ["no such thing"] as NSArray
    defaults.set(try JSONSerialization.data(withJSONObject: values), forKey: "settings")
    AppSettings.load(from: defaults).save(to: defaults)

    values[key] = fresh[key]
    #expect(try saved() == values)
  }

  @Test func `what is no settings at all leaves the defaults`() {
    #expect(load("not json") == AppSettings())
    #expect(load("[]") == AppSettings())
  }

  // MARK: What the Sampler goes by

  @Test func `the Sampler gets the thresholds and the rules`() {
    var settings = Self.ofSaved
    settings.cleanupRules = CleanupRules(enabled: [.idleDevServers], leftoversAfter: .seconds(90))

    #expect(
      settings.samplerSettings
        == Sampler.Settings(
          thresholds: StaleThresholds(
            idleSession: .seconds(48 * 3600), idleDevServer: .seconds(3 * 3600),
            orphan: .seconds(5 * 60), quietProject: .seconds(4 * 3600)),
          cleanupRules: settings.cleanupRules, canNotify: false))
  }

  // MARK: Notifications

  /// macOS puts the question to a person only once, so it has to come when they know what for.
  @Test func `permission is needed when something is switched on that notifies`() {
    func isNeeded(from old: AppSettings = AppSettings(), _ change: (inout AppSettings) -> Void)
      -> Bool
    {
      var new = old
      change(&new)
      return new.needsPermission(since: old)
    }

    #expect(isNeeded { $0.cleanupRules.enabled = [.leftovers] })
    #expect(isNeeded { $0.reminder.isOn = true })
    #expect(isNeeded { $0.overloadAlertEnabled = true })
    #expect(isNeeded { $0.alertsEnabled = true })
    var one = AppSettings()
    one.cleanupRules.enabled = [.leftovers]
    #expect(isNeeded(from: one) { $0.cleanupRules.enabled.insert(.idleDevServers) })

    #expect(!isNeeded { _ in })
    #expect(!isNeeded(from: one) { $0.cleanupRules.enabled = [] })
    #expect(!isNeeded(from: one) { $0.cleanupRules.leftoversAfter = .seconds(60) })
    #expect(!isNeeded { $0.reminder.hour = 7 })
    #expect(!isNeeded { $0.isTidyCardClosed = true })
    #expect(!isNeeded { $0.idleSessionHours = 48 })
    var all = AppSettings()
    all.cleanupRules.enabled = Set(CleanupRule.allCases)
    all.reminder.isOn = true
    all.overloadAlertEnabled = true
    all.alertsEnabled = true
    #expect(!isNeeded(from: all) { $0.idleSessionHours = 48 })
  }
}
