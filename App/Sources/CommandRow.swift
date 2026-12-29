import AppKit
import SwiftUI

/// A command for a person to copy. The app never runs it.
struct CommandRow: View {
  let command: String
  /// What the button copies, for whoever cannot see the command.
  let label: String
  let identifier: String

  var body: some View {
    HStack {
      Text(verbatim: command)
        .font(.system(.callout, design: .monospaced))
        .lineLimit(1)
        .truncationMode(.middle)
        .textSelection(.enabled)
      Spacer()
      Button("Copy") { Pasteboard.copy(command) }
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
  }
}

/// The system clipboard.
enum Pasteboard {
  static func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}
