import AAMCore
import SwiftUI

/// The lines of one listing.
///
/// A line is known by its place and not by its process, because SwiftUI takes long to move lines
/// around. So whatever a person does with a line is looked up in the very listing it was drawn
/// from.
struct ProcessTable: View {
  @Environment(AppModel.self) private var model
  let processes: ProcessesModel
  let listing: ProcessListing
  let columns: ProcessColumns

  var body: some View {
    ScrollViewReader { proxy in
      table
        .accessibilityIdentifier("processes.table")
        .contextMenu(forSelectionType: ProcessRow.ID.self) { places in
          if let row = row(at: places.first) {
            ProcessMenu(for: row, in: processes, of: model)
          }
        } primaryAction: { places in
          if let row = row(at: places.first) { toggle(row, withAllBelow: false) }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], action: press)
        .background {
          let visibility = columns.visibility
          AppKitAccess { view in
            guard let table = view.nearestTable(withAnyOf: Set(helps.keys)) else { return }
            table.explainHeaders(helps)
            table.fixRowHeights()
            columns.fit(visibility, into: table)
          }
        }
        .overlay { if let nothing = listing.nothing { instead(nothing) } }
        .onChange(of: processes.scroll, initial: true) { _, scroll in
          guard let scroll else { return }
          processes.scrolled()
          // A table that has just appeared does not know yet how high it is.
          Task { proxy.scrollTo(scroll.place, anchor: scroll.isFar ? .center : nil) }
        }
    }
  }

  // MARK: The table

  private var table: some View {
    // A width that is fixed has room for the longest text of its column, and for its title with the
    // arrow. So whatever the window has to spare goes to the names, and they get it back when it was
    // narrow for a while.
    Table(
      listing.rows, selection: selection, sortOrder: order, columnCustomization: columns.binding
    ) {
      TableColumn(title(.name), sortUsing: ProcessOrder(by: .name)) { row in
        ProcessNameCell(row: row, layout: listing.question.layout) { withAllBelow in
          toggle(row, withAllBelow: withAllBelow)
        }
      }
      .width(min: columns.narrowestName, ideal: 240)
      .customizationID(id(.name))
      .disabledCustomizationBehavior(.visibility)
      TableColumn(title(.verdict), sortUsing: ProcessOrder(by: .verdict)) { row in
        VerdictLabel(kind: row.verdict.kind, reason: row.verdict.reason)
      }
      .width(76)
      .customizationID(id(.verdict))
      TableColumn(title(.cpu), sortUsing: ProcessOrder(by: .cpu)) { row in
        ProcessCell(row: row, text: row.cpuText())
      }
      .width(54)
      .alignment(.trailing)
      .customizationID(id(.cpu))
      TableColumn(title(.memory), sortUsing: ProcessOrder(by: .memory)) { row in
        ProcessCell(row: row, text: row.memoryText)
      }
      .width(68)
      .alignment(.trailing)
      .customizationID(id(.memory))
      TableColumn(title(.disk), sortUsing: ProcessOrder(by: .disk)) { row in
        ProcessCell(row: row, text: row.diskText(), help: row.diskHelp())
      }
      .width(60)
      .alignment(.trailing)
      .customizationID(id(.disk))
      TableColumn(title(.idle), sortUsing: ProcessOrder(by: .idle)) { row in
        ProcessCell(row: row, text: row.idleText, help: row.idle.help)
      }
      .width(68)
      .alignment(.trailing)
      .customizationID(id(.idle))
      TableColumn(title(.ports), sortUsing: ProcessOrder(by: .ports)) { row in
        // What is left of a port that is cut in the middle would be taken for another one.
        ProcessCell(row: row, text: row.portsText, help: row.portsText, cut: .tail)
      }
      .width(52)
      .customizationID(id(.ports))
      TableColumn(title(.belongsTo), sortUsing: ProcessOrder(by: .belongsTo)) { row in
        ProcessCell(row: row, text: row.belongsTo, help: row.belongsTo)
      }
      .width(min: 80, ideal: 140)
      .customizationID(id(.belongsTo))
      .defaultVisibility(.hidden)
      TableColumn(title(.pid), sortUsing: ProcessOrder(by: .pid)) { row in
        ProcessCell(row: row, text: "\(row.process.pid)")
      }
      .width(52)
      .alignment(.trailing)
      .customizationID(id(.pid))
      .defaultVisibility(.hidden)
    }
    .alternatingRowBackgrounds(listing.rows.isEmpty ? .disabled : .automatic)
  }

  private func title(_ column: ProcessOrder.Column) -> String { column.title }

  private func id(_ column: ProcessOrder.Column) -> String { column.rawValue }

  /// What the columns are about, by their titles.
  private var helps: [String: String] {
    let layout = listing.question.layout
    return Dictionary(
      uniqueKeysWithValues: ProcessOrder.Column.allCases.compactMap { column in
        column.help(in: layout).map { (column.title, $0) }
      })
  }

  private var order: Binding<[ProcessOrder]> {
    Binding(
      get: { [processes.question.order] },
      set: { if let first = $0.first { processes.question.order = first } })
  }

  /// Lies over the table, which has to stay while a person is still typing: they can go on with the
  /// keys in it.
  private func instead(_ nothing: ProcessListing.Nothing) -> some View {
    ContentUnavailableView {
      Label(nothing.title, systemImage: symbolOfNothing)
    } description: {
      Text(verbatim: nothing.text)
    } actions: {
      if listing.foundElsewhere > 0 {
        Button("Search All Processes") { processes.question.filter = .all }
          .accessibilityIdentifier("processes.search-all")
      }
    }
    .accessibilityIdentifier("processes.nothing")
  }

  private var symbolOfNothing: String {
    if listing.question.isSearching { return "magnifyingglass" }
    return switch listing.question.filter {
    case .all, .mine: MainSection.processes.symbol
    case .canGo: MainSection.cleanup.symbol
    case .slowed: "tortoise"
    }
  }

  // MARK: What a person does with a line

  private func row(at place: Int?) -> ProcessRow? {
    place.flatMap { listing.rows.indices.contains($0) ? listing.rows[$0] : nil }
  }

  private var selection: Binding<ProcessRow.ID?> {
    Binding(
      get: { processes.selection.flatMap(listing.place) },
      set: { processes.select(row(at: $0)?.process) })
  }

  /// Opens and closes with the arrows, as in the Finder.
  private func press(_ press: KeyPress) -> KeyPress.Result {
    guard listing.question.layout == .tree,
      let row = row(at: processes.selection.flatMap(listing.place))
    else { return .ignored }
    let withAllBelow = press.modifiers.contains(.option)
    if press.key == .rightArrow {
      processes.question.open(row, in: listing, withAllBelow: withAllBelow)
    } else if row.branch == .open {
      processes.question.close(row, in: listing, withAllBelow: withAllBelow)
    } else if let parent = listing.row(above: row) {
      processes.go(to: parent)
    }
    return .handled
  }

  private func toggle(_ row: ProcessRow, withAllBelow: Bool) {
    if row.branch == .open {
      processes.question.close(row, in: listing, withAllBelow: withAllBelow)
    } else {
      processes.question.open(row, in: listing, withAllBelow: withAllBelow)
    }
  }
}

