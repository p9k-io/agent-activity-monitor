import AAMCore
import SwiftUI

/// The ports, each with who holds it. A click on a line leads to the process in the section
/// Processes, and so does Return. The arrow keys only choose a line.
struct PortTable: View {
  @Environment(AppModel.self) private var model
  let ports: PortsModel
  let listing: PortListing

  var body: some View {
    table
      .accessibilityIdentifier("ports.table")
      .contextMenu(forSelectionType: PortRow.ID.self) { _ in
      } primaryAction: { chosen in
        go(to: chosen.first)
      }
      .background {
        AppKitAccess {
          $0.nearestTable(withAnyOf: Set(PortOrder.Column.allCases.map(\.title)))?.fixRowHeights()
        }
      }
      .overlay { if let nothing = listing.nothing { instead(nothing) } }
  }

  // MARK: The table

  private var table: some View {
    // A width that is fixed has room for the longest text of its column. So whatever the window has
    // to spare goes to the names, and they get it back when it was narrow for a while.
    Table(of: PortRow.self, selection: selection, sortOrder: order) {
      TableColumn(title(.port), sortUsing: PortOrder(by: .port)) { row in
        cell(of: row) { PortText(text: "\(row.id.port)").fontWeight(.semibold) }
      }
      .width(56)
      TableColumn(title(.program), sortUsing: PortOrder(by: .program)) { row in
        cell(of: row) { PortHolder(row: row) { go(to: row.id) } }
      }
      .width(min: 140, ideal: 240)
      TableColumn(title(.belongsTo), sortUsing: PortOrder(by: .belongsTo)) { row in
        cell(of: row) {
          PortText(text: row.belongsToText, help: row.belongsTo).foregroundStyle(.secondary)
        }
      }
      .width(min: 100, ideal: 180)
      TableColumn(title(.reach), sortUsing: PortOrder(by: .reach)) { row in
        cell(of: row) { ReachLabel(reach: row.reach) }
      }
      .width(84)
      TableColumn(title(.connected), sortUsing: PortOrder(by: .connected)) { row in
        cell(of: row, .trailing) { PortText(text: row.clientsText) }
      }
      .width(74)
      .alignment(.trailing)
      TableColumn(title(.idle), sortUsing: PortOrder(by: .idle)) { row in
        cell(of: row, .trailing) { PortText(text: row.idleText, help: row.idle.help) }
      }
      .width(68)
      .alignment(.trailing)
      TableColumn(title(.pid), sortUsing: PortOrder(by: .pid)) { row in
        cell(of: row, .trailing) { PortText(text: "\(row.id.pid)") }
      }
      .width(56)
      .alignment(.trailing)
      TableColumn("") { row in
        EndButton(row: row) { end(row) }
      }
      .width(40)
      .alignment(.trailing)
    } rows: {
      ForEach(listing.rows) { row in
        // A line that leads nowhere should not look as if a click on it did something.
        TableRow(row).selectionDisabled(row.process == nil)
      }
    }
    .alternatingRowBackgrounds(listing.rows.isEmpty ? .disabled : .automatic)
  }

  private func title(_ column: PortOrder.Column) -> String { column.title }

  private var order: Binding<[PortOrder]> {
    Binding(get: { [ports.order] }, set: { if let first = $0.first { ports.order = first } })
  }

  /// Lies over the table, which has to stay while a person is still typing: they can go on with the
  /// keys in it.
  private func instead(_ nothing: PortListing.Nothing) -> some View {
    ContentUnavailableView {
      Label(
        nothing.title,
        systemImage: nothing.isFailedSearch ? "magnifyingglass" : MainSection.ports.symbol)
    } description: {
      if let text = nothing.text { Text(verbatim: text) }
    }
    .accessibilityIdentifier("ports.nothing")
  }

  // MARK: Choosing a line

  private var selection: Binding<PortRow.ID?> {
    Binding(
      get: { ports.selection },
      set: { chosen in
        ports.selection = chosen
        // The arrow keys come here as well, and they are to leave a person where they are.
        if isClick { go(to: chosen) }
      })
  }

  /// Whether a click is being dealt with. It stays the last event until another one comes, and
  /// VoiceOver chooses a line without any, so an old one says nothing.
  private var isClick: Bool {
    guard let event = NSApp.currentEvent else { return false }
    return [.leftMouseDown, .leftMouseUp].contains(event.type)
      && ProcessInfo.processInfo.systemUptime - event.timestamp < 1
  }

  private func cell(
    of row: PortRow, _ alignment: Alignment = .leading, @ViewBuilder content: () -> some View
  ) -> some View {
    content()
      .modifier(WholeCell(alignment: alignment))
      .pointerStyle(row.process == nil ? nil : .link)
      // The table does not say when a person clicks the line they have chosen with the keys.
      .onTapGesture { if ports.selection == row.id { go(to: row.id) } }
  }

