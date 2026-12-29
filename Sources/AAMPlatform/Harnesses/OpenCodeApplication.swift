import AAMCore
import Foundation

/// A desktop application of OpenCode that runs.
struct OpenCodeApplication: Hashable {
  /// A person can have one of each, and each keeps what is open in it elsewhere.
  enum Channel: CaseIterable {
    case stable, beta
    /// What those who work on OpenCode use, and what anybody builds without saying more.
    case developers
  }

  /// Nil when nobody can tell.
  let channel: Channel?

  /// What OpenCode calls the main program of a bundle. The last of these is from Nix or from
  /// somebody who built it, and since version 2.6.0 it is in the beta as well.
  private static let programs = ["OpenCode", "OpenCode Dev", "OpenCode Beta", "opencode-desktop"]
  private static let folder = ".app/Contents/MacOS/"

  init(channel: Channel?) { self.channel = channel }

  /// Nil for any other process, also for a helper of the application. What the bundle is called says
  /// nothing about that: Finder calls it `OpenCode 2` for whoever keeps both.
  init?(_ process: ProcessRecord) {
    let (name, path) = (process.name, process.executablePath)
    // Cargo runs the desktop program outside a bundle. Its build profile tells no channel.
    if name == "opencode-desktop", path.hasPrefix("/"),
      path.split(separator: "/").dropLast(2).last == "target"
    {
      channel = nil
      return
    }
    guard Self.programs.contains(name),
      let folder = path.range(of: Self.folder),
      !path[folder.upperBound...].contains("/")
    else { return nil }
    let bundle = path[..<folder.lowerBound].split(separator: "/").last ?? ""
    let words = Set((bundle.split { !$0.isLetter }) + name.split { !$0.isLetter })
    channel =
      if words.contains("Beta") {
        .beta
      } else if words.contains("Dev") {
        .developers
      } else if name != "opencode-desktop" || bundle == "OpenCode" {
        .stable
      } else {
        nil
      }
  }
}

/// What is open in the desktop applications of OpenCode.
struct OpenCodeDesktops {
  private let lists: [OpenCodeApplication.Channel: OpenCodeDesktop]

  init(home: URL) {
    lists = Dictionary(
      uniqueKeysWithValues: OpenCodeApplication.Channel.allCases.map {
        ($0, OpenCodeDesktop(home: home, channel: $0))
      })
  }

  /// The conversations that are open in any of these. Nil when nobody can tell it for one of them,
  /// because every conversation may be open in that one.
  func conversations(in applications: Set<OpenCodeApplication>) -> Set<String>? {
    var open: Set<String> = []
    for application in applications {
      guard let channel = application.channel, let more = lists[channel]?.conversations()
      else { return nil }
      open.formUnion(more)
    }
    return open
  }
}
