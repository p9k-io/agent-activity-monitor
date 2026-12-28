import AAMCore
import SwiftUI

/// Asks a person to confirm a Cleanup, then shows what it did.
///
/// Everything here that comes from a process or from whoever filed a request is shown as plain
/// text, never interpreted.
struct CleanupSheet: View {
  /// More cautions than this scroll, so that the buttons stay on the screen.
  private static let cautionsAtOnce = 6

  @Environment(AppModel.self) private var model

  var body: some View {
    // Read from the model, so that the sheet follows the Cleanup from proposed to finished.
    if let flow = model.cleanup {
      VStack(alignment: .leading, spacing: 14) {
        header(flow)
        cautions(flow.proposal)
        targets(flow.proposal)
        leftAlone(flow.proposal)
        resume(flow.proposal)
        Divider()
        footer(flow)
      }
      .padding(20)
      .frame(width: 600)
      .interactiveDismissDisabled(flow.stage == .running)
    }
  }

  private func header(_ flow: CleanupFlow) -> some View {
    let proposal = flow.proposal
    return VStack(alignment: .leading, spacing: 6) {
      // The title is a question, so it gives way once the answer has been carried out.
      Text(verbatim: flow.stage == .proposed ? proposal.title : "Cleanup")
        .font(.title3.weight(.semibold))
      Text(verbatim: proposal.message)
        .foregroundStyle(.secondary)
      if let request = proposal.request {
        Text(
          verbatim: request.reason.isEmpty
            ? "No reason was given." : "Reason given: \(request.reason)"
        )
        .foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder
  private func cautions(_ proposal: CleanupProposal) -> some View {
    if proposal.sentences.count > Self.cautionsAtOnce {
      ScrollView {
        VStack(alignment: .leading, spacing: 8) { sentences(proposal) }
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: 180)
    } else {
      sentences(proposal)
    }
  }

  private func sentences(_ proposal: CleanupProposal) -> some View {
    // The sentence about a virtual machine ends with a colon when there is a command.
    let announcing = proposal.cautions.first { $0.key == "containers" }?.text
    return ForEach(proposal.sentences, id: \.self) { sentence in
      Label {
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: sentence)
            .fixedSize(horizontal: false, vertical: true)
          if let command = proposal.command, sentence == announcing {
            CommandRow(
              command: command, label: "Copy Stop Command", identifier: "cleanup.copy-stop"
            )
            .help(command)
          }
        }
      } icon: {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundStyle(.orange)
      }
    }
  }

  private func targets(_ proposal: CleanupProposal) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(summary(proposal))
        .font(.subheadline.weight(.semibold))
      if proposal.canProceed {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(proposal.ending) { target in
              TargetRow(target: target)
            }
          }
          .padding(8)
        }
        .frame(height: min(220, CGFloat(proposal.ending.count) * 20 + 14))
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
      }
    }
  }

  private func summary(_ proposal: CleanupProposal) -> String {
    guard proposal.canProceed else { return "Nothing is left to end." }
    let count = proposal.ending.count
    return "\(count) \(count == 1 ? "process" : "processes") using "
      + Format.memory(proposal.memoryBytes)
  }

  @ViewBuilder
  private func leftAlone(_ proposal: CleanupProposal) -> some View {
    if !proposal.refused.isEmpty {
      VStack(alignment: .leading, spacing: 2) {
        Text("Left alone")
          .font(.subheadline.weight(.semibold))
        ForEach(proposal.refused.prefix(4), id: \.process) { refusal in
          Text(verbatim: "\(refusal.process.pid): \(refusal.reason.explanation)")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        if proposal.refused.count > 4 {
          Text(verbatim: "and \(proposal.refused.count - 4) more")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  @ViewBuilder
  private func resume(_ proposal: CleanupProposal) -> some View {
    if !proposal.resume.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(proposal.resume.count == 1 ? "To reopen it later" : "To reopen them later")
          .font(.subheadline.weight(.semibold))
        ScrollView {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(proposal.resume) { resume in
              CommandRow(
                command: resume.command, label: "Copy Resume Command",
                identifier: "cleanup.copy-resume"
              )
              .help(resume.title)
            }
          }
        }
        .frame(height: min(112, CGFloat(proposal.resume.count) * 28))
        Text(Session.lostWhenClosed)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder
  private func footer(_ flow: CleanupFlow) -> some View {
    switch flow.stage {
    case .proposed:
      HStack {
        Text(explanation(flow.proposal))
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("Cancel", role: .cancel) { model.cleanup = nil }
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("cleanup.cancel")
        // No default-action shortcut: a Cleanup is confirmed by a deliberate click.
        Button(confirmation(flow.proposal), role: .destructive) {
          Task { await model.carryOutCleanup() }
        }
        .disabled(!flow.proposal.canProceed)
        .accessibilityIdentifier("cleanup.confirm")
      }
    case .running:
      HStack(spacing: 8) {
        ProgressView()
          .controlSize(.small)
        Text(flow.proposal.means == .endProcesses ? "Ending…" : "Shutting down…")
          .foregroundStyle(.secondary)
        Spacer()
      }
    case .finished(let report):
      HStack {
        Text(verbatim: report.text)
        Spacer()
        Button("Done") { model.cleanup = nil }
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("cleanup.done")
      }
    }
  }

  private func explanation(_ proposal: CleanupProposal) -> String {
    switch proposal.means {
    case .endProcesses:
      let late =
        "has not exited after \(CleanupProposal.patience.components.seconds) seconds is ended by force."
      if proposal.applications.isEmpty { return "Each process is asked to exit. What \(late)" }
      if proposal.targets.isEmpty { return "Nothing is ended by force." }
      return
        "Applications are asked to quit. Every other process is asked to exit, and what \(late)"
    case .shutDownSimulator:
      return "Uses Xcode's own tool."
    }
  }

  private func confirmation(_ proposal: CleanupProposal) -> String {
    switch proposal.means {
    case .endProcesses:
      if proposal.canProceed, proposal.targets.isEmpty { return "Quit" }
      let count = proposal.ending.count
      return count == 1 ? "End 1 Process" : "End \(count) Processes"
    case .shutDownSimulator:
      return "Shut Down"
    }
  }
}

/// A command for a person to copy. The app never runs it.
private struct CommandRow: View {
  let command: String
  /// What the button copies, for whoever cannot see the command.
  let label: String
  let identifier: String

  var body: some View {
    HStack {
      Text(verbatim: command)
        .font(.system(.callout, design: .monospaced))
        .lineLimit(1)
        .truncationMode(.middle)
        .textSelection(.enabled)
      Spacer()
      Button("Copy") { Pasteboard.copy(command) }
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
  }
}

private struct TargetRow: View {
  let target: CleanupProposal.Target

  var body: some View {
    HStack(spacing: 10) {
      Text(verbatim: String(target.process.pid))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(width: 56, alignment: .trailing)
      Text(verbatim: target.name)
        .lineLimit(1)
      Spacer()
      Text(verbatim: place)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
      Text(Format.memory(target.process.memoryBytes))
        .monospacedDigit()
        .frame(width: 76, alignment: .trailing)
    }
    .font(.callout)
  }

  /// What the process is and which Session it belongs to, as far as that is known.
  private var place: String {
    [target.kind?.label, target.session?.displayTitle]
      .compactMap(\.self)
      .joined(separator: " · ")
  }
}

extension CleanupReport {
  /// What a Cleanup did, in a sentence.
  var text: String {
    switch self {
    case .processes(let outcome): outcome.text
    case .simulator(true): "The simulator was shut down."
    case .simulator(false): "The simulator could not be shut down."
    }
  }
}

/// The system clipboard.
enum Pasteboard {
  static func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}
