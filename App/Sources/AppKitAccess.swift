import AppKit
import SwiftUI

/// Reaches what SwiftUI has made of the views around it, for the few things it has no words for.
struct AppKitAccess: NSViewRepresentable {
  /// Gets a view that stands beside the others. Called again whenever they may have changed.
  let action: (NSView) -> Void

  func makeNSView(context: Context) -> NSView { NSView() }

  func updateNSView(_ view: NSView, context: Context) {
    // The others come to their places only after this one.
    Task { action(view) }
  }
}

extension NSView {
  /// The nearest table with a column of one of these titles.
  func nearestTable(withAnyOf titles: Set<String>) -> NSTableView? {
    var area = superview
    while let current = area {
      if let table = current.table(withAnyOf: titles) { return table }
      area = current.superview
    }
    return nil
  }

  /// A list is a table as well, but one without titles.
  private func table(withAnyOf titles: Set<String>) -> NSTableView? {
    if let table = self as? NSTableView {
      return table.tableColumns.contains { titles.contains($0.title) } ? table : nil
    }
    return subviews.lazy.compactMap { $0.table(withAnyOf: titles) }.first
  }

  /// Gives the search field of the window the name by which it can be found.
  func nameSearchField(_ identifier: String) {
    for case let item as NSSearchToolbarItem in window?.toolbar?.items ?? [] {
      item.searchField.setAccessibilityIdentifier(identifier)
    }
  }
}

extension NSTableView {
  /// Has the headers say what their columns are about.
  ///
  /// - Parameter helps: What to say, by the title of the column.
  func explainHeaders(_ helps: [String: String]) {
    for column in tableColumns { column.headerToolTip = helps[column.title] }
  }

  /// Makes all lines equally high. Otherwise each of them is measured while the table is being
  /// changed, and AppKit warns about that as soon as lines come and go.
  func fixRowHeights() {
    if usesAutomaticRowHeights { usesAutomaticRowHeights = false }
  }
}
