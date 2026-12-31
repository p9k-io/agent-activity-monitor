import AAMCore
import Foundation

/// What a person can adjust in the app. Kept in its preferences.
///
/// Whatever is new is off until they switch it on, and it stays off when what is saved cannot be
/// read: some of it ends processes while nobody is looking.
public struct AppSettings: Codable, Equatable, Sendable {
  public var idleSessionHours = 24.0
  public var idleDevServerHours = 2.0
  public var quietProjectHours = 2.0
  public var orphanMinutes = 2.0
  /// Whether a notification is sent about load that does not stop.
  public var alertsEnabled = false
  /// How long something must have been using CPU before a notification is sent.
  public var alertAfterMinutes = 15.0
  /// CPU use, in percent of one core, from which load is worth a notification.
  public var alertAboveCPU = 100.0
  /// Whether a notification is sent when the whole Mac is overloaded.
  public var overloadAlertEnabled = false
  public var startupAlertEnabled = false
  public var growthAlertEnabled = false
  /// What is cleaned up without asking each time.
  public var cleanupRules = CleanupRules()
  /// When a person is reminded that something can go.
  public var reminder = ReminderSettings()
  /// Whether they have closed the card in Overview that offers all this. It does not come back.
  public var isTidyCardClosed = false

  private static let key = "settings"

  public init() {}

  /// Settings saved by an earlier version lack what was added since. What is missing keeps
  /// its default instead of throwing the saved settings away.
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    func value<T: Decodable>(_ key: CodingKeys, or fallback: T) -> T {
      (try? values.decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
    idleSessionHours = value(.idleSessionHours, or: idleSessionHours)
    idleDevServerHours = value(.idleDevServerHours, or: idleDevServerHours)
    quietProjectHours = value(.quietProjectHours, or: quietProjectHours)
    orphanMinutes = value(.orphanMinutes, or: orphanMinutes)
    alertsEnabled = value(.alertsEnabled, or: alertsEnabled)
    alertAfterMinutes = value(.alertAfterMinutes, or: alertAfterMinutes)
    alertAboveCPU = value(.alertAboveCPU, or: alertAboveCPU)
    overloadAlertEnabled = value(.overloadAlertEnabled, or: overloadAlertEnabled)
    startupAlertEnabled = value(.startupAlertEnabled, or: startupAlertEnabled)
    growthAlertEnabled = value(.growthAlertEnabled, or: growthAlertEnabled)
    cleanupRules = value(.cleanupRules, or: cleanupRules)
    reminder = value(.reminder, or: reminder)
    isTidyCardClosed = value(.isTidyCardClosed, or: isTidyCardClosed)
  }

  public static func load(from defaults: UserDefaults) -> AppSettings {
    guard let data = defaults.data(forKey: key),
      let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
    else { return AppSettings() }
    return settings
  }

  public func save(to defaults: UserDefaults) {
    if let data = try? JSONEncoder().encode(self) {
      defaults.set(data, forKey: Self.key)
    }
  }

  /// What the Sampler goes by. Whether macOS shows notifications is nothing a person sets here, so
  /// whoever knows it has to add it.
  public var samplerSettings: Sampler.Settings {
    Sampler.Settings(
      thresholds: StaleThresholds(
        idleSession: .seconds(idleSessionHours * 3600),
        idleDevServer: .seconds(idleDevServerHours * 3600),
        orphan: .seconds(orphanMinutes * 60),
        quietProject: .seconds(quietProjectHours * 3600)),
      cleanupRules: cleanupRules)
  }

  /// Whether something was switched on since `old` that has to tell a person what it did or found.
  /// macOS asks them only once whether it may, so it has to ask when they know what for.
  public func needsPermission(since old: AppSettings) -> Bool {
    !cleanupRules.enabled.isSubset(of: old.cleanupRules.enabled)
      || reminder.isOn && !old.reminder.isOn
      || overloadAlertEnabled && !old.overloadAlertEnabled
      || startupAlertEnabled && !old.startupAlertEnabled
      || growthAlertEnabled && !old.growthAlertEnabled
      || alertsEnabled && !old.alertsEnabled
  }
}
