import AAMCore
import Foundation

/// What the files a virtual machine holds open tell about the tool it belongs to.
struct MachineImage: Sendable, Equatable {
  /// The tool, by the name a person knows it by.
  let tool: String
  /// The folder in which Lima keeps this machine and nothing else. Nil with other tools.
  private(set) var folder: String?
  /// The command that stops this machine and no other, the way its tool does.
  private(set) var stopCommand: String?

  /// Text in the path of a disk image, and the tool it gives away.
  private static let places: [(text: String, tool: String)] = [
    ("com.docker.docker", "Docker Desktop"),
    ("/containers/podman/", "Podman"),
    ("/OrbStack/", "OrbStack"),
    ("/com.utmapp.UTM/", "UTM"),
  ]

  /// Whether a file gives away the tool.
  static func isTelling(_ path: String) -> Bool {
    places.contains { path.contains($0.text) } || folder(ofLima: path) != nil
  }

  /// - Parameters:
  ///   - files: The first one that tells decides, because a machine opens its own disks before
  ///     anything a person shares with it.
  ///   - home: The person's home folder, where a tool looks for its machines by itself.
  init?(files: [String], home: String) {
    guard let telling = files.first(where: Self.isTelling) else { return nil }
    if let place = Self.places.first(where: { telling.contains($0.text) }) {
      tool = place.tool
      if tool == "Podman" { stopCommand = Self.stopCommand(ofPodman: files) }
      return
    }
    // Colima has its machines from Lima. It calls the folder of one `colima`, or
    // `colima-<profile>`, and people keep both wherever they like.
    guard let folder = Self.folder(ofLima: telling) else { return nil }
    let (place, name) = Self.split(folder)
    let isColima = name == "colima" || name.hasPrefix("colima-")
    tool = isColima ? "Colima" : "Lima"
    self.folder = folder
    let (above, folderOfAll) = Self.split(place)
    stopCommand =
      isColima && folderOfAll == "_lima"
      ? Self.stopCommand(ofColima: name, in: above, home: home)
      : Self.stopCommand(ofLima: name, in: place, home: home)
  }

  /// The folder of a machine of Lima, which starts from an image with this name in there.
  private static func folder(ofLima path: String) -> String? {
    let (folder, name) = split(path)
    return name == "cidata.iso" && folder != "/" ? folder : nil
  }

  private static func stopCommand(ofColima name: String, in place: String, home: String) -> String?
  {
    guard let setting = setting("COLIMA_HOME", to: place, unless: home + "/.colima") else {
      return nil
    }
    guard name != "colima" else { return setting + "colima stop" }
    let profile = String(name.dropFirst("colima-".count))
    // By these Colima means its first machine, or one in a folder with another name.
    guard profile != "default", profile != "colima", !profile.hasPrefix("colima-") else {
      return nil
    }
    return word(for: profile).map { setting + "colima stop --profile " + $0 }
  }

  private static func stopCommand(ofLima name: String, in place: String, home: String) -> String? {
    guard let setting = setting("LIMA_HOME", to: place, unless: home + "/.lima") else { return nil }
    return word(for: name).map { setting + "limactl stop " + $0 }
  }

  /// Podman calls the image after the machine. Without the name it would stop its default one.
  private static func stopCommand(ofPodman files: [String]) -> String? {
    let ending = "-arm64.raw"
    guard
      let image = files.first(where: { $0.contains("/containers/podman/") && $0.hasSuffix(ending) })
    else { return nil }
    return word(for: String(split(image).name.dropLast(ending.count))).map {
      "podman machine stop " + $0
    }
  }

  /// The name of a machine as one word of a command. Nil for one that none of these tools would
  /// give: anybody can call a folder like that, and an option or an empty name would stop another
  /// machine.
  private static func word(for name: String) -> String? {
    ShellText.isPlainWord(name.replacing(".", with: "")) ? ShellText.quoted(name) : nil
  }

  /// What has to stand before a command so that the tool looks in this folder. Nothing where it
  /// looks by itself, and nil when some shell could take the folder for anything else.
  private static func setting(
    _ name: String, to folder: String, unless usual: String
  ) -> String? {
    folder == usual ? "" : ShellText.quoted(folder).map { "\(name)=\($0) " }
  }

  /// A path as the folder something lies in, and its name. macOS goes by bytes there, while to
  /// Swift a slash can be one character with the letter in front of it.
  static func split(_ path: String) -> (folder: String, name: String) {
    guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return ("", path) }
    let folder = path[..<slash]
    return (folder.isEmpty ? "/" : String(folder), String(path[path.utf8.index(after: slash)...]))
  }
}
