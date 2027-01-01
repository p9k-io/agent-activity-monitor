import AAMCore
import SwiftUI

/// How far apart things are in the dialog.
enum CleanupSpacing {
  static let parts: CGFloat = 14
  static let sentences: CGFloat = 8
  /// Between what stays in view and the line that shows up below it.
  static let line: CGFloat = 6
}

/// A dialog whose beginning and end stay in view. What is between them scrolls when there is not
/// enough room for all of it.
struct CleanupSheetLayout<Head: View, Middle: View, Foot: View>: View {
  private static var margin: CGFloat { 20 }

  @ViewBuilder let head: Head
  @ViewBuilder let middle: Middle
  @ViewBuilder let foot: Foot

  @State private var mostHeight = DialogWindow.mostHeight
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var didFlash = false
  /// Whether some of the middle is out of sight above.
  @State private var isScrolled = false

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: CleanupSpacing.parts) { head }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.horizontal, .top], Self.margin)
        .padding(.bottom, CleanupSpacing.line)
        // Not one line of what matters most is left out to make room for the rest.
        .fixedSize(horizontal: false, vertical: true)
      Group(subviews: middle) { parts in
        if parts.isEmpty {
          Color.clear.frame(height: CleanupSpacing.parts - CleanupSpacing.line)
        } else {
          scrolling(parts)
        }
      }
      Divider()
        .padding(.horizontal, Self.margin)
      foot
        .padding(Self.margin)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(width: 600)
    .frame(maxHeight: mostHeight)
    // As high as all of it, up to that.
    .fixedSize(horizontal: false, vertical: true)
    .onReceive(DialogWindow.resized) { _ in mostHeight = DialogWindow.mostHeight }
  }

  private func scrolling(_ parts: some View) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: CleanupSpacing.parts) { parts }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.margin)
        .padding(.top, CleanupSpacing.parts - CleanupSpacing.line)
        .padding(.bottom, CleanupSpacing.parts)
    }
    .scrollBounceBehavior(.basedOnSize)
    // On appearance the sheet can still be measuring its contents.
    .scrollIndicatorsFlash(trigger: didFlash)
    .onScrollGeometryChange(for: Bool.self) {
      $0.containerSize.height > 0 && $0.contentSize.height > $0.containerSize.height
    } action: { _, overflows in
      if overflows && !reduceMotion { didFlash = true }
    }
    .onScrollGeometryChange(for: Bool.self) {
      $0.contentOffset.y + $0.contentInsets.top > 0.5
    } action: {
      isScrolled = $1
    }
    .overlay(alignment: .top) {
      if isScrolled { Divider() }
    }
  }
}

/// The window the dialog belongs to. A person can make it smaller while the dialog is open.
private enum DialogWindow {
  static var resized: NotificationCenter.Publisher {
    NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)
  }

  /// Nothing of the dialog may be outside of it, and it is at least 600 points high.
  static var mostHeight: CGFloat {
    let window = NSApp.windows.first { $0.identifier?.rawValue == MainWindow.id }
    return min(max(560, (window?.frame.height ?? 0) - 80), 800)
  }
}

/// The heading of a part of the dialog.
struct CleanupHeading: View {
  let text: String

  init(_ text: String) { self.text = text }

  var body: some View {
    Text(verbatim: text)
      .font(.headline)
      .accessibilityAddTraits(.isHeader)
  }
}

/// The commands that reopen Sessions, before they end and afterwards.
struct ResumeCommands: View {
  let commands: [CleanupProposal.Resume]
  /// Whether it is said which Session each of them reopens.
  let hasTitles: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      CleanupHeading(commands.count == 1 ? "To reopen it later" : "To reopen them later")
      ForEach(commands) { resume in
        VStack(alignment: .leading, spacing: 0) {
          if hasTitles {
            Text(verbatim: resume.title)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .help(resume.title)
          }
          CommandRow(
            command: resume.command,
            label: hasTitles
              ? "Copy Resume Command of \(resume.title)" : "Copy Resume Command",
            identifier: "cleanup.copy-resume"
          )
          .help(resume.command)
        }
      }
      Text(Session.lostWhenClosed)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }
}
