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
    // Read from the model, so that the sheet follows the Cleanup from the question to the report.
    if let flow = model.cleanup {
      VStack(alignment: .leading, spacing: 14) {
        switch flow.stage {
        case .proposed, .running:
          if let proposal = flow.proposal { question(proposal, of: flow) }
        case .finished(let report):
          CleanupReportView(report: report)
          resume(report.confirmed)
        case .hasEnded:
          Text(CleanupFlow.endedText)
            .font(.title3.weight(.semibold))
        }
        Divider()
        footer(flow)
      }
      .padding(20)
      .frame(width: 600)
      .interactiveDismissDisabled(flow.stage == .running)
      .background(QuitPermission(isGiven: flow.stage != .running))
    }
  }

  @ViewBuilder
  private func question(_ proposal: CleanupProposal, of flow: CleanupFlow) -> some View {
    header(proposal, of: flow)
    if flow.hasChanged {
      Label(CleanupFlow.changedText, systemImage: "arrow.triangle.2.circlepath")
        .foregroundStyle(.orange)
        .accessibilityIdentifier("cleanup.changed")
    }
    cautions(proposal, of: flow)
    targets(proposal, of: flow)
    leftAlone(proposal)
    resume(proposal)
  }

  private func header(_ proposal: CleanupProposal, of flow: CleanupFlow) -> some View {
    VStack(alignment: .leading, spacing: 6) {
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
  private func cautions(_ proposal: CleanupProposal, of flow: CleanupFlow) -> some View {
    if proposal.sentences.count > Self.cautionsAtOnce {
      ScrollView {
        VStack(alignment: .leading, spacing: 8) { sentences(proposal, of: flow) }
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: 180)
    } else {
      sentences(proposal, of: flow)
    }
  }

  private func sentences(_ proposal: CleanupProposal, of flow: CleanupFlow) -> some View {
    // The sentence about a virtual machine ends with a colon when there is a command.
    let announcing = proposal.cautions.first { $0.key == "containers" }?.text
    return ForEach(proposal.sentences, id: \.self) { sentence in
      Label {
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline) {
            Text(verbatim: sentence)
              .fixedSize(horizontal: false, vertical: true)
            if proposal.cautions.contains(where: { $0.text == sentence && flow.isNew($0) }) {
              NewMark()
            }
          }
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

  private func targets(_ proposal: CleanupProposal, of flow: CleanupFlow) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(summary(proposal))
        .font(.subheadline.weight(.semibold))
      if proposal.canProceed {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(proposal.ending) { target in
              TargetRow(target: target, isNew: flow.isNew(target))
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
        if let proposal = flow.proposal {
          Text(explanation(proposal))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Button("Cancel", role: .cancel) { model.cleanup = nil }
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("cleanup.cancel")
        // No default-action shortcut: a Cleanup is confirmed by a deliberate click.
        if let proposal = flow.proposal {
          Button(confirmation(proposal), role: .destructive) {
            Task { await model.carryOutCleanup() }
          }
          .disabled(!flow.canConfirm)
          .accessibilityIdentifier("cleanup.confirm")
        }
      }
    case .running:
      HStack(spacing: 8) {
        ProgressView()
          .controlSize(.small)
        Text(flow.proposal?.means == .endProcesses ? "Ending…" : "Shutting down…")
          .foregroundStyle(.secondary)
        Spacer()
      }
    case .finished, .hasEnded:
      HStack {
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

/// What became of a Cleanup.
private struct CleanupReportView: View {
  @Environment(AppModel.self) private var model
  let report: CleanupReport

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Cleanup")
        .font(.title3.weight(.semibold))
      if let text = report.text {
        Text(verbatim: text)
      }
      ForEach(report.applications) { application in
        HStack {
          Text(verbatim: application.text)
          Spacer()
          if application.mayAsk {
            Button("Show It") { model.show(application) }
              .accessibilityLabel("Show \(application.name)")
              .accessibilityIdentifier("cleanup.show-application")
          }
        }
      }
      if let memory = report.memoryText {
        Text(memory)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      if let started = report.startedText {
        HStack {
          Text(verbatim: started)
          Spacer()
          Button("End Them Too…") { model.proposeWhatStartedMeanwhile() }
            .accessibilityIdentifier("cleanup.end-them-too")
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// Whether the app may quit while the sheet it is in is open. By itself macOS never lets it, so a
/// report nobody has closed would keep the Mac from shutting down.
private struct QuitPermission: NSViewRepresentable {
  let isGiven: Bool

  func makeNSView(context: Context) -> Probe { Probe() }

  func updateNSView(_ probe: Probe, context: Context) { probe.isGiven = isGiven }

  /// Knows the window it is in.
  final class Probe: NSView {
    var isGiven = false { didSet { apply() } }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      apply()
    }

    private func apply() { window?.preventsApplicationTerminationWhenModal = !isGiven }
  }
}

/// Marks what a person sees for the first time, because something has changed.
private struct NewMark: View {
  var body: some View {
    Text("New")
      .font(.caption.weight(.semibold))
      .foregroundStyle(.orange)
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
  let isNew: Bool

  var body: some View {
    HStack(spacing: 10) {
      Text(verbatim: String(target.process.pid))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(width: 56, alignment: .trailing)
      Text(verbatim: target.name)
        .lineLimit(1)
      if isNew { NewMark() }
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

/// The system clipboard.
enum Pasteboard {
  static func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}
