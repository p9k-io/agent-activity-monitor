/// Tells from where a file lies whether it came with macOS, is part of an application, or neither.
///
/// This and what `ProgramCatalog` adds about a process are the only definition of an application, so
/// names, Attribution and Cleanup agree on it.
public enum SystemPlaces {
  private static let systemFolders = [
    "/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/usr/lib/", "/bin/", "/sbin/",
    "/Library/Apple/",
  ]
  /// What is in there is for everybody to run.
  private static let toolFolders = ["/usr/bin/", "/bin/", "/sbin/"]
  /// Recognises what macOS starts for an application. It is part of what that one does.
  private static let startedForApplications = ProcessClassifier(
    rules: ProcessClassifier.standard.rules.filter {
      [.virtualMachine, .browserContent, .simulator].contains($0.kind)
    })
  /// What Playwright unpacks into the folder of each of its browsers.
  private static let browsersOfPlaywright: [Substring: [String]] = [
    "chromium": ["chrome-mac", "chrome-headless-shell-mac"],
    "firefox": ["firefox/Nightly.app/"],
    "webkit": ["Playwright.app/", "com.apple.WebKit."],
  ]
  /// Where applications keep what a person runs in a terminal.
  private static let foldersForTools: Set<Substring> = ["bin", "sbin", "xbin", "cli-plugins"]
  /// How a folder is called that is something of its own, with files that are there for it alone.
  private static let bundles = [
    ".app", ".appex", ".xpc", ".framework", ".bundle", ".plugin", ".systemextension",
  ]
  /// They stay behind when an application crashes, and must not be taken for it then.
  private static let crashWatchers: Set<String> = ["crashpad_handler", "chrome_crashpad_handler"]

  /// Whether macOS came with the file. A file of the same name elsewhere is somebody else's.
  public static func isPartOfMacOS(_ path: String) -> Bool {
    systemFolders.contains(where: path.hasPrefix)
      // Everything a person installs is there too, under its other name.
      && !path.hasPrefix("/System/Volumes/Data/")
      && !path.containsBytes(of: "/../")
  }

  /// Whether a process is part of an application in one of the folders for applications, as
  /// opposed to one that was built in a Project.
  ///
  /// - Parameter catalog: What it has learned also goes by who has started the process.
  public static func isInstalledApplication(
    _ process: ProcessRecord, home: String?, catalog: ProgramCatalog = .standard
  ) -> Bool {
    guard let application = catalog.application(of: process) else { return false }
    return application.hasPrefix("/Applications/") || isPartOfMacOS(application)
      || home.map { application.hasPrefix($0 + "/Applications/") } ?? false
  }

  /// Whether the file is a browser that a test tool downloaded for itself.
  public static func isTestBrowser(_ path: String) -> Bool {
    path.containsBytes(of: "/ms-playwright/") || path.containsBytes(of: "/puppeteer/")
      || isBrowserOfPlaywright(path)
  }

  /// Whether the file is in a folder that Playwright made for one of its browsers.
  ///
  /// A person can have it keep them anywhere. Their folders are called by the name and the revision
  /// of the browser everywhere, such as `webkit-2215`. A person can call a folder like that too, so
  /// what lies in it has to be what Playwright puts there.
  private static func isBrowserOfPlaywright(_ path: String) -> Bool {
    let parts = path.split(separator: "/")
    return parts.indices.dropLast().contains { index in
      let name = parts[index].split(separator: "-", omittingEmptySubsequences: false)
      // One that was made for a single version of macOS says so: `webkit_mac14_arm64_special`.
      guard name.count == 2, let contents = browsersOfPlaywright[name[0].prefix { $0 != "_" }],
        name[1].count >= 4, name[1].allSatisfy(\.isNumber)
      else { return false }
      return contents.contains(where: path[parts[index + 1].startIndex...].hasPrefix)
    }
  }

  /// The path of the application a file is part of, as far as its path tells. Nil for a command line
  /// tool that only lies in one. Whoever has a process asks for that: what it runs tells more.
  public static func application(of path: String) -> String? {
    ProgramCatalog.standard.application(
      of: ProcessRecord(
        pid: 0, parentPID: 0, groupID: 0, userID: 0, startedAt: .distantPast, executablePath: path,
        arguments: [], workingDirectory: nil, cpuTime: .zero, residentBytes: 0, isZombie: false,
        hasTerminal: false, markers: [:]))
  }

  /// The path of the application a file lies in, whatever it is for: the outermost bundle around it.
  /// The signature of that covers every file in it.
  ///
  /// Nil for what a person would not call an application, although a bundle is around it: a
  /// framework's own program, which is how every Python script runs, a part of macOS outside its
  /// applications, and the browser of a test tool.
  static func application(around path: String) -> String? {
    // Most programs are in no bundle, so that is settled before the path is taken apart.
    guard path.containsBytes(of: ".app/Contents/") else { return nil }
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard var bundle = firstBundle(in: parts, from: 0),
      !parts[..<bundle].contains(where: { $0.hasSuffix(".framework") }), !isTestBrowser(path)
    else { return nil }
    if parts[bundle].hasPrefix("Xcode") {
      // It carries applications of their own, and the developer tools of the whole Mac.
      if let inner = firstBundle(in: parts, from: bundle + 1), parts[inner - 1] == "Applications" {
        bundle = inner
      } else if parts[bundle + 2] == "Developer" {
        return nil
      }
    }
    let application = String(path[..<parts[bundle].endIndex])
    if isPartOfMacOS(path), !application.containsBytes(of: "/System/Applications/") { return nil }
    return application
  }

