import AAMCore
import AAMPlatform
import SwiftUI

/// Who takes what the Mac has, from the heaviest, and what everybody else comes to. The rows add up
/// to what the tile says.
struct UsageList: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ListHeader()
      if let sample = model.sample, let machine = sample.machine {
        let resource = model.overview.resource
        let list = LoadList(
          of: sample.groups, by: resource, on: machine, slowed: sample.facts.slowed,
          mostlyFreedBy: resource == .memory ? machine.memory.mostlyFreed(by: sample.profiles) : nil
        )
        if let text = list.emptyText, list.rests.isEmpty {
          nothing(text)
        } else {
          rows(of: list, in: sample)
        }
      } else {
        nothing("Measuring…")
      }
    }
  }

  private func nothing(_ title: String) -> some View {
    ContentUnavailableView(title, systemImage: "gauge.with.dots.needle.0percent")
      .frame(maxWidth: .infinity, minHeight: 220)
  }

  /// Each row gets no more than it shows. Between two looks a lot changes that nobody sees, and a row
  /// is drawn again only when something else has come out of it.
  private func rows(of list: LoadList, in sample: Sample) -> some View {
    let profiler = sample.groupProfiler
    return VStack(spacing: 0) {
      ForEach(Array(list.groups.enumerated()), id: \.element.id) { place, group in
        GroupRow(
          id: group.id, title: group.title, profile: profiler.profile(of: group, by: list.resource),
          part: list.part(of: group.amount(of: list.resource)),
          members: model.overview.open.contains(group.id)
            ? list.members(profiler.processes(of: group, by: list.resource)) : nil
        )
        .rowBackground(place)
      }
      if let text = list.emptyText {
        Text(verbatim: text)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .alignedWithGroups()
          .rowBackground(0)
          .accessibilityIdentifier("overview.no-group")
      }
      ForEach(Array(list.rests.enumerated()), id: \.element.id) { place, rest in
        RestRow(rest: rest, part: list.part(of: rest))
          .rowBackground(max(1, list.groups.count) + place)
      }
      if let freed = list.freed {
        Divider()
          .padding(.vertical, 6)
        RestRow(rest: freed, part: list.part(of: freed))
          .rowBackground(0)
      }
    }
    .monospacedDigit()
  }
}

/// What the programs are listed by. New data changes nothing about it.
private struct ListHeader: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var overview = model.overview
    HStack {
      Text("What uses it")
        .font(.headline)
      Spacer()
      Picker("Resource", selection: $overview.resource) {
        ForEach(Resource.allCases, id: \.self) { Text($0.label) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier("overview.resource")
    }
  }
}

extension View {
  /// Leaves the room a `DisclosureGroup` takes around its label, so that the columns of a row
  /// without one stand below the others.
  fileprivate func alignedWithGroups() -> some View {
    padding(.leading, 12).padding(.trailing, 4)
  }

  /// Every other row has a ground of its own, so that the eye finds from the name to the number.
  fileprivate func rowBackground(_ place: Int) -> some View {
    padding(.horizontal, 10)
      .padding(.vertical, 6)
      .background(
        place.isMultiple(of: 2) ? AnyShapeStyle(.clear) : AnyShapeStyle(.quaternary.opacity(0.35)),
        in: .rect(cornerRadius: 8))
  }
}

// MARK: Rows

/// A group with what matters most about it, and its processes when it is open.
private struct GroupRow: View {
  @Environment(AppModel.self) private var model
  let id: LoadGroup.ID
  let title: String
  let profile: GroupProfile
  let part: LoadList.Part
  /// Nil while it is closed.
  let members: GroupMembers?

  private var isOpen: Binding<Bool> {
    Binding(
      get: { model.overview.open.contains(id) },
      set: { if $0 { model.overview.open.insert(id) } else { model.overview.open.remove(id) } })
  }

