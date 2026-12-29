import AAMCore
import SwiftUI

/// What a person is asked before a Cleanup. It stays as it is while the Cleanup goes on, because
/// something may have changed, and then the same question is asked again.
struct CleanupQuestionView: View {
  /// How much of the sentences stays in view, in lines, and about how much fits into a line.
  private static let linesInView = 8
  private static let lineWidth = 80

  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let flow: CleanupFlow
  let proposal: CleanupProposal

  var body: some View {
    let sentences = flow.sentences(inView: Self.linesInView, of: Self.lineWidth)
    CleanupSheetLayout {
      heading
      if flow.hasChanged { ChangeNotice(details: flow.newProcessesText) }
      if !sentences.inView.isEmpty { SentenceList(sentences: sentences.inView) }
    } middle: {
      if !sentences.scrolling.isEmpty {
        SentenceList(sentences: sentences.scrolling)
          // They go on where the others have stopped.
          .padding(.top, CleanupSpacing.sentences - CleanupSpacing.parts)
      }
      ending
      // Not with every look: the names of what stays would go as soon as one of them has ended.
      if let proposer = model.proposerNow {
        StillThere(flow: flow, proposal: proposal, proposer: proposer)
          .id(proposal.takenAt)
      }
      if !proposal.resume.isEmpty {
        ResumeCommands(commands: proposal.resume, hasTitles: proposal.resumeNeedsTitles)
      }
    } foot: {
      footer
    }
    .animation(reduceMotion ? nil : .default, value: proposal)
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(verbatim: proposal.title)
        .font(.title3.weight(.semibold))
        .lineLimit(2)
        .truncationMode(.middle)
        .help(proposal.title)
        .accessibilityAddTraits(.isHeader)
      Text(verbatim: proposal.message)
        .foregroundStyle(.secondary)
      if let request = proposal.request {
        let reason =
          request.reason.isEmpty ? "No reason was given." : "Reason given: \(request.reason)"
        Text(verbatim: reason)
          .foregroundStyle(.secondary)
          .lineLimit(3)
          .help(reason)
      }
    }
  }

  @ViewBuilder
  private var ending: some View {
    if let summary = flow.summary {
      let rows = flow.rows
      VStack(alignment: .leading, spacing: 6) {
        CleanupHeading(summary)
        if !rows.isEmpty {
          LazyVStack(spacing: 0) {
            ForEach(rows) { ProcessLine(row: $0) }
          }
          .padding(8)
          .cardBackground()
        }
      }
    }
  }

  // MARK: The buttons

  private var isRunning: Bool { flow.stage == .running }

  private var progress: some View {
    HStack(spacing: 8) {
      ProgressView()
        .controlSize(.small)
      Text(proposal.progressText)
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("cleanup.progress")
  }

  private var footer: some View {
    HStack(spacing: 8) {
      if let explanation = proposal.explanation {
        // Both take up their room, so that nothing moves when the Cleanup begins.
        ZStack(alignment: .leading) {
          Text(explanation)
            .font(.caption)
            .foregroundStyle(.secondary)
            .opacity(isRunning ? 0 : 1)
            .accessibilityHidden(isRunning)
          if isRunning { progress }
        }
      }
      Spacer(minLength: 12)
      if let title = proposal.confirmTitle {
        Button("Cancel", role: .cancel) { model.cleanup = nil }
          .keyboardShortcut(.cancelAction)
          .disabled(isRunning)
          .accessibilityIdentifier("cleanup.cancel")
        // No default-action shortcut: a Cleanup is confirmed by a deliberate click.
        Button(title, role: .destructive) {
          Task { await model.carryOutCleanup() }
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .disabled(!flow.canConfirm)
        .accessibilityIdentifier("cleanup.confirm")
      } else {
        // There is nothing to decide.
        Button("Close") { model.cleanup = nil }
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("cleanup.cancel")
      }
    }
  }
}

// MARK: What has changed

/// Says that the dialog is another one than the one a person has agreed to.
private struct ChangeNotice: View {
  /// What is new and may be out of sight.
  let details: String?

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        Text(CleanupFlow.changedText)
          .fontWeight(.semibold)
        if let details { Text(verbatim: details) }
      }
    } icon: {
      Image(systemName: "arrow.triangle.2.circlepath")
        .foregroundStyle(.orange)
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .warningBackground()
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("cleanup.changed")
  }
}

