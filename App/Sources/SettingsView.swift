import AAMCore
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var launchesAtLogin = false
  @State private var loginItemProblem: String?

  var body: some View {
    @Bindable var model = model
    Form {
      Section("General") {
        Toggle("Open at login", isOn: $launchesAtLogin)
          .onChange(of: launchesAtLogin) { _, wanted in
            setLaunchAtLogin(wanted)
          }
        if let loginItemProblem {
          Text(loginItemProblem)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Section("Cleanup") {
        Toggle("Clean up leftovers of ended Sessions", isOn: rule(.leftovers))
          .accessibilityIdentifier("settings.leftovers")
        duration("Once idle for", $model.settings.cleanupRules.leftoversAfter, [15, 30, 60, 120])
          .accessibilityIdentifier("settings.leftovers-after")
        Toggle("Clean up idle dev servers", isOn: rule(.idleDevServers))
          .accessibilityIdentifier("settings.dev-servers")
        duration(
          "Once idle for", $model.settings.cleanupRules.devServersAfter,
          [2, 4, 8, 12, 24].map { $0 * 60 }
        )
        .accessibilityIdentifier("settings.dev-servers-after")
        if model.canNotify == false, !model.settings.cleanupRules.enabled.isEmpty {
          note("Paused: notifications are off, so nothing would tell you what it did.")
        }
        reminder
      }

      Section("When something counts as Stale") {
        hours("A Session without activity for", value: $model.settings.idleSessionHours)
        hours("A dev server without CPU use for", value: $model.settings.idleDevServerHours)
        hours(
          "Induced load after nothing worked in its Project for",
          value: $model.settings.quietProjectHours)
        LabeledContent("A leftover after its Session ended") {
          Stepper(
            "\(Int(model.settings.orphanMinutes)) min", value: $model.settings.orphanMinutes,
            in: 1...60)
        }
      }

      Section("Culprits") {
        LabeledContent("Listed from") {
          Stepper(
            "\(Int(model.settings.culpritThreshold)) % of one core",
            value: $model.settings.culpritThreshold, in: 5...200, step: 5)
        }
      }

      Section("Alerts") {
        Toggle("Tell me when this Mac is overloaded", isOn: $model.settings.overloadAlertEnabled)
          .accessibilityIdentifier("settings.overload")
        Toggle("Tell me when something keeps using CPU", isOn: $model.settings.alertsEnabled)
          .accessibilityIdentifier("settings.alerts")
        if model.canNotify == false,
          model.settings.alertsEnabled || model.settings.overloadAlertEnabled
        {
          note(Self.notificationsAreOff)
        }
        LabeledContent("After") {
          Stepper(
            "\(Int(model.settings.alertAfterMinutes)) min",
            value: $model.settings.alertAfterMinutes, in: 5...120, step: 5)
        }
        LabeledContent("From") {
          Stepper(
            "\(Int(model.settings.alertAboveCPU)) % of one core",
            value: $model.settings.alertAboveCPU, in: 25...800, step: 25)
        }
      }

      Section {
        LabeledContent("Version") {
          HStack {
            Text(AAM.version)
            if model.updater.isEnabled {
              Button("Check for Updates…") { model.updater.checkForUpdates() }
            }
          }
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 520)
    .onAppear { launchesAtLogin = model.mac.loginItem.isOn() }
  }

  private static let notificationsAreOff =
    "Notifications are not allowed for this app in System Settings."

  @ViewBuilder
  private var reminder: some View {
    @Bindable var model = model
    Toggle("Remind me when something can go", isOn: $model.settings.reminder.isOn)
      .accessibilityIdentifier("settings.reminder")
    Picker("How often", selection: $model.settings.reminder.frequency) {
      Text("Every day").tag(ReminderSettings.Frequency.daily)
      Text("Every Monday").tag(ReminderSettings.Frequency.everyMonday)
    }
    .accessibilityIdentifier("settings.reminder-frequency")
    Stepper(
      "At \(model.settings.reminder.hour):00", value: $model.settings.reminder.hour, in: 0...23
    )
    .accessibilityIdentifier("settings.reminder-hour")
    if model.canNotify == false, model.settings.reminder.isOn {
      note(Self.notificationsAreOff)
    }
  }

  private func note(_ text: String) -> some View {
    Text(text)
      .font(.caption)
      .foregroundStyle(.secondary)
  }

  private func rule(_ rule: CleanupRule) -> Binding<Bool> {
    Binding(
      get: { model.settings.cleanupRules.enabled.contains(rule) },
      set: { isOn in
        if isOn {
          model.settings.cleanupRules.enabled.insert(rule)
        } else {
          model.settings.cleanupRules.enabled.remove(rule)
        }
      })
  }

  private func duration(
    _ title: String, _ value: Binding<Duration>, _ minutes: [Int]
  ) -> some View {
    Picker(title, selection: value) {
      ForEach(minutes, id: \.self) { count in
        Text(count < 60 ? "\(count) min" : "\(count / 60) h").tag(Duration.seconds(count * 60))
      }
    }
  }

  private func hours(_ title: String, value: Binding<Double>) -> some View {
    LabeledContent(title) {
      Stepper("\(Int(value.wrappedValue)) h", value: value, in: 1...168)
    }
  }

  private func setLaunchAtLogin(_ wanted: Bool) {
    guard wanted != model.mac.loginItem.isOn() else { return }
    do {
      try model.mac.loginItem.turn(wanted)
      loginItemProblem = nil
    } catch {
      loginItemProblem = "Could not change the login item: \(error.localizedDescription)"
      launchesAtLogin = model.mac.loginItem.isOn()
    }
  }
}
