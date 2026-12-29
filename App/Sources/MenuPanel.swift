import AAMCore
import AAMPlatform
import SwiftUI

/// The icon in the menu bar. It is a view of its own, so that new data that does not change it leaves
/// it alone.
struct MenuBarIcon: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Image(systemName: model.menuBarStatus.symbol)
      .accessibilityLabel(model.menuBarStatus.label)
    // Cleanup requests that wait for a decision are counted next to the gauge.
    if !model.pendingRequests.isEmpty {
      Text("\(model.pendingRequests.count)")
    }
  }
}

/// The panel under the menu bar icon: how much the Mac does, who takes most of it, and what can go.
///
/// It has a look of its own, because the window can stay with an older one while the panel is open.
struct MenuPanel: View {
  /// What a look has to find out while it is open.
  static let detail: SampleDetail = [.profiles, .sockets]

  @Environment(AppModel.self) private var model
  @Environment(\.openSettings) private var openSettings
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let sample = model.inPanel?.sample, let overload = sample.overload {
        OverloadStrip(overload: overload, now: sample.takenAt)
      }
      HStack(spacing: 8) {
        ForEach(Resource.allCases, id: \.self) { ResourceButton(resource: $0) }
      }
      Divider()
      HeaviestGroups()
      Divider()
      CanGoRow()
      if !model.pendingRequests.isEmpty {
        Divider()
        requests
      }
      Divider()
      footer
    }
    .monospacedDigit()
    .padding(14)
    .frame(width: 380)
    .onAppear {
      model.overview.follow(model.newest?.sample.overload)
      model.panelOpened()
    }
    .onDisappear { model.panelClosed() }
    // It would stay above the window that a person has asked for with it.
    .onChange(of: model.windowRequests) { dismiss() }
  }

  private var requests: some View {
    HStack {
      Text(verbatim: Format.waitingRequests(model.pendingRequests.count))
      Spacer()
      Button("Decide…") { model.open(.requests) }
        .accessibilityIdentifier("panel.decide")
    }
  }

  private var footer: some View {
    HStack {
      Button("Open Window") { model.open(.overview) }
        .accessibilityIdentifier("panel.open")
      Spacer()
      Button("Settings…") {
        openSettings()
        NSApp.activate()
        dismiss()
      }
      .accessibilityIdentifier("panel.settings")
      Button("Quit") { NSApp.terminate(nil) }
        .accessibilityIdentifier("panel.quit")
    }
  }
}

/// Stands above everything else for as long as the Mac cannot keep up.
private struct OverloadStrip: View {
  let overload: Overload
  let now: Date

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.title3)
        .foregroundStyle(.orange)
        .accessibilityLabel("Warning")
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: overload.shortHeadline(now: now))
          .fontWeight(.semibold)
        if let programs = overload.programsText() {
          Text(verbatim: programs)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(programs)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(10)
    .warningBackground()
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("panel.overload")
  }
}

/// How much of one resource the Mac uses. A click lists the programs by it.
private struct ResourceButton: View {
  @Environment(AppModel.self) private var model
  let resource: Resource

  private var isChosen: Bool { model.overview.resource == resource }

  var body: some View {
    let look = model.inPanel
    let machine = look?.sample.machine
    let value = machine?.valueText(of: resource) ?? "–"
    let heat = look?.thermalState ?? .nominal
    let detail = machine?.detail(of: resource, heat: heat.label) ?? "Measuring…"
    Button {
      model.overview.resource = resource
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(resource.label)
          .font(.callout)
          .foregroundStyle(.secondary)
        Text(verbatim: value)
          .font(.title3.weight(.semibold))
          .lineLimit(1)
        // Nobody knows how much the disk can take, so there is nothing it could be a part of.
        PartBar(
          length: machine?.fullness(of: resource) ?? 0, color: isChosen ? .accentColor : .secondary
        )
        .padding(.vertical, 4)
        .opacity(machine?.fullness(of: resource) == nil ? 0 : 1)
        .accessibilityHidden(true)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .cardBackground(isChosen: isChosen)
    }
    .buttonStyle(.plain)
    .help(detail)
    .accessibilityLabel("\(resource.label) \(value)")
    .accessibilityValue(detail)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier("panel.resource.\(resource.rawValue)")
  }
}

/// The groups that take the most of the chosen resource.
private struct HeaviestGroups: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let resource = model.overview.resource
    VStack(alignment: .leading, spacing: 8) {
      Text(resource.listTitle)
        .fontWeight(.semibold)
      if let sample = model.inPanel?.sample, let machine = sample.machine {
        let list = LoadList(
          of: sample.groups, by: resource, on: machine, atMost: 5, slowed: sample.facts.slowed)
        let profiler = sample.groupProfiler
        if let text = list.emptyText {
          VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: text)
            if let untraced = list.untracedText() {
              Text(verbatim: untraced)
                .font(.callout)
                .lineLimit(1)
            }
          }
          .foregroundStyle(.secondary)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("panel.no-group")
        }
        ForEach(list.groups) { group in
          HeavyGroup(
            id: group.id, title: group.title, profile: profiler.profile(of: group, by: resource),
            amount: list.part(of: group.amount(of: resource)).amount)
        }
      } else {
        Text("Measuring…")
          .foregroundStyle(.secondary)
      }
    }
  }
}

private struct HeavyGroup: View {
  let id: LoadGroup.ID
  let title: String
  let profile: GroupProfile
  let amount: String

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 0) {
        NameLine(name: title, slowness: profile.slowness)
        Text(verbatim: profile.owner)
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(profile.owner)
          // The first look knows too little to say whose it is.
          .opacity(profile.verdict == nil ? 0 : 1)
      }
      Spacer()
      Text(verbatim: amount)
      CleanupMenu(subject: .group(id), title: title, verdict: profile.verdict)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("panel.group")
  }
}

/// What can be cleaned up now, and what was cleaned up last.
private struct CanGoRow: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let sample = model.inPanel?.sample
    let canGo = sample?.canGo
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        // Until a look has found out, nobody can say that nothing can go.
        Text(verbatim: canGo.map(Format.canGo) ?? "Measuring…")
          .foregroundStyle(canGo?.isEmpty == false ? .primary : .secondary)
        Spacer()
        if canGo?.isEmpty == false {
          Button("Review…") { model.open(.cleanup) }
            .accessibilityIdentifier("panel.review")
        }
      }
      if let last = model.journal.first {
        Text(verbatim: last.text(now: sample?.takenAt ?? model.mac.now()))
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .accessibilityIdentifier("panel.last-cleanup")
      }
    }
  }
}