/// Marks what a person sees for the first time, because something has changed.
private struct NewMark: View {
  var body: some View {
    Text("New")
      .font(.caption2.weight(.semibold))
      .foregroundStyle(.black)
      .padding(.horizontal, 5)
      .padding(.vertical, 1)
      .background(.orange, in: .capsule)
      .fixedSize()
  }
}

extension View {
  /// The ground for a line that is new. It reaches a little beyond the line, and nothing moves for
  /// it.
  fileprivate func newBackground(_ isNew: Bool) -> some View {
    background {
      if isNew {
        RoundedRectangle(cornerRadius: 5)
          .fill(.orange.opacity(0.15))
          .padding(.horizontal, -5)
          .padding(.vertical, -2)
      }
    }
  }
}

// MARK: What a person must know

private struct SentenceList: View {
  let sentences: [CleanupFlow.Sentence]

  var body: some View {
    VStack(alignment: .leading, spacing: CleanupSpacing.sentences) {
      ForEach(sentences) { SentenceRow(sentence: $0) }
    }
  }
}

private struct SentenceRow: View {
  let sentence: CleanupFlow.Sentence

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline) {
          Text(verbatim: sentence.text)
            .fixedSize(horizontal: false, vertical: true)
          if sentence.isNew { NewMark() }
        }
        .accessibilityElement(children: .combine)
        if let command = sentence.command {
          CommandRow(
            command: command, label: "Copy Stop Command", identifier: "cleanup.copy-stop"
          )
          .help(command)
        }
      }
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
        .accessibilityLabel("Caution")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .newBackground(sentence.isNew)
  }
}

// MARK: The processes

/// A process that ends. All lines are equally high, so that a long list knows how long it is.
private struct ProcessLine: View {
  let row: CleanupProposal.Row

  var body: some View {
    HStack(spacing: 10) {
      ProcessNumber(process: row.id)
      Text(verbatim: row.name)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(row.name)
      if let manner = row.manner {
        Text(manner)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
      if row.isNew { NewMark() }
      // The words on both sides share the room before any of it is left empty.
      Spacer(minLength: 0)
        .layoutPriority(-1)
      if let place = row.place {
        Text(verbatim: place)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(place)
      }
      Text(Format.memory(row.memoryBytes))
        .monospacedDigit()
        .frame(width: 70, alignment: .trailing)
    }
    .font(.callout)
    .frame(height: 20)
    .newBackground(row.isNew)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("cleanup.process")
  }
}

private struct ProcessNumber: View {
  let process: ProcessRecord.Key

  var body: some View {
    Text(verbatim: String(process.pid))
      .monospacedDigit()
      .foregroundStyle(.secondary)
      .frame(width: 52, alignment: .trailing)
  }
}

// MARK: What is still there afterwards

/// What goes on, and what was asked for and stays. It keeps what it knew when the question was
/// asked.
private struct StillThere: View {
  @State private var goingOn: CleanupProposal.GoingOn
  @State private var leftAlone: [CleanupProposal.LeftAlone]

  init(flow: CleanupFlow, proposal: CleanupProposal, proposer: CleanupProposer) {
    _goingOn = State(initialValue: proposer.goingOn(after: proposal))
    _leftAlone = State(initialValue: proposer.leftAlone(by: flow))
  }

  var body: some View {
    if !goingOn.rows.isEmpty {
      part(goingOn.title) {
        ForEach(goingOn.rows) { ProcessLine(row: $0) }
      }
    }
    if !leftAlone.isEmpty {
      part("Left alone") {
        ForEach(leftAlone) { LeftAloneLine(item: $0) }
      }
    }
  }

  private func part(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      CleanupHeading(title)
      // Below those that end, and without the ground of that list: these do not.
      VStack(spacing: 0, content: rows)
        .padding(.horizontal, 8)
        .foregroundStyle(.secondary)
    }
  }
}

private struct LeftAloneLine: View {
  let item: CleanupProposal.LeftAlone

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      ProcessNumber(process: item.id)
      Text(verbatim: [item.name, item.reason].compactMap(\.self).joined(separator: ": "))
      Spacer(minLength: 0)
    }
    .font(.callout)
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }
}
