import AAMCore
import SwiftUI

/// Projects, their Sessions and what runs for each. Above them stands what works for Sessions of
/// several Projects at once.
struct ProjectsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    if let inventory = model.sample?.observation.inventory,
      !inventory.projects.isEmpty || !inventory.engines.isEmpty
    {
      List {
        // Not in a section of their own: AppKit warns about one without a heading when new data
        // comes in while the list is scrolled.
        ForEach(inventory.engines) { engine in
          EngineRow(engine: engine, detail: inventory.detail(of: engine))
        }
        ForEach(inventory.projects) { project in
          ProjectSection(project: project)
        }
      }
      // In less than this, the names would make room for the columns until none is left.
      .frame(minWidth: 680, minHeight: 300)
    } else {
      ContentUnavailableView(
        model.sample == nil ? "Looking…" : "No Sessions",
        systemImage: "folder",
        description: Text(
          "Start Claude Code, Codex or OpenCode in a terminal and it shows up here."))
    }
  }
}

/// The server of a Harness that many Sessions work in, with its own processes. What runs in it for
/// a Session is in the row of that Session.
private struct EngineRow: View {
  let engine: EngineInventory
  let detail: String

  var body: some View {
    DisclosureGroup {
      ProcessRows(processes: engine.processes)
    } label: {
      RowLabel(title: engine.engine.heading, detail: detail, processes: engine.processes)
    }
    .accessibilityIdentifier("project.engine")
  }
}

private struct ProjectSection: View {
  let project: ProjectInventory

  var body: some View {
    Section {
      ForEach(project.sessions) { group in
        SessionRow(group: group)
      }
      if !project.loose.isEmpty {
        DisclosureGroup {
          ProcessRows(processes: project.loose)
        } label: {
          RowLabel(
            title: "Not tied to one Session", detail: project.looseDetail,
            processes: project.loose)
        }
        .accessibilityIdentifier("project.loose")
      }
    } header: {
      HStack {
        Text(project.project.name)
          .font(.headline)
        Text(project.project.root)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.head)
          .help(project.project.root)
      }
    }
  }
}

private struct SessionRow: View {
  @Environment(AppModel.self) private var model
  let group: SessionInventory

  private var session: Session { group.session }

  var body: some View {
    DisclosureGroup {
      ProcessRows(processes: group.processes)
    } label: {
      RowLabel(
        title: session.displayTitle, doubt: session.doubt,
        detail: session.detail(at: model.place(of: session.id), now: model.now),
        processes: group.processes
      ) {
        StateBadge(state: session.state)
      } action: {
        // The help is on what is around the button, so that it shows for a grey one as well.
        HStack {
          Button("End…", action: end)
            .buttonStyle(.link)
            .disabled(session.cannotEndReason != nil)
            .accessibilityLabel("End Session")
            .accessibilityHint(session.cannotEndReason ?? "")
            .accessibilityIdentifier("session.end")
        }
        .help(session.cannotEndReason ?? "End this Session. You see first what ends with it.")
      }
      .contextMenu { menu }
    }
  }

  @ViewBuilder
  private var menu: some View {
    if let place = model.place(of: session.id) {
      Button("Show in \(place.host)") { model.show(place) }
        .accessibilityIdentifier("session.show")
    }
    ChoiceItem(
      choice: CleanupChoices.Choice("End Session…", obstacle: session.cannotEndReason), action: end
    )
    .accessibilityIdentifier("session.menu.end")
    if let command = session.resumeCommand {
      Button("Copy Resume Command") { Pasteboard.copy(command) }
        .accessibilityIdentifier("session.copyResume")
    }
  }

  private func end() { model.propose(.session(session.id)) }
}

/// What a row says about some processes: whose they are, and what they use together in columns that
/// are at the same place in every row.
private struct RowLabel<Badge: View, Action: View>: View {
  @Environment(AppModel.self) private var model
  let title: String
  var doubt: String?
  let detail: String
  let processes: [AttributedProcess]
  @ViewBuilder let badge: Badge
  @ViewBuilder let action: Action

  var body: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: title)
          .lineLimit(1)
          .help(title)
        if let doubt { line(doubt) }
        line(detail)
      }
      Spacer()
      badge
      UsageColumns(
        cpu: model.cpu(of: processes),
        memory: processes.reduce(0) { $0 + $1.process.memoryBytes }
      ) {
        Text("\(processes.count)")
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .accessibilityLabel(Format.processes(processes.count))
        // The place stays empty where there is nothing to end.
        ZStack { action }
          .frame(width: 36, alignment: .trailing)
      }
    }
  }

  private func line(_ text: String) -> some View {
    Text(verbatim: text)
      .font(.caption)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .help(text)
  }
}

extension RowLabel where Badge == EmptyView, Action == EmptyView {
  init(title: String, detail: String, processes: [AttributedProcess]) {
    self.init(title: title, detail: detail, processes: processes) {
    } action: {
    }
  }
}

/// The columns at the end of every row. Those of a process are below those of the row it belongs
/// to.
private struct UsageColumns<Rest: View>: View {
  let cpu: Double
  let memory: UInt64
  /// What there is room for behind the numbers.
  @ViewBuilder let rest: Rest

  var body: some View {
    HStack(spacing: 10) {
      Text(Format.cpu(cpu))
        .monospacedDigit()
        .frame(width: 70, alignment: .trailing)
      Text(Format.memory(memory))
        .monospacedDigit()
        .frame(width: 80, alignment: .trailing)
      HStack(spacing: 10) { rest }
        .frame(width: 82, alignment: .trailing)
    }
  }
}

/// One line per process: identifier, name, kind, Evidence, CPU and memory.
private struct ProcessRows: View {
  @Environment(AppModel.self) private var model
  let processes: [AttributedProcess]

  var body: some View {
    let names = ProcessNames(
      inducedLoad: model.sample?.facts.inducedLoad ?? [],
      catalog: model.sample?.catalog ?? .standard)
    ForEach(processes) { attributed in
      let process = attributed.process
      let name = names.program(of: process).label
      HStack(spacing: 10) {
        Text(String(process.pid))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .frame(width: 60, alignment: .trailing)
        Text(verbatim: process.isZombie ? "\(name) (zombie)" : name)
          .lineLimit(1)
          .help(name)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(attributed.kind.label)
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(width: 104, alignment: .leading)
        Text(attributed.evidence.label)
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(width: 70, alignment: .leading)
        UsageColumns(cpu: model.cpu(of: process), memory: process.memoryBytes) {
          if attributed.isOrphan {
            Text("Orphan")
              .font(.caption)
              .foregroundStyle(.orange)
          }
        }
      }
      .font(.callout)
    }
  }
}
