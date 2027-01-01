import AAMCore
import AAMPlatform
import SwiftUI

/// The button at the end of a row with everything a person can do about it. What is not possible is
/// there as well, with the reason.
struct CleanupMenu: View {
  /// What ends or slows down.
  let subject: CleanupSubject
  /// What it is called. Whoever has to choose among several things of one name looks for it by that.
  let title: String
  /// The one that is on show with it.
  var verdict: Verdict?

  var body: some View {
    Menu {
      Items(menu: self)
    } label: {
      // The words are here and not in a modifier of the menu, which forgets them with new data.
      Label("Actions for \(title)", systemImage: "ellipsis")
        .labelStyle(.iconOnly)
        .frame(width: 20, height: 16)
        .contentShape(.rect)
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .menuIndicator(.hidden)
    .fixedSize()
    .help("What you can do about it")
    .accessibilityIdentifier("cleanup.menu")
  }

  /// A view of its own, so that what it offers is worked out when somebody opens it.
  private struct Items: View {
    @Environment(AppModel.self) private var model
    let menu: CleanupMenu

    var body: some View {
      let choices = model.choicesNow(for: menu.subject, verdict: menu.verdict)
      if let process = choices?.shown {
        Button("Show in Processes") {
          model.showInProcesses(process)
          model.openWindow()
        }
        .accessibilityIdentifier("cleanup.menu.show")
      }
      CleanupItems(subject: menu.subject, title: menu.title, choices: choices)
    }
  }
}

/// Knows when a person opens a menu of the app, and when it has closed.
@Observable
final class MenuOpenings {
  /// How often one was opened.
  ///
  /// SwiftUI keeps the items of a menu that was open once for as long as its row is there. If they
  /// went by every look, a few such menus would cost more than the look itself. So they go by this.
  private(set) var count = 0
  /// Whether what is on show has to stay as it is.
  var holdsRows: Bool { menu.holds(at: .now) }
  /// Called when it may change again.
  @ObservationIgnored var whenOver: () -> Void = {}

  @ObservationIgnored private var menu = OpenMenu()

  init() {
    observe(NSMenu.didBeginTrackingNotification) { menus in
      menus.menu.opened(at: .now)
      menus.count += 1
    }
    observe(NSMenu.didEndTrackingNotification) { menus in
      menus.menu.closed(at: .now)
      Task {
        try? await Task.sleep(for: OpenMenu.settling)
        // Another one can be open by now.
        if !menus.holdsRows { menus.whenOver() }
      }
    }
  }

  private func observe(
    _ name: Notification.Name, _ action: @escaping @MainActor (MenuOpenings) -> Void
  ) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
      [weak self] _ in
      MainActor.assumeIsolated { if let self { action(self) } }
    }
  }
}

/// What ends something, slows it down or gives it its full speed back, for any menu.
struct CleanupItems: View {
  @Environment(AppModel.self) private var model
  let subject: CleanupSubject
  let title: String
  /// Nil before the first look.
  let choices: CleanupChoices?

  var body: some View {
    if choices?.isSeveralThings == true {
      Button("Choose in Processes…") {
        model.showInProcesses(searching: title)
        model.openWindow()
      }
      .accessibilityIdentifier("cleanup.menu.choose")
    }
    if let end = choices?.end {
      ChoiceItem(choice: end) { model.propose(subject) }
        .accessibilityIdentifier("cleanup.menu.end")
    }
    if let slowed = choices?.slowed, !slowed.isEmpty {
      Button("Full Speed") { model.giveFullSpeed(to: slowed) }
        .help(CleanupChoices.fullSpeedHelp)
        .accessibilityIdentifier("cleanup.menu.full-speed")
    }
    // Of a group that is slow in part, the rest can be slowed down as well.
    if let slowDown = choices?.slowDown {
      ChoiceItem(choice: slowDown) { model.slowDown(subject) }
        .help(CleanupChoices.slowDownHelp)
        .accessibilityIdentifier("cleanup.menu.slow-down")
    }
  }
}

/// A menu item for something a person can choose. When they cannot, it is grey and says why.
struct ChoiceItem: View {
  let choice: CleanupChoices.Choice
  let action: () -> Void

  var body: some View {
    Button(action: action) { Text(words) }
      .disabled(choice.obstacle != nil)
  }

  /// macOS shows no help for a grey item, and its subtitle is too pale to read. A part of the title
  /// keeps its colour, but not when that is one of the colours for text: those are made pale as well.
  private var words: AttributedString {
    var words = AttributedString(choice.title)
    guard choice.obstacle != nil else { return words }
    var reason = AttributedString("\n" + choice.obstacleLines.joined(separator: "\n"))
    reason.font = .subheadline
    reason.foregroundColor = .gray.mix(with: .primary, by: 0.4)
    words.append(reason)
    return words
  }
}
