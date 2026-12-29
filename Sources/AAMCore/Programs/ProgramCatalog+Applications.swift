/// What applications have running outside their own folder, where the place says nothing about it, and
/// what the place says too little about.
extension ProgramCatalog {
  static let applicationPrograms: [Entry] = [swiftTools, machines, connections, updaters]
    .flatMap { $0 }

  // MARK: Xcode

  private static func swiftTool(_ name: String, _ summary: String) -> Entry {
    Entry(
      name, summary, busyWhen: "a build is running", lost: "The build or the test run stops.")
  }

  private static let swiftTools: [Entry] = [
    swiftTool("swift-package", "Builds, runs and tests Swift packages."),
    swiftTool("swift-driver", "Plans how Swift code is compiled and starts the compiler for it."),
    swiftTool("swift-plugin-server", "Runs the macros of Swift code while it is compiled."),
    swiftTool("swiftpm-testing-helper", "Runs the tests of a Swift package."),
    swiftTool("swiftpm-xctest-helper", "Finds the tests of a Swift package."),
    Entry("swift-format", "Formats Swift code and checks its style."),
    Entry(
      "CoreDeviceService",
      "Usually connects Xcode and other developer tools to iPhones, iPads and other devices.",
      lost: "Connections to devices break off."),
  ]

  // MARK: Virtual machines

  private static let machines: [Entry] = [
    Entry(
      "Docker Desktop", part: "virtual machine", files: ["com.docker.sailor", "com.docker.krun"],
      "Runs the virtual computer that all containers of Docker Desktop are in.",
      busyWhen: "containers work or an image is built",
      lost: "Running containers stop. What they keep in volumes stays."),
    Entry(
      "UTM", part: "emulator", files: ["QEMULauncher"],
      "Runs a virtual computer of UTM, or prepares a disk for one.",
      busyWhen: "something in it works", lost: "Everything that runs in it stops."),
  ]

  // MARK: Connections to other networks

  private static func connection(_ name: String, files: [String], _ summary: String) -> Entry {
    Entry(
      name, files: files, summary, busyWhen: "a lot of data moves through it",
      lost: "Connections through it break off.")
  }

  private static let connections: [Entry] = [
    connection(
      "Tailscale", files: ["tailscaled", "io.tailscale.ipn.macsys.network-extension"],
      "Connects this Mac to a private network of devices that use Tailscale."),
    connection(
      "Pritunl", files: ["pritunl-service"], "Runs the VPN connections of the app Pritunl."),
    connection(
      "Check Point VPN", files: ["TracSrvWrapper"],
      "Runs the VPN connections of Check Point Endpoint Security."),
  ]

  // MARK: Updates

  private static let updaters: [Entry] = [
    Entry(
      "Google Updater", files: ["GoogleUpdater", "GoogleUpdater.app"],
      "Keeps Chrome and other apps by Google up to date.", busyWhen: "it installs an update",
      lost: "The current update stops.")
  ]
}
