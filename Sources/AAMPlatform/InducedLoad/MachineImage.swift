import AAMCore
import Foundation

/// What is known about the tool a virtual machine belongs to, most often from the files the machine
/// holds open.
struct MachineImage: Sendable, Equatable {
  let tool: VirtualMachineTool
  /// The folder in which Lima keeps this machine and nothing else. Nil with other tools.
  private(set) var folder: String?
  /// The command that stops this machine and no other, the way its tool does.
  private(set) var stopCommand: String?

  /// Text in the path of a disk image, and the tool it gives away.
  private static let places: [(text: String, tool: VirtualMachineTool)] = [
    ("com.docker.docker", .dockerDesktop),
    ("/containers/podman/", .podman),
    ("/OrbStack/", .orbStack),
    ("/com.utmapp.UTM/", .utm),
    ("/com.apple.container/", .container),
  ]

  /// Where Rancher Desktop keeps its own Lima. That has one machine, with the name `0`.
  private static let placeOfRancher = "/rancher-desktop/lima"

  /// Whether a file gives away the tool.
  static func isTelling(_ path: String) -> Bool {
    places.contains { path.contains($0.text) } || folder(ofLima: path) != nil
  }

  /// For a machine in a program that only this tool has.
  init(of tool: VirtualMachineTool) {
    self.tool = tool
    stopCommand = tool.stopCommand
  }

  /// - Parameters:
  ///   - files: The first one that tells decides, because a machine opens its own disks before
  ///     anything a person shares with it.
  ///   - home: The person's home folder, where a tool looks for its machines by itself.
  init?(files: [String], home: String) {
    guard let telling = files.first(where: Self.isTelling) else { return nil }
    if let place = Self.places.first(where: { telling.contains($0.text) }) {
      self.init(of: place.tool)
      if tool == .podman { stopCommand = Self.stopCommand(ofPodman: files) }
      if tool == .container { stopCommand = Self.stopCommand(ofContainer: files, home: home) }
      return
    }
    guard let folder = Self.folder(ofLima: telling) else { return nil }
    let (place, name) = Self.split(folder)
    if name == "0", place.hasSuffix(Self.placeOfRancher) {
      self.init(of: .rancherDesktop)
      self.folder = folder
      // It looks for its machine nowhere else.
      if place != home + "/Library/Application Support" + Self.placeOfRancher { stopCommand = nil }
      return
    }
    // Colima has its machines from Lima. It calls the folder of one `colima`, or
    // `colima-<profile>`, and people keep both wherever they like.
    let isColima = name == "colima" || name.hasPrefix("colima-")
    self.init(of: isColima ? .colima : .lima)
    self.folder = folder
    let (above, folderOfAll) = Self.split(place)
    stopCommand =
      isColima && folderOfAll == "_lima"
      ? Self.stopCommand(ofColima: name, in: above, home: home)
      : Self.stopCommand(ofLima: name, in: place, home: home)
  }

  /// The images that `vfkit` was told to give a machine: `virtio-blk,path=/work/disk.raw,readonly`.
  /// Other devices have a path as well, such as the socket of the network.
  static func disks(on commandLine: [String]) -> [String] {
    commandLine.flatMap { argument -> [String] in
      let parts = argument.split(separator: ",")
      guard let device = parts.first?.split(separator: "=").last,
        ["virtio-blk", "nvme", "usb-mass-storage"].contains(device)
      else { return [] }
      return parts.filter { $0.hasPrefix("path=") }.map { String($0.dropFirst("path=".count)) }
    }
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

  /// How Podman calls a file of a machine after the machine: its image, and what QEMU keeps of the
  /// firmware for it. By any other name nobody can tell which machine it is.
  private static let endingsOfPodman = ["-arm64.raw", "-amd64.raw", "_ovmf_vars.fd"]

  /// Without the name of a machine Podman would stop its default one.
  private static func stopCommand(ofPodman files: [String]) -> String? {
    for file in files where file.contains("/containers/podman/") {
      guard let ending = endingsOfPodman.first(where: file.hasSuffix) else { continue }
      return word(for: String(split(file).name.dropLast(ending.count))).map {
        "podman machine stop " + $0
      }
    }
    return nil
  }

  /// The disk of a container lies in a folder with the name of that. Others it uses do not, and
  /// neither do the disks of the machines that this tool has besides.
  private static func stopCommand(ofContainer files: [String], home: String) -> String? {
    let place = home + "/Library/Application Support/com.apple.container/containers"
    for file in files {
      let (folder, name) = split(file)
      let (above, container) = split(folder)
      guard name == "rootfs.ext4", above == place else { continue }
      return word(for: container).map { "container stop " + $0 }
    }
    return nil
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
