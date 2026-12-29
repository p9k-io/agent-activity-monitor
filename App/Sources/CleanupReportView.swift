import AAMCore
import SwiftUI

/// What became of a Cleanup. More can come of it while it is on show: an application may quit after
/// all.
struct CleanupReportView: View {
  @Environment(AppModel.self) private var model
  let report: CleanupReport

  var body: some View {
    CleanupSheetLayout {
      VStack(alignment: .leading, spacing: 8) {
        ResultTitle()
        if let text = report.text { Text(verbatim: text) }
        ForEach(report.applications) { ApplicationLine(application: $0) }
      }
      MemoryPart(report: report)
      if let started = report.startedText { startedLine(started) }
    } middle: {
      if !report.confirmed.resume.isEmpty {
        // What the question was about is not on show any more.
        ResumeCommands(commands: report.confirmed.resume, hasTitles: true)
      }
    } foot: {
      DoneButton()
    }
  }

  private func startedLine(_ text: String) -> some View {
    HStack(spacing: 12) {
      Text(verbatim: text)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button("End Them Too…") { model.proposeWhatStartedMeanwhile() }
        .accessibilityIdentifier("cleanup.end-them-too")
    }
  }
}

/// All of it had ended before anybody got to it.
struct CleanupEndedView: View {
  var body: some View {
    CleanupSheetLayout {
      VStack(alignment: .leading, spacing: 8) {
        ResultTitle()
        Text(CleanupFlow.endedText)
      }
    } middle: {
    } foot: {
      DoneButton()
    }
  }
}

private struct ResultTitle: View {
  var body: some View {
    Text("Cleanup")
      .font(.title3.weight(.semibold))
      .accessibilityAddTraits(.isHeader)
  }
}

private struct DoneButton: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack {
      Spacer()
      Button("Done") { model.cleanup = nil }
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("cleanup.done")
    }
  }
}

/// An application that was asked to quit, with the way to its window as long as it may have a
/// question.
private struct ApplicationLine: View {
  @Environment(AppModel.self) private var model
  let application: CleanupReport.Application

  var body: some View {
    HStack(spacing: 12) {
      Text(verbatim: application.text)
        .frame(maxWidth: .infinity, alignment: .leading)
      if application.mayAsk {
        Button("Show It") { model.show(application) }
          .accessibilityLabel("Show \(application.name)")
          .accessibilityIdentifier("cleanup.show-application")
      }
    }
    // Nothing below it moves when the application quits and the button goes.
    .frame(minHeight: 24)
  }
}

/// The memory in use before and after.
private struct MemoryPart: View {
  @Environment(AppModel.self) private var model
  let report: CleanupReport

  var body: some View {
    if let line = report.memoryLine {
      VStack(alignment: .leading, spacing: 6) {
        if let physical = model.sample?.machine?.memory.physical,
          let bar = report.memoryBar(of: physical)
        {
          MemoryBar(bar: bar)
        }
        Text(line)
          .font(.callout)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
    }
  }
}

/// How much is in use now, and in a lighter colour how much it was. It moves from one to the other.
private struct MemoryBar: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let bar: CleanupReport.MemoryBar

  var body: some View {
    PartBar(length: bar.before, color: .accentColor.opacity(0.35))
      .overlay {
        PartBar(length: 1, color: .accentColor)
          .mask {
            Rectangle()
              .scaleEffect(x: bar.now, anchor: .leading)
          }
      }
      .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: bar.now)
      // The line below says the same in figures.
      .accessibilityHidden(true)
  }
}