/// What a line says in one of its columns.
private struct ProcessCell: View {
  let row: ProcessRow
  let text: String
  var help: String?
  var cut = Text.TruncationMode.middle

  var body: some View {
    Text(verbatim: text)
      .monospacedDigit()
      .foregroundStyle(row.isMatch ? .primary : .secondary)
      .lineLimit(1)
      .truncationMode(cut)
      .help(help ?? "")
  }
}

/// The name of a process, as far to the right as it is below its root, with what opens the line.
private struct ProcessNameCell: View {
  /// Deeper than this nothing would be left for the name.
  private static let deepest = 12

  let row: ProcessRow
  let layout: ProcessLayout
  let toggle: (_ withAllBelow: Bool) -> Void

  var body: some View {
    HStack(spacing: 4) {
      if layout == .tree { triangle }
      Text("\(Text(verbatim: row.name))\(detail)")
        .foregroundStyle(row.isMatch ? .primary : .secondary)
        .lineLimit(1)
        // The end of a long name tells more than its middle, but not when more words follow.
        .truncationMode(row.detail == nil ? .middle : .tail)
        .help(fullName)
        .accessibilityLabel(fullName)
        .accessibilityValue(row.spokenPlace(in: layout) ?? "")
        .accessibilityIdentifier("processes.row.\(row.process.pid)")
      if row.isSlowed { SlowedSign() }
    }
    .padding(.leading, layout == .tree ? CGFloat(min(row.depth, Self.deepest)) * 14 : 0)
  }

  private var triangle: some View {
    Button {
      toggle(NSEvent.modifierFlags.contains(.option))
    } label: {
      Image(systemName: "chevron.right")
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .rotationEffect(row.branch == .open ? .degrees(90) : .zero)
        .frame(width: 12, height: 16)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .opacity(row.branch == .none ? 0 : 1)
    .disabled(row.branch == .none)
    .accessibilityHidden(row.branch == .none)
    .accessibilityLabel(
      row.branch == .open ? "Hide what \(row.name) started" : "Show what \(row.name) started"
    )
    .accessibilityIdentifier("processes.toggle.\(row.process.pid)")
  }

  private var detail: Text {
    row.detail.map { Text(verbatim: " \($0)").foregroundStyle(.secondary) } ?? Text(verbatim: "")
  }

  private var fullName: String {
    [row.name, row.detail].compactMap(\.self).joined(separator: " ")
  }
}
