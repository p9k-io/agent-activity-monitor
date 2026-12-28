import AAMCore
import Foundation
import Testing

/// Tells services of macOS from everything else launchd has under it: whatever was started by
/// something that ended since is there as well.
struct SystemServiceTests {
  /// Two processes launchd was running when it was asked, 10 seconds after the epoch.
  let launch = LaunchState(
    readAt: epoch.addingTimeInterval(10),
    person: .init(
      labelByPID: [20: "com.apple.example", 30: "com.example.sync"],
      items: [
        "com.apple.example": LaunchItem(
          label: "com.apple.example",
          file: "/System/Library/LaunchAgents/com.apple.example.plist", program: "/bin/sh",
          isApple: true),
        "com.example.sync": LaunchItem(
          label: "com.example.sync", file: "/Users/me/Library/LaunchAgents/com.example.sync.plist",
          program: "/usr/libexec/exampled"),
      ]))

  func isService(_ process: ProcessRecord, launch: LaunchState? = nil) -> Bool {
    SystemPlaces.isService(process, in: ProcessTree([process]), launch: launch)
  }

  // MARK: By the place of the file

  @Test(arguments: [
    "/usr/libexec/exampled", "/usr/sbin/cfprefsd",
    "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock",
    "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/MacOS/XProtect",
  ])
  func `what macOS keeps in its own folders and starts itself is a service`(path: String) {
    #expect(isService(.make(10, path: path)))
    #expect(isService(.make(10, path: path), launch: launch))
  }

  @Test(arguments: ["/bin/bash", "/usr/bin/caffeinate", "/sbin/ping"])
  func `a tool everybody uses is none, although nothing but launchd is above it`(path: String) {
    // Whoever started it has ended.
    #expect(!isService(.make(10, path: path, arguments: [path, "/work/run.sh"])))
    #expect(!isService(.make(10, path: path, arguments: [path, "/work/run.sh"]), launch: launch))
  }

  @Test(arguments: [
    "/opt/homebrew/bin/postgres", "/Users/me/bin/exampled",
    "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
  ])
  func `what macOS did not come with is none`(path: String) {
    #expect(!isService(.make(10, path: path), launch: launch))
  }

  @Test func `what somebody started is none`() {
    #expect(!isService(.make(10, parent: 9, path: "/usr/libexec/exampled")))
    #expect(!isService(.make(10, path: "/usr/libexec/exampled", terminal: true)))
  }

  @Test func `an open application is none`() {
    #expect(!isService(.make(10, path: "/System/Applications/Notes.app/Contents/MacOS/Notes")))
    #expect(
      !isService(
        .make(
          10, path: "/System/Library/CoreServices/Example Tool.app/Contents/MacOS/Example Tool",
          inDock: true)))
  }

  @Test(arguments: [
    "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/"
      + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
      + "com.apple.Virtualization.VirtualMachine",
    "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
      + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent",
    "/System/Library/Developer/CoreSimulator/Profiles/Runtimes/Example.simruntime/Contents/"
      + "Resources/RuntimeRoot/usr/libexec/exampled",
  ])
  func `what macOS starts for an application belongs to that application`(path: String) {
    #expect(!isService(.make(10, path: path), launch: launch))
  }

  // MARK: By what launchd says

  @Test func `whatever runs for an item of macOS is a service`() {
    #expect(isService(.make(20, path: "/bin/sh"), launch: launch))
    // As Finder is, which has an icon in the Dock.
    #expect(
      isService(
        .make(
          20, path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", inDock: true),
        launch: launch))
  }

  @Test func `whatever runs for an item of a person is none, wherever its file lies`() {
    #expect(!isService(.make(30, path: "/usr/libexec/exampled"), launch: launch))
  }

  @Test func `a process that started later is not the one launchd told about`() {
    #expect(!isService(.make(20, path: "/bin/sh", startedAfter: 11), launch: launch))
    #expect(isService(.make(30, path: "/usr/libexec/exampled", startedAfter: 11), launch: launch))
  }

  @Test func `without a file for the label the place decides`() {
    let launch = LaunchState(readAt: epoch, person: .init(labelByPID: [20: "com.apple.unknown"]))

    #expect(isService(.make(20, path: "/usr/libexec/exampled"), launch: launch))
    #expect(!isService(.make(20, path: "/bin/sh"), launch: launch))
  }
}