  /// Whether a file lies where an application keeps its command line tools, or is known to be one.
  static func isAmongTools(_ path: String, of application: String) -> Bool {
    if ProgramCatalog.toolsOfEverybody.contains(path.lastComponent) {
      return !isMainFile(path, of: application)
    }
    let inside = path.dropFirst(application.count + "/Contents/".count)
    let folders = inside.split(separator: "/").dropLast()
    if folders.last.map(foldersForTools.contains) == true {
      return !folders.contains { folder in bundles.contains(where: folder.hasSuffix) }
    }
    return isLinkedTool(path, of: application)
  }

  /// The path of the application a process is the main process of, or of its own file when it
  /// has an icon in the Dock but no bundle. Nil for helpers and command line tools.
  ///
  /// - Parameter catalog: Quicker to ask about the processes it has learned.
  public static func application(
    startedAs process: ProcessRecord, in tree: ProcessTree, catalog: ProgramCatalog = .standard
  ) -> String? {
    let path = process.executablePath
    let application = catalog.application(of: process)
    // It has windows, and maybe unsaved work in them, even when it is only a script.
    if process.isInDock { return application ?? path }
    guard let application, isMainFile(path, of: application) else { return nil }
    let parent = tree.process(process.parentPID).flatMap { catalog.application(of: $0, in: tree) }
    return parent == application ? nil : application
  }

  /// Whether a process is one that macOS runs in the background and starts again when it needs it.
  ///
  /// That launchd is above it is not enough: whatever outlives the one that started it ends up
  /// there too, such as a script in `/bin/bash`.
  ///
  /// - Parameter catalog: Quicker to ask about the processes it has learned.
  public static func isService(
    _ process: ProcessRecord, in tree: ProcessTree, launch: LaunchState?,
    catalog: ProgramCatalog = .standard
  ) -> Bool {
    guard process.parentPID == 1, !process.hasTerminal else { return false }
    // It knows better than any place: people let programs of macOS run for them, too.
    if let item = launch?.item(of: process) { return item.isApple }
    return catalog.facts(about: process).isForMacOS
      && application(startedAs: process, in: tree, catalog: catalog) == nil
  }

  /// Whether macOS has the program of a process for itself: not for everybody to run, and not for
  /// what it does on behalf of an application.
  static func isForMacOS(_ process: ProcessRecord) -> Bool {
    let path = process.executablePath
    return isPartOfMacOS(path) && !toolFolders.contains(where: path.hasPrefix)
      && startedForApplications.kind(of: process) == .other
  }

  /// Whether a path is a folder itself or lies anywhere below it.
  static func lies(_ path: String, in folder: String) -> Bool {
    path == folder || path.hasPrefix(folder + "/")
  }

  /// Whether the file lies where an application keeps the program it starts with.
  static func isMainFile(_ path: String, of application: String) -> Bool {
    let folder = application + "/Contents/MacOS/"
    guard path.hasPrefix(folder) else { return false }
    let file = path.dropFirst(folder.count)
    return !file.contains("/") && !crashWatchers.contains(String(file))
      && !isLinkedTool(path, of: application)
  }

  /// Whether a file is a tool that lies in no folder for tools, and is known by its place.
  private static func isLinkedTool(_ path: String, of application: String) -> Bool {
    let inside = path.dropFirst(application.count + "/Contents/".count)
    return ProgramCatalog.linkedTools[application.lastComponent]?.contains(String(inside)) == true
  }

  /// The name of the bundle that macOS opens or runs by starting this very file: an application, also
  /// one inside another, or a service or an extension of one. Nil for any other file in a bundle.
  static func bundle(startedAs path: String) -> Substring? {
    guard path.containsBytes(of: "/Contents/MacOS/") else { return nil }
    let parts = path.split(separator: "/")
    guard parts.count > 3, parts.dropLast().suffix(2) == ["Contents", "MacOS"],
      !crashWatchers.contains(path.lastComponent)
    else { return nil }
    let bundle = parts[parts.count - 4]
    return [".app", ".xpc", ".appex"].contains(where: bundle.hasSuffix) ? bundle : nil
  }

  /// The first component that is a bundle of an application with something in it. A folder can be
  /// called like one, as `com.example.app` often is.
  private static func firstBundle(in parts: [Substring], from start: Int) -> Int? {
    parts.indices.dropFirst(start).dropLast(2).first {
      parts[$0].hasSuffix(".app") && parts[$0 + 1] == "Contents"
    }
  }
}
