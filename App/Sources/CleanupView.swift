import AAMCore
import SwiftUI

/// What can be cleaned up and what is up to the person, what the app cleans up by itself, what else
/// is worth a look, and what was cleaned up before.
struct CleanupView: View {
  @Environment(AppModel.self) private var model
  @SceneStorage("cleanup.kept") private var isKeptOpen = false
  // These are kept here, because a row that is scrolled away forgets everything.
  @State private var openRules: Set<CleanupRule> = []
  @State private var switchedOn: [CleanupRule: Date] = [:]
  /// The entry of the journal a notification has led to. It stays marked until the person goes
  /// somewhere else.
  @State private var shownEntry: CleanupRecord.ID?

  var body: some View {
    VStack(spacing: 0) {
      // What was cleaned up before is read before the first look.
      if model.sample != nil { CleanupHeader() }
      if model.sample?.canGo != nil {
        list
      } else {
        // Without this the list would come first and what is in it later. It does not always notice
        // then that a row has become higher.
        ContentUnavailableView(
          "Looking…", systemImage: MainSection.cleanup.symbol,
          description: Text(verbatim: FindingSections.whatShowsUp))
      }
    }
    .onChange(of: model.settings.cleanupRules.enabled) { old, new in
      for rule in new.subtracting(old) { switchedOn[rule] = model.mac.now() }
    }
  }

  private var list: some View {
    ScrollViewReader { reader in
      List {
        FindingSections(isKeptOpen: $isKeptOpen)
        CleanupRulesSection(open: $openRules, switchedOn: switchedOn)
        OdditySections()
        JournalSection(shown: shownEntry)
      }
      .task(id: foundEntry) {
        guard let entry = foundEntry else { return }
        shownEntry = entry
        // The list has no rows yet when the click has opened the section.
        try? await Task.sleep(for: .milliseconds(100))
        reader.scrollTo(entry, anchor: .center)
        if model.wantedEntry == entry { model.wantedEntry = nil }
      }
    }
  }

  /// The entry a person wants to see, once it is in the journal and the rows above are up to date.
  /// In a window nobody has seen for a while they are about to change, and would push it away.
  private var foundEntry: CleanupRecord.ID? {
    guard !model.isBehind else { return nil }
    return model.wantedEntry.flatMap { wanted in
      model.journal.contains { $0.id == wanted } ? wanted : nil
    }
  }
}

/// What the Cleanups of the last days came to, and the button for everything that can go.
private struct CleanupHeader: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: headline)
          .font(.title2)
          .fontWeight(.semibold)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("cleanup.headline")
        if let detail {
          Text(verbatim: detail)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("cleanup.last")
        }
      }
      .monospacedDigit()
      Spacer()
      Button("Clean Up All…") {
        model.propose(.findings(model.canGo.map { FindingReference($0) }))
      }
      .buttonStyle(.borderedProminent)
      .disabled(model.canGo.isEmpty)
      .accessibilityIdentifier("cleanup.clean-up-all")
    }
    // Above the rows of the list.
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
    // As high with one line as with two, so that nothing moves when the second one comes.
    .frame(minHeight: 68)
  }

  private var headline: String {
    guard model.cannotRemember == nil else { return "What was cleaned up is not known" }
    return model.cleanedUpLately.headline
  }

  private var detail: String? {
    guard model.cannotRemember == nil else { return "The app cannot open its data." }
    return model.cleanedUpLately.detail(last: model.journal.first, now: model.now)
  }
}

// MARK: Findings

/// What can go and what is up to the person. Both are there when they are empty as well.
private struct FindingSections: View {
  static let whatShowsUp = "Idle Sessions, leftovers and forgotten load show up here."

  @Environment(AppModel.self) private var model
  @Binding var isKeptOpen: Bool

  var body: some View {
    if let list = model.cleanupList {
      Section {
        ForEach(list.canGo) { FindingRow(row: $0) }
        if list.canGo.isEmpty {
          CleanupRowText(title: "Nothing can go right now", detail: Self.whatShowsUp)
            .foregroundStyle(.secondary)
            .padding(.vertical, 2)
        }
      } header: {
        Text(
          verbatim: list.canGo.isEmpty
            ? "Can go now" : "Can go now · \(Format.memory(model.canGoBytes))"
        )
        .monospacedDigit()
      }
      Section("Your call") {
        ForEach(list.yourCall) { FindingRow(row: $0) }
        if list.yourCall.isEmpty {
          Text("Nothing needs your decision")
            .foregroundStyle(.secondary)
            .padding(.vertical, 2)
        }
        if !list.kept.isEmpty {
          OpeningButton(title: "Kept: \(list.kept.count)", isOpen: isKeptOpen) {
            isKeptOpen.toggle()
          }
          .padding(.vertical, 2)
          .accessibilityIdentifier("cleanup.kept")
          if isKeptOpen { ForEach(list.kept) { KeptRow(thing: $0) } }
        }
      }
    }
  }
}