  var body: some View {
    DisclosureGroup(isExpanded: isOpen) {
      VStack(spacing: 4) {
        ForEach(members?.rows ?? []) { ProcessRow(row: $0) }
        if let more = members?.moreText {
          Button(more, action: showAll)
            .buttonStyle(.link)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("overview.group.more")
        }
      }
      .padding(.top, 6)
      .padding(.leading, 12)
      .alignedWithGroups()
      // Otherwise each of them would have the identifier of the group.
      .accessibilityElement(children: .contain)
    } label: {
      UsageColumns(part: part) {
        VStack(alignment: .leading, spacing: 1) {
          NameLine(name: title, slowness: profile.slowness)
          Text(verbatim: profile.text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(profile.text)
            // The first look knows too little to say whose it is.
            .opacity(profile.verdict == nil ? 0 : 1)
        }
      } verdict: {
        if let verdict = profile.verdict {
          VerdictLabel(kind: verdict.kind, reason: verdict.reason)
        }
      } menu: {
        CleanupMenu(subject: .group(id), title: title, verdict: profile.verdict)
      }
      .contentShape(.rect)
      .onTapGesture { isOpen.wrappedValue.toggle() }
    }
    .accessibilityIdentifier("overview.group")
  }

  /// Programs of one name are found by it. Everything else hangs below its first process.
  private func showAll() {
    guard let group = model.sample?.groups.first(where: { $0.id == id }) else { return }
    switch group.kind {
    case .application, .program: model.showInProcesses(searching: title)
    case .session, .engine, .simulator, .pages, .virtualMachine:
      if let first = group.processes.first { model.showInProcesses(first) }
    }
  }
}

private struct ProcessRow: View {
  let row: GroupMembers.Row

  var body: some View {
    UsageColumns(part: row.part) {
      HStack(spacing: 8) {
        NameLine(name: row.name, slowness: row.isSlowed ? .whole : nil)
        Text(verbatim: "\(row.id.pid)")
          .foregroundStyle(.secondary)
          .fixedSize()
          .help("The number macOS knows the process by")
          .accessibilityLabel(Text(verbatim: "process \(row.id.pid)"))
      }
    } verdict: {
      VerdictLabel(kind: row.verdict.kind, reason: row.verdict.reason)
    } menu: {
      CleanupMenu(
        subject: .process(row.id, withWhatItStarted: true), title: row.name, verdict: row.verdict)
    }
    .font(.callout)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("overview.process")
  }
}

/// What is about no group: everybody else, and what nobody can tell a program for.
private struct RestRow: View {
  @Environment(AppModel.self) private var model
  let rest: LoadList.Rest
  let part: LoadList.Part

  var body: some View {
    UsageColumns(part: part, isRest: true) {
      VStack(alignment: .leading, spacing: 1) {
        if rest.kind == .others {
          Button(rest.title) { model.showInProcesses(searching: "") }
            .buttonStyle(.link)
            .accessibilityIdentifier("overview.more")
        } else {
          Text(verbatim: rest.title)
            // Only what is freed is no part of the sum above it.
            .foregroundStyle(rest.kind == .freed ? .primary : .secondary)
        }
        if let explanation = rest.explanation {
          Text(verbatim: explanation)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    } verdict: {
    } menu: {
    }
    .alignedWithGroups()
    .accessibilityElement(children: .contain)
  }
}

/// The columns of the list, at the same place in every row.
private struct UsageColumns<Name: View, Judgement: View, Menu: View>: View {
  let part: LoadList.Part
  var isRest = false
  @ViewBuilder let name: Name
  @ViewBuilder let verdict: Judgement
  @ViewBuilder let menu: Menu

  var body: some View {
    HStack(spacing: 12) {
      name
        .frame(maxWidth: .infinity, alignment: .leading)
      ZStack { verdict }
        .frame(width: 96, alignment: .leading)
      ZStack {
        if let length = part.length {
          PartBar(length: length, color: isRest ? .secondary : .accentColor)
            .help(part.text)
            .accessibilityElement()
            .accessibilityLabel(part.text)
        }
      }
      .frame(width: 130)
      Text(verbatim: part.amount)
        .foregroundStyle(isRest ? .secondary : .primary)
        .frame(width: 84, alignment: .trailing)
      ZStack { menu }
        .frame(width: 24)
    }
  }
}

extension Sample {
  /// Tells what there is to say about the groups of this look.
  var groupProfiler: GroupProfiler {
    GroupProfiler(
      profiles: profiles, inventory: observation.inventory, findings: findings, now: takenAt)
  }
}
