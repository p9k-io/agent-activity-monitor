import AAMCore
import SwiftUI

/// What is cleaned up without asking each time: a switch for each Cleanup rule, and what it leaves to
/// the person.
struct CleanupRulesSection: View {
  @Environment(AppModel.self) private var model
  /// The rules of which everything is listed. Whoever shows this keeps them, because a row that is
  /// scrolled away forgets everything.
  @Binding var open: Set<CleanupRule>
  /// When a rule was switched on while the section was on show.
  let switchedOn: [CleanupRule: Date]

  var body: some View {
    Section("By itself") {
      if model.rulesPause != nil {
        RulesPauseNote()
          .padding(.vertical, 4)
      }
      ForEach(CleanupRule.allCases, id: \.self) { rule in
        // What is open is read here: a binding to a member of the set would not always tell the row
        // that it has changed.
        RuleRow(
          rule: rule, details: model.details(of: rule, since: switchedOn[rule]),
          isOpen: open.contains(rule)
        ) {
          open.formSymmetricDifference([rule])
        }
      }
    }
  }
}

/// Says why the rules that are on end nothing right now, and what a person can do about it. The
/// section Cleanup and Settings have it both. Empty when there is nothing to say.
struct RulesPauseNote: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    if let pause = model.rulesPause {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: "pause.circle.fill")
          .foregroundStyle(.orange)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: pause.text)
            .fixedSize(horizontal: false, vertical: true)
          switch pause {
          case .notificationsOff:
            Button("Open Notification Settings") { model.mac.elsewhere.openNotificationSettings() }
              .accessibilityIdentifier("rules.open-notification-settings")
          // It goes on as soon as macOS says so. There is nothing a person could do about it.
          case .notificationsUnknown: EmptyView()
          case .dataUnavailable:
            if let problem = model.mac.storeProblem { StoreProblemText(problem: problem) }
          }
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("rules.paused")
    }
  }
}

/// Why the app cannot open its data. It can name a file, so a person can copy from it.
struct StoreProblemText: View {
  let problem: String

  var body: some View {
    Text(verbatim: problem)
      .foregroundStyle(.secondary)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("store-problem")
  }
}

/// A rule with its switch and its time. When it is on, below that what it leaves to the person.
private struct RuleRow: View {
  @Environment(AppModel.self) private var model
  let rule: CleanupRule
  /// Nil when it is off.
  let details: CleanupRuleDetails?
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    @Bindable var model = model
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Toggle(rule.title, isOn: $model.settings.cleanupRules[isOn: rule])
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
        .accessibilityIdentifier("rule.\(rule.rawValue)")
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(verbatim: rule.title)
            // The switch has the same words for whoever cannot see that they stand beside it.
            .accessibilityHidden(true)
          RuleTimePicker(rule: rule)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("rule.\(rule.rawValue).after")
        }
        if let details { RuleDetails(details: details, isOpen: isOpen, toggle: toggle) }
      }
    }
    .padding(.vertical, 4)
  }
}

/// Chooses how long something must have done nothing before a rule ends it. The section Cleanup and
/// Settings have it both.
struct RuleTimePicker: View {
  @Environment(AppModel.self) private var model
  let rule: CleanupRule
  var title = "Idle for"

  var body: some View {
    @Bindable var model = model
    Picker(title, selection: $model.settings.cleanupRules[after: rule]) {
      ForEach(rule.times(with: model.settings.cleanupRules[after: rule]), id: \.self) { time in
        Text(verbatim: Format.duration(time)).tag(time)
      }
    }
    .help(rule.timeHelp)
  }
}

private struct RuleDetails: View {
  let details: CleanupRuleDetails
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      ForEach(details.lines) { RuleLine(line: $0) }
      if let more = details.moreText {
        OpeningButton(title: more, isOpen: isOpen, toggle: toggle)
          .accessibilityIdentifier("rule.more")
        if isOpen {
          ForEach(details.more) {
            RuleLine(line: $0)
              .padding(.leading, OpeningButton.indent)
          }
        }
      }
      if let empty = details.emptyText {
        Text(verbatim: empty)
          .accessibilityIdentifier("rule.empty")
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .monospacedDigit()
  }
}

/// Something a rule leaves alone and why, with the other reasons for whoever points at it.
private struct RuleLine: View {
  let line: CleanupRuleDetails.Line

  var body: some View {
    Text(verbatim: line.text)
      .lineLimit(2)
      .help(line.help)
      .accessibilityIdentifier("rule.left")
  }
}
