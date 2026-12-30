import AAMCore

/// Read only the fields Startup shows. For triggers, even the paths and service names stay out.
struct StartupPropertyList: Decodable {
  let label: String
  let restart: LaunchItem.Restart
  let everySeconds: Int?
  let hasSchedule: Bool
  let triggers: Set<LaunchItem.Trigger>
  let runsWithoutDesktop: Bool

  private enum Field: String, CodingKey {
    case label = "Label"
    case interval = "StartInterval"
    case calendar = "StartCalendarInterval"
    case keepAlive = "KeepAlive"
    case onDemand = "OnDemand"
    case successfulExit = "SuccessfulExit"
    case crashed = "Crashed"
    case session = "LimitLoadToSessionType"
  }

  private struct Key: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: Field.self)
    label = try fields.decode(String.self, forKey: .label)
    let interval = try? fields.decode(Int.self, forKey: .interval)
    everySeconds = interval.flatMap { $0 > 0 ? $0 : nil }
    hasSchedule =
      (try? fields.nestedContainer(keyedBy: Key.self, forKey: .calendar)) != nil
      || (try? fields.nestedUnkeyedContainer(forKey: .calendar).isAtEnd) == false
    let sessions = try? fields.decode([String].self, forKey: .session)
    runsWithoutDesktop =
      sessions?.contains("Background") == true
      || (try? fields.decode(String.self, forKey: .session)) == "Background"

    var policy: [String: Any] = [:]
    if let conditions = try? fields.nestedContainer(keyedBy: Field.self, forKey: .keepAlive) {
      var values: [String: Bool] = [:]
      for key in [Field.successfulExit, .crashed] {
        values[key.rawValue] = try? conditions.decode(Bool.self, forKey: key)
      }
      policy[Field.keepAlive.rawValue] = values
    } else {
      for key in [Field.keepAlive, .onDemand] {
        policy[key.rawValue] = try? fields.decode(Bool.self, forKey: key)
      }
    }
    restart = LaunchdItems.restart(policy)

    let keys = try decoder.container(keyedBy: Key.self)
    triggers = Set(
      LaunchItem.Trigger.allCases.filter { trigger in
        let key = Key(stringValue: trigger.rawValue)
        guard keys.contains(key) else { return false }
        if let value = try? keys.decode(Bool.self, forKey: key) { return value }
        if let list = try? keys.nestedUnkeyedContainer(forKey: key) { return !list.isAtEnd }
        return (try? keys.nestedContainer(keyedBy: Key.self, forKey: key).allKeys.isEmpty) == false
      })
  }
}
