import AAMCore
import SwiftUI

/// Background items that fail, and what else a person may want to look at. Neither part is there when
/// it has nothing to show.
struct OdditySections: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let list = model.oddityList
    if !list.failing.isEmpty {
      Section("Background items whose last run failed") {
        ForEach(list.failing) { OddityRow(row: $0) }
      }
    }
    if !list.worthLooking.isEmpty {
      Section("Worth a look") {
        ForEach(list.worthLooking) { OddityRow(row: $0) }
      }
    }
  }
}

private struct OddityRow: View {
  @Environment(AppModel.self) private var model
  let row: OddityList.Row

  var body: some View {
    HStack(spacing: 12) {
      CleanupRowText(title: row.oddity.subject, detail: row.oddity.explanation)
      if row.oddity.kind == .failing, let command = row.stopCommand {
        CopyCommandButton(command: command)
      }
      if let help = row.fineHelp {
        // The help is on what is around the button, so that it shows for a grey one as well.
        HStack {
          Button("This Is Fine") { model.dismiss(row.oddity) }
            .disabled(model.cannotRemember != nil)
            .accessibilityHint(model.cannotRemember ?? help)
            .accessibilityIdentifier("oddity.fine")
        }
        .help(model.cannotRemember ?? help)
      }
      if let file = row.file {
        Button("Show in Finder") { model.mac.elsewhere.showInFinder(file) }
          .help(file)
          .accessibilityIdentifier("oddity.show")
      }
    }
    .buttonStyle(.link)
    .padding(.vertical, 2)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("oddity")
  }
}

/// Copies the command that switches a background item off, and says so for a moment: nothing else
/// tells whether a click has done something.
private struct CopyCommandButton: View {
  let command: String
  @State private var copies = 0
  @State private var hasCopied = false

  var body: some View {
    Button {
      Pasteboard.copy(command)
      copies += 1
    } label: {
      // Both take up their room, so that nothing beside the button moves.
      ZStack(alignment: .trailing) {
        Text("Copy Command to Switch It Off").opacity(hasCopied ? 0 : 1)
        Text("Copied").opacity(hasCopied ? 1 : 0)
      }
    }
    .help(command)
    .accessibilityLabel(hasCopied ? "Copied" : "Copy Command to Switch It Off")
    .accessibilityIdentifier("oddity.copy")
    .task(id: copies) {
      guard copies > 0 else { return }
      hasCopied = true
      try? await Task.sleep(for: .seconds(2))
      // Another click has begun its own two seconds.
      if !Task.isCancelled { hasCopied = false }
    }
  }
}
