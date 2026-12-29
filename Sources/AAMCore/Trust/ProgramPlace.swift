import Foundation

/// What the folder of a program tells about how it got there.
enum ProgramPlace {
  /// Where macOS runs what a person opens right from a download, in a folder it makes up anew at
  /// every start.
  private static let forDownloads = "/AppTranslocation/"
  private static let temporaryFolders = [
    "/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/", "/var/folders/",
    "/private/var/folders/",
  ]
  /// Where Xcode puts everything it builds, and the applications in a simulator.
  private static let buildFolders = ["/DerivedData/", "/CoreSimulator/Devices/"]
  /// Where Homebrew, MacPorts, Nix, npm and Go put what a person installs with them, and where such
  /// tools keep what they have downloaded or built.
  private static let packageFolders = [
    "/opt/homebrew/", "/usr/local/Cellar/", "/opt/local/", "/nix/store/", "/node_modules/",
    "/go/bin/", "/Library/Caches/", "/.cache/",
  ]
  /// Where Homebrew, MacPorts and Nix put what they have built from its sources, or unpacked after
  /// they had built it elsewhere.
  private static let builtFolders = [
    "/opt/homebrew/Cellar/", "/usr/local/Cellar/", "/opt/local/", "/nix/store/",
  ]
  /// The hidden folders in which tools of developers keep their programs, and people the scripts
  /// that go with their settings.
  private static let toolFolders: Set<Substring> = [
    ".local", ".config", ".nix-profile", ".asdf", ".sdkman", ".venv", ".virtualenvs",
    ".bun", ".cabal", ".cargo", ".composer", ".deno", ".dotnet", ".fnm", ".gem", ".ghcup",
    ".goenv", ".jenv", ".juliaup", ".krew", ".nodenv", ".npm", ".npm-global", ".nuget", ".nvm",
    ".opam", ".pixi", ".pnpm", ".proto", ".pub-cache", ".pyenv", ".rbenv", ".rustup", ".rvm",
    ".rye", ".swiftly", ".volta", ".yarn",
    ".antigravity", ".claude", ".codeium", ".codex", ".cursor", ".gemini", ".hermes", ".openclaw",
    ".opencode", ".t3", ".vscode", ".windsurf",
    ".colima", ".docker", ".lmstudio", ".ollama", ".orbstack", ".rd",
  ]

  /// Whether macOS empties the folder by itself.
  static func isTemporary(_ path: String) -> Bool {
    temporaryFolders.contains(where: path.hasPrefix)
  }

  /// Whether programs end up there that somebody has just built, whatever Project they are for.
  static func isForBuilds(_ path: String) -> Bool {
    isTemporary(path) && !path.containsBytes(of: forDownloads)
      || buildFolders.contains(where: path.containsBytes(of:))
  }

  /// The path without the folder that was made up for this start, so that it is the same at the
  /// next one. Nearly every path has no such folder, and stays as it is.
  static func lasting(_ path: String) -> String {
    guard isTemporary(path), let start = path.range(of: forDownloads)?.upperBound,
      let end = path[start...].firstIndex(of: "/"),
      UUID(uuidString: String(path[start..<end])) != nil
    else { return path }
    return String(path[..<start] + path[end...].dropFirst())
  }

  /// Whether a program without a signature is nothing special there. Nobody signs what is only
  /// being tried out, and package managers do not either.
  static func isSeldomSigned(_ path: String) -> Bool {
    isForBuilds(path) || packageFolders.contains(where: path.containsBytes(of:))
      || isOfTool(hiddenFolders(in: path)) || isPartOfApplication(path)
  }

  /// Whether a package manager has built the program. It leaves the names in it as they are in its
  /// sources, whoever wrote those.
  static func isBuiltByPackageManager(_ path: String) -> Bool {
    builtFolders.contains(where: path.hasPrefix) && !path.containsBytes(of: "/../")
  }

  /// Whether the program lies in a folder a person does not get to see, other than one where tools
  /// of developers keep their programs.
  static func isHidden(_ path: String) -> Bool {
    let folders = hiddenFolders(in: path)
    return !folders.isEmpty && !isOfTool(folders)
  }

  /// Whether it lies in an application and is not what a person opens. The signature of the
  /// application covers everything in it, and when there is none, its own program tells.
  private static func isPartOfApplication(_ path: String) -> Bool {
    guard let application = SystemPlaces.application(around: path) else { return false }
    let folders = path.dropFirst(application.count).split(separator: "/").dropLast()
    return !folders.isEmpty && folders != ["Contents", "MacOS"]
  }

  /// The folders around a program from the outermost one that is hidden on. Those that npm makes
  /// for itself hide nothing.
  private static func hiddenFolders(in path: String) -> ArraySlice<Substring> {
    let folders = path.split(separator: "/").dropLast()
    let first = folders.indices.first { index in
      folders[index].hasPrefix(".")
        && (index == folders.startIndex || folders[index - 1] != "node_modules")
    }
    return first.map { folders[$0...] } ?? []
  }

  private static func isOfTool(_ folders: ArraySlice<Substring>) -> Bool {
    // What else is in there is no program, or one that is only kept until it is needed again.
    if folders.first == ".cache" { return folders.dropFirst().first == "opencode" }
    return folders.first.map(toolFolders.contains) ?? false
  }
}
