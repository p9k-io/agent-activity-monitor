import AAMCore
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Form {
      Section("General") {
        LoginItemToggle()
      }

      Section("Cleanup") {
        ForEach(CleanupRule.allCases, id: \.self) { rule in
          Toggle(Self.title(of: rule), isOn: $model.settings.cleanupRules[isOn: rule])
            .accessibilityIdentifier("settings.\(rule.rawValue)")
          RuleTimePicker(rule: rule, title: "Once idle for")
            .accessibilityIdentifier("settings.\(rule.rawValue).after")
        }
        if model.rulesPause != nil { RulesPauseNote() }
        ReminderPickers()
        if model.canNotify == false, model.settings.reminder.isOn { NotificationsAreOff() }
      }

      Section("Alerts") {
        Toggle(
          "Show a startup summary five minutes after login",
          isOn: $model.settings.startupAlertEnabled
        )
        .accessibilityIdentifier("settings.startup")
        Toggle("Tell me when this Mac is overloaded", isOn: $model.settings.overloadAlertEnabled)
          .accessibilityIdentifier("settings.overload")
        Toggle("Tell me when memory keeps growing", isOn: $model.settings.growthAlertEnabled)
          .accessibilityIdentifier("settings.growth")
        Toggle("Tell me when something keeps using CPU", isOn: $model.settings.alertsEnabled)
          .accessibilityIdentifier("settings.alerts")
        if model.canNotify == false,
          model.settings.alertsEnabled || model.settings.overloadAlertEnabled
            || model.settings.startupAlertEnabled || model.settings.growthAlertEnabled
        {
          NotificationsAreOff()
        }
        LabeledContent("After") {
          Stepper(
            "\(Int(model.settings.alertAfterMinutes)) min",
            value: $model.settings.alertAfterMinutes, in: 5...120, step: 5
          )
          .accessibilityIdentifier("settings.alert-after")
        }
        LabeledContent("From") {
          Stepper(
            "\(Int(model.settings.alertAboveCPU)) % of one core",
            value: $model.settings.alertAboveCPU, in: 25...800, step: 25
          )
          .accessibilityIdentifier("settings.alert-above")
        }
      }

      Section("When something counts as Stale") {
        hours("A Session without activity for", value: $model.settings.idleSessionHours)
          .accessibilityIdentifier("settings.idle-session")
        hours("A dev server without work for", value: $model.settings.idleDevServerHours)
          .accessibilityIdentifier("settings.idle-dev-server")
        hours(
          "Induced load after nothing worked in its Project for",
          value: $model.settings.quietProjectHours
        )
        .accessibilityIdentifier("settings.quiet-project")
        LabeledContent("A leftover after its Session ended") {
          Stepper(
            "\(Int(model.settings.orphanMinutes)) min", value: $model.settings.orphanMinutes,
            in: 1...60
          )
          .accessibilityIdentifier("settings.orphan")
        }
      }

      Section {
        LabeledContent("Version") {
          HStack {
            Text(AAM.version)
            if model.updater.isEnabled {
              Button("Check for Updates…") { model.updater.checkForUpdates() }
                .accessibilityIdentifier("settings.check-for-updates")
            }
          }
        }
      }
    }
    .formStyle(.grouped)
    // So wide that the reminder has everything in one line, also with `12:00 PM`.
    .frame(width: 540)
  }

  private static func title(of rule: CleanupRule) -> String {
    switch rule {
    case .leftovers: "Clean up leftovers of ended Sessions"
    case .idleDevServers: "Clean up idle dev servers"
    }
  }

  private func hours(_ title: String, value: Binding<Double>) -> some View {
    LabeledContent(title) {
      Stepper("\(Int(value.wrappedValue)) h", value: value, in: 1...168)
    }
  }
}

/// Whether macOS opens the app when the person logs in. macOS keeps that, not the app.
private struct LoginItemToggle: View {
  @Environment(AppModel.self) private var model
  @State private var isOn = false
  @State private var problem: String?

  var body: some View {
    Toggle("Open at login", isOn: $isOn)
      .onChange(of: isOn) { _, wanted in turn(wanted) }
      .onAppear { isOn = model.mac.loginItem.isOn() }
      .accessibilityIdentifier("settings.open-at-login")
    if let problem { SettingsNote(text: problem) }
  }

  private func turn(_ wanted: Bool) {
    guard wanted != model.mac.loginItem.isOn() else { return }
    do {
      try model.mac.loginItem.turn(wanted)
      problem = nil
    } catch {
      problem = "Could not change the login item: \(error.localizedDescription)"
      isOn = model.mac.loginItem.isOn()
    }
  }
}

/// Whether a person is reminded that something can go, and when.
private struct ReminderPickers: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    LabeledContent("Remind me when something can go") {
      HStack(spacing: 8) {
        Picker("Remind me when something can go", selection: $model.settings.reminder.choice) {
          ForEach(ReminderChoice.allCases, id: \.self) { Text(verbatim: $0.label) }
        }
        .accessibilityIdentifier("settings.reminder")
        Picker("At", selection: $model.settings.reminder.hour) {
          ForEach(0..<24, id: \.self) { Text(verbatim: Format.hour($0)) }
        }
        .disabled(!model.settings.reminder.isOn)
        .accessibilityIdentifier("settings.reminder-hour")
      }
      .labelsHidden()
      .fixedSize()
    }
  }
}

/// What is on tells nobody anything, and they would not know why.
private struct NotificationsAreOff: View {
  var body: some View {
    SettingsNote(text: "Notifications are not allowed for this app in System Settings.")
  }
}

private struct SettingsNote: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .font(.caption)
      .foregroundStyle(.secondary)
  }
}