  // MARK: What a person does with a line

  private func end(_ row: PortRow) {
    guard let process = row.process else { return }
    model.propose(.process(process, withWhatItStarted: true))
  }

  private func go(to line: PortRow.ID?) {
    guard let process = listing.rows.first(where: { $0.id == line })?.process else { return }
    SecondClick.ignore()
    model.showInProcesses(process)
  }
}

/// Whoever clicks a line twice has gone away with the first click, and the second one would do
/// something with whatever has come to stand under the pointer.
private enum SecondClick {
  static func ignore() {
    let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) {
      $0.clickCount > 1 ? nil : $0
    }
    Task {
      try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
      if let monitor { NSEvent.removeMonitor(monitor) }
    }
  }
}

// MARK: What a line says

// None of these asks the environment for the model. SwiftUI draws the cells of a line once more after
// it has taken the line away, without what was put into the environment, and the app would crash.

/// Takes a click wherever in the cell it is.
private struct WholeCell: ViewModifier {
  let alignment: Alignment

  func body(content: Content) -> some View {
    content
      .frame(maxWidth: .infinity, alignment: alignment)
      // A cell is a little higher than what is in it.
      .contentShape(Rectangle().inset(by: -4))
  }
}

private struct PortText: View {
  let text: String
  var help: String?

  var body: some View {
    Text(verbatim: text)
      .monospacedDigit()
      .lineLimit(1)
      .truncationMode(.middle)
      .help(help ?? "")
  }
}

/// The name of the program that holds the port, with the part of it in grey.
private struct PortHolder: View {
  let row: PortRow
  let go: () -> Void

  var body: some View {
    HStack(spacing: 5) {
      if row.process == nil {
        name
      } else {
        name
          .accessibilityAddTraits(.isButton)
          .accessibilityHint("Shows it in Processes")
          .accessibilityAction(.default, go)
      }
      if row.isSlowed { SlowedSign() }
    }
  }

  private var name: some View {
    Text("\(Text(verbatim: row.name))\(part)")
      .lineLimit(1)
      // The end of a long name tells more than its middle, but not when more words follow.
      .truncationMode(row.part == nil ? .middle : .tail)
      .help(row.fullName)
      .accessibilityLabel(row.fullName)
      .accessibilityIdentifier(
        "ports.row.\(row.id.port).\(row.id.pid)" + (row.id.isForeign ? ".foreign" : ""))
  }

  private var part: Text {
    row.part.map { Text(verbatim: " \($0)").foregroundStyle(.secondary) } ?? Text(verbatim: "")
  }
}

/// From where somebody can connect. The symbol tells the two apart as well as the colour does.
private struct ReachLabel: View {
  private static let help =
    "Anyone on the same network can connect to it, unless the firewall or a password stops them."

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.backgroundProminence) private var prominence
  let reach: Reach

  var body: some View {
    switch reach {
    case .thisMac: PortText(text: reach.label)
    case .network:
      HStack(spacing: 4) {
        Image(systemName: "network")
        Text(verbatim: reach.label)
      }
      .lineLimit(1)
      .foregroundStyle(ink)
      .help(Self.help)
      .accessibilityElement()
      .accessibilityLabel(reach.label)
      .accessibilityHint(Self.help)
    }
  }

  /// On the line a person has chosen, orange can get lost in the accent colour of the system.
  private var ink: Color {
    prominence == .increased ? .white : .reachable(in: colorScheme)
  }
}

/// Asks about ending the process. It is grey for one that has to stay, and says why.
private struct EndButton: View {
  let row: PortRow
  let end: () -> Void

  var body: some View {
    if row.ending != .notOffered {
      // The help is on what is around the button, so that it shows for a grey one as well.
      HStack {
        Button(action: end) { Text("End…").modifier(WholeCell(alignment: .trailing)) }
          .buttonStyle(.link)
          .disabled(row.ending != .possible)
          .accessibilityLabel("End \(row.fullName)")
          .accessibilityHint(help)
          .accessibilityIdentifier("ports.end.\(row.id.port).\(row.id.pid)")
      }
      .overlay { if row.ending != .possible { ClickStopper() } }
      .help(help)
    }
  }

  private var help: String {
    if case .refused(let reason) = row.ending { return reason }
    return "End \(row.fullName). You see first what ends with it."
  }
}

/// Keeps a click on a grey button from the line, which would lead a person away.
private struct ClickStopper: View {
  var body: some View {
    Button {
    } label: {
      Color.clear.contentShape(.rect)
    }
    .buttonStyle(.plain)
    .focusable(false)
    .accessibilityHidden(true)
  }
}
