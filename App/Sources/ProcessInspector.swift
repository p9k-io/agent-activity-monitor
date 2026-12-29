import AAMCore
import SwiftUI

/// What there is to know about the process that is chosen, and what a person can do about it.
struct ProcessInspector: View {
  let processes: ProcessesModel

  var body: some View {
    if let inspection = processes.inspection {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if let profile = inspection.profile {
            KnownProcess(processes: processes, inspection: inspection, profile: profile)
          } else {
            Ended(note: "Nothing is known about it.")
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityIdentifier("processes.inspector")
    } else {
      Text("Choose a process to see what it is.")
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

private struct KnownProcess: View {
  let processes: ProcessesModel
  let inspection: ProcessInspection
  let profile: ProcessProfile

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: profile.program.label)
          .font(.title3.weight(.semibold))
          .textSelection(.enabled)
        if profile.isSlowed, !inspection.hasEnded { SlowedSign() }
        Spacer(minLength: 0)
        if !inspection.hasEnded { more }
      }
      if inspection.hasEnded {
        Ended(note: "This is what was known about it last.")
      } else {
        VerdictPart(inspection: inspection, verdict: profile.verdict)
      }
    }
    if let choices = inspection.choices {
      ProcessActions(processes: processes, process: inspection.process, choices: choices)
    }
    Part(title: "What it is") {
      Text(verbatim: profile.whatItIs)
        .textSelection(.enabled)
    }
    Part(title: "Facts") {
      FactList(facts: inspection.facts) { processes.search(for: $0) }
    }
    if !profile.oddities.isEmpty {
      Part(title: "Worth a look") {
        ForEach(profile.oddities) { oddity in
          Label {
            Text(verbatim: oddity.explanation)
              .textSelection(.enabled)
          } icon: {
            Image(systemName: "eye")
              .foregroundStyle(.orange)
          }
        }
      }
    }
  }

  private var more: some View {
    Menu {
      Places(profile: profile)
    } label: {
      Label("Actions for \(profile.program.label)", systemImage: "ellipsis")
        .labelStyle(.iconOnly)
        .frame(width: 20, height: 16)
        .contentShape(.rect)
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityIdentifier("processes.more")
  }
}

/// Asks for the terminal of the process itself, because nobody has to know it before the menu is open.
private struct Places: View {
  @Environment(AppModel.self) private var model
  let profile: ProcessProfile

  var body: some View {
    ProcessPlaces(profile: profile, place: model.place(of: profile))
  }
}

/// Says that there is nothing left to do about a process.
private struct Ended: View {
  let note: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("It has ended.")
        .fontWeight(.medium)
      Text(verbatim: note)
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("processes.ended")
  }
}

/// What ending it would come to, and what takes care of it better than that does.
private struct VerdictPart: View {
  @Environment(AppModel.self) private var model
  let inspection: ProcessInspection
  let verdict: Verdict

  var body: some View {
    VerdictLabel(kind: verdict.kind, reason: verdict.reason)
    Text(verbatim: verdict.reason)
      .textSelection(.enabled)
    if let lost = verdict.lost {
      Text(verbatim: lost)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
    if let command = verdict.command {
      CommandRow(command: command, label: "Copy Command", identifier: "processes.copy-command")
        .help(command)
      if inspection.isInLoginItems {
        Button("Open Login Items…") { model.mac.elsewhere.openLoginItems() }
          .accessibilityIdentifier("processes.login-items")
      }
    }
  }
}

/// The buttons, with the reason below why some of them are grey.
private struct ProcessActions: View {
  @Environment(AppModel.self) private var model
  let processes: ProcessesModel
  let process: ProcessRecord.Key
  let choices: ProcessChoices

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          ending
          speed
        }
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 8) { ending }
          speed
        }
      }
      ForEach(choices.obstacles, id: \.self) { obstacle in
        Text(verbatim: obstacle)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
  }

  private var whole: CleanupSubject { .process(process, withWhatItStarted: true) }

  @ViewBuilder
  private var ending: some View {
    if let end = choices.whole.end {
      ChoiceButton(choice: end) { act { model.propose(whole) } }
        .accessibilityIdentifier("processes.end")
    }
    if let alone = choices.endOnlyThis {
      ChoiceButton(choice: alone) {
        act { model.propose(.process(process, withWhatItStarted: false)) }
      }
      .accessibilityIdentifier("processes.end-only-this")
    }
  }

  @ViewBuilder
  private var speed: some View {
    if !choices.whole.slowed.isEmpty {
      Button("Full Speed") { act { model.giveFullSpeed(to: choices.whole.slowed) } }
        .help(CleanupChoices.fullSpeedHelp)
        .accessibilityIdentifier("processes.full-speed")
    } else if let slowDown = choices.whole.slowDown {
      ChoiceButton(choice: slowDown) { act { model.slowDown(whole) } }
        .help(CleanupChoices.slowDownHelp)
        .accessibilityIdentifier("processes.slow-down")
    }
  }

  /// Does it, unless somebody has just chosen another process and this one is about to go from the
  /// inspector.
  private func act(_ action: () -> Void) {
    if processes.selection == process { action() }
  }
}

private struct ChoiceButton: View {
  let choice: CleanupChoices.Choice
  let action: () -> Void

  var body: some View {
    Button(choice.title, action: action)
      .disabled(choice.obstacle != nil)
  }
}

private struct Part<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(verbatim: title)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      content
    }
  }
}

private struct FactList: View {
  let facts: [ProcessFact]
  let search: (String) -> Void

  var body: some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 7) {
      ForEach(facts, id: \.label) { fact in
        GridRow {
          Text(verbatim: fact.label)
            .foregroundStyle(.secondary)
          VStack(alignment: .leading, spacing: 3) {
            text(of: fact)
            if let note = fact.note {
              Text(verbatim: note)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
      }
    }
    .monospacedDigit()
  }

  @ViewBuilder
  private func text(of fact: ProcessFact) -> some View {
    if let wanted = fact.search {
      Button {
        search(wanted)
      } label: {
        Text(verbatim: fact.text)
          .multilineTextAlignment(.leading)
      }
      .buttonStyle(.link)
      .help("Show everything that belongs together")
      .accessibilityIdentifier("processes.belongs-to")
    } else {
      Text(verbatim: fact.wrappingText)
        .textSelection(.enabled)
    }
  }
}