private struct FindingRow: View {
  @Environment(AppModel.self) private var model
  let row: CleanupList.Row

  private var finding: StaleFinding { row.finding }

  var body: some View {
    HStack(spacing: 12) {
      CleanupRowText(title: finding.title, detail: row.detail)
      CleanupRowMemory(memory: row.memory)
      HStack(spacing: 12) {
        if finding.canCleanUp {
          Button("Clean Up…") { model.propose(.findings([FindingReference(finding)])) }
            .buttonStyle(.link)
            .accessibilityLabel("Clean up \(finding.title)")
            .accessibilityIdentifier("cleanup.clean-up")
          FindingMenu(finding: finding)
        } else {
          Text("Cannot be cleaned up")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }
      .frame(width: 124, alignment: .trailing)
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("cleanup.finding")
  }
}

/// The button at the end of a row with what else a person can do about a finding.
private struct FindingMenu: View {
  @Environment(AppModel.self) private var model
  let finding: StaleFinding

  var body: some View {
    Menu {
      ChoiceItem(choice: CleanupChoices.Choice("Keep", obstacle: model.cannotRemember)) {
        model.keep(finding)
      }
      .help("Rules, reminders and Clean Up All leave it alone for as long as any of it runs.")
      .accessibilityIdentifier("cleanup.keep")
    } label: {
      // The words are here and not in a modifier of the menu, which forgets them with new data.
      Label("Actions for \(finding.title)", systemImage: "ellipsis")
        .labelStyle(.iconOnly)
        .frame(width: 20, height: 16)
        .contentShape(.rect)
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .menuIndicator(.hidden)
    .fixedSize()
    .help("What else you can do about it")
    .accessibilityIdentifier("cleanup.menu")
  }
}

/// Something a person has chosen to keep.
private struct KeptRow: View {
  @Environment(AppModel.self) private var model
  let thing: CleanupList.KeptThing

  var body: some View {
    HStack(spacing: 12) {
      CleanupRowText(title: thing.name, detail: thing.detail)
      CleanupRowMemory(memory: thing.memory)
      Button("Stop Keeping") { model.stopKeeping(Set(thing.processes)) }
        .buttonStyle(.link)
        .accessibilityLabel("Stop keeping \(thing.name)")
        .accessibilityIdentifier("cleanup.stop-keeping")
        .frame(width: 124, alignment: .trailing)
    }
    .padding(.leading, OpeningButton.indent)
    .padding(.vertical, 2)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("cleanup.kept.thing")
  }
}

// MARK: Parts of a row

/// What a row of the section is about, and what there is to know about it. Both are whole for whoever
/// points at them.
struct CleanupRowText: View {
  let title: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(verbatim: title)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(title)
      Text(verbatim: detail)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .help(detail)
    }
    .monospacedDigit()
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct CleanupRowMemory: View {
  let memory: String

  var body: some View {
    Text(verbatim: memory)
      .monospacedDigit()
      .frame(width: 76, alignment: .trailing)
  }
}

/// Opens and closes a part of the list.
///
/// A `DisclosureGroup` within a row of a list has no triangle. As a row of its own it makes an
/// outline of the whole list, so that every other row moves to the side when it comes or goes.
struct OpeningButton: View {
  /// How far its words are from its edge. What it opens begins there as well.
  static let indent: CGFloat = 16

  let title: String
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    Button(action: toggle) {
      HStack(spacing: 0) {
        Image(systemName: "chevron.right")
          .font(.caption2.weight(.semibold))
          .rotationEffect(isOpen ? .degrees(90) : .zero)
          .frame(width: Self.indent, alignment: .leading)
          .accessibilityHidden(true)
        Text(verbatim: title)
          .monospacedDigit()
      }
      .foregroundStyle(.secondary)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityValue(isOpen ? "expanded" : "collapsed")
  }
}
