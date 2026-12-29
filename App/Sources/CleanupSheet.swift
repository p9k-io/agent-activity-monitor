import AAMCore
import SwiftUI

/// Asks a person to confirm a Cleanup, then shows what it did.
///
/// Everything here that comes from a process or from whoever filed a request is shown as plain
/// text, never interpreted.
struct CleanupSheet: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    // Read from the model, so that the sheet follows the Cleanup from the question to the report.
    if let flow = model.cleanup {
      content(of: flow)
        .interactiveDismissDisabled(flow.stage == .running)
        .background(QuitPermission(isGiven: flow.stage != .running))
        .onChange(of: flow.announcement) { _, text in
          if let text { announce(text) }
        }
    }
  }

  @ViewBuilder
  private func content(of flow: CleanupFlow) -> some View {
    switch flow.stage {
    case .proposed, .running:
      if let proposal = flow.proposal { CleanupQuestionView(flow: flow, proposal: proposal) }
    case .finished(let report): CleanupReportView(report: report)
    case .hasEnded: CleanupEndedView()
    }
  }

  /// Has VoiceOver say something. The button somebody has just used is gone or grey by now, and
  /// what VoiceOver says about that must not be all they hear.
  private func announce(_ text: String) {
    var words = AttributedString(text)
    words.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(words).post()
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
