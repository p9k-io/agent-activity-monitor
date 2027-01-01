import AAMCore
import SwiftUI

/// What the Mac is busy with: how much it does, who takes most of it, and what can go.
struct OverviewView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          OverloadBanner()
          OverviewQuestions()
          if let summary = model.startupSummary { LoginSummaryCard(summary: summary) }
          if !model.settings.isTidyCardClosed { TidyCard() }
          HStack(spacing: 12) {
            ForEach(Resource.allCases, id: \.self) { ResourceTile(resource: $0) }
          }
          UsageList()
        }
        .padding(16)
      }
      Divider()
      OverviewFooter()
    }
    .background { OverloadFollower() }
  }
}

/// Turns the list to what the Mac is short of when the section appears. It is a view of its own, so
/// that new data leaves the section around it alone.
private struct OverloadFollower: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Color.clear
      // Before the first look there was nothing on show that could turn.
      .onChange(of: model.sample == nil, initial: true) {
        model.overview.follow(model.newest?.sample.overload)
      }
  }
}

/// Stands above everything else for as long as the Mac cannot keep up.
private struct OverloadBanner: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    if let overload = model.sample?.overload { banner(about: overload) }
  }

  private func banner(about overload: Overload) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.title2)
        .foregroundStyle(.orange)
        .accessibilityLabel("Warning")
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: overload.headline(now: model.now))
          .fontWeight(.semibold)
        if let programs = overload.programsText() {
          Text(verbatim: "Most of it: \(programs).")
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(programs)
        }
      }
      .monospacedDigit()
      Spacer()
      Button("Show Processes") { model.showInProcesses(searching: "") }
        .accessibilityIdentifier("overview.overload.show")
    }
    .padding(12)
    .warningBackground()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("overview.overload")
  }
}

/// What can be cleaned up now, and what was lately.
private struct OverviewFooter: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 12) {
      // Until a look has found out, nobody can say that nothing can go.
      if let sample = model.sample, let canGo = sample.canGo {
        Text(verbatim: Format.canGo(canGo, profiles: sample.profiles))
          .fontWeight(canGo.isEmpty ? .regular : .semibold)
          .foregroundStyle(canGo.isEmpty ? .secondary : .primary)
          .accessibilityIdentifier("overview.can-go")
        if !canGo.isEmpty {
          Button("Review…") { model.section = .cleanup }
            .accessibilityIdentifier("overview.review")
        }
        Spacer()
        if model.cannotRemember == nil {
          Text(verbatim: model.cleanedUpLately.lastDaysText)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("overview.cleaned-up")
        }
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .frame(maxWidth: .infinity, minHeight: 28)
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
  }
}
