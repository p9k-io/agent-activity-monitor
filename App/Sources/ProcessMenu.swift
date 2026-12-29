import AAMCore
import AAMPlatform
import SwiftUI

/// Everything a person can do about the process of a line, as it is when they open the menu.
///
/// Make one only then. SwiftUI keeps every menu that was ever open, and asks it again when something
/// changes that it has read. So everything is worked out as it is made, and it reads nothing itself:
/// otherwise each look would work out a proposal for each menu a person has opened so far.
struct ProcessMenu: View {
  @Environment(AppModel.self) private var model
  private let row: ProcessRow
  private let profile: ProcessProfile?
  private let place: HostPlace?
  private let whole: CleanupChoices?
  private let endOnlyThis: CleanupChoices.Choice?

  init(for row: ProcessRow, in processes: ProcessesModel, of model: AppModel) {
    self.row = row
    profile = processes.profile(of: row.process)
    place = profile.flatMap(model.place)
    let choices = profile.flatMap(model.choices)
    // What has to stay is grey here, with the reason.
    whole = choices?.whole ?? model.choices(for: Self.whole(of: row), verdict: row.verdict)
    endOnlyThis = choices?.endOnlyThis
  }

  var body: some View {
    CleanupItems(subject: Self.whole(of: row), title: row.name, choices: whole)
    if let endOnlyThis {
      ChoiceItem(choice: endOnlyThis) {
        model.propose(.process(row.process, withWhatItStarted: false))
      }
      .accessibilityIdentifier("processes.menu.end-only-this")
    }
    Divider()
    if let profile { ProcessPlaces(profile: profile, place: place) }
  }

  private static func whole(of row: ProcessRow) -> CleanupSubject {
    .process(row.process, withWhatItStarted: true)
  }
}

/// Where a person can go from a process, for any menu.
struct ProcessPlaces: View {
  @Environment(AppModel.self) private var model
  let profile: ProcessProfile
  /// Where its terminal is. Nil when it has none, or when nobody could tell.
  let place: HostPlace?

  var body: some View {
    let file = profile.process.executablePath
    // Of some processes only the name is known.
    if file.hasPrefix("/") {
      Button("Show in Finder") { model.mac.elsewhere.showInFinder(file) }
        .accessibilityIdentifier("processes.menu.finder")
    }
    if let place {
      Button("Show in \(place.host)") { model.show(place) }
        .accessibilityIdentifier("processes.menu.host")
    }
    Button("Copy PID") { Pasteboard.copy("\(profile.process.pid)") }
      .accessibilityIdentifier("processes.menu.copy-pid")
  }
}
