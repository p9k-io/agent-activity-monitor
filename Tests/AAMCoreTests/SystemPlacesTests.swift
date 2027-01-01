import AAMCore
import Testing

struct SystemPlacesTests {
  // MARK: Part of macOS

  @Test(arguments: [
    "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
    "/System/Applications/Notes.app/Contents/MacOS/Notes",
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
    "/usr/bin/caffeinate", "/usr/sbin/cfprefsd", "/usr/libexec/logd", "/usr/lib/dyld",
    "/bin/zsh", "/sbin/launchd",
    "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/MacOS/XProtect",
  ])
  func `what macOS came with is part of it`(path: String) {
    #expect(SystemPlaces.isPartOfMacOS(path))
  }

  @Test(arguments: [
    "/usr/local/bin/mds_stores", "/opt/homebrew/bin/python3", "/Users/me/bin/zsh",
    "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
    "/Library/Application Support/Example/helper",
    // Where people's own files really are, under a path that starts like one of macOS.
    "/System/Volumes/Data/Users/me/mds_stores",
    // Names that only begin the same way, a path that leads out again, and no path at all.
    "/usr/binaries/zsh", "/Systems/tool", "/usr/libexec/../local/bin/logd", "logd", "",
  ])
  func `a file anywhere else is not, whatever its name`(path: String) {
    #expect(!SystemPlaces.isPartOfMacOS(path))
  }

  // MARK: Applications

  @Test(arguments: [
    (
      "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
      "/Applications/Example Browser.app"
    ),
    // A helper is a bundle of its own, but the application is the one around it.
    (
      "/Applications/Example Browser.app/Contents/Frameworks/Example Browser Framework.framework/"
        + "Versions/1.2/Helpers/Example Browser Helper (Renderer).app/Contents/MacOS/"
        + "Example Browser Helper (Renderer)", "/Applications/Example Browser.app"
    ),
    (
      "/Users/me/Applications/Sketches.app/Contents/MacOS/Sketches",
      "/Users/me/Applications/Sketches.app"
    ),
    // An interpreter an application brought along works for that application.
    (
      "/Applications/Example Ledger.app/Contents/PlugIns/runtime/Contents/Home/bin/java",
      "/Applications/Example Ledger.app"
    ),
    ("/System/Applications/Notes.app/Contents/MacOS/Notes", "/System/Applications/Notes.app"),
    (
      "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
      "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
    ),
    // A folder that is only called like an application is passed over.
    (
      "/Users/me/Library/Application Support/tool/com.example.app/Tool.app/Contents/MacOS/tool",
      "/Users/me/Library/Application Support/tool/com.example.app/Tool.app"
    ),
  ])
  func `a file belongs to the outermost application around it`(path: String, application: String) {
    #expect(SystemPlaces.application(of: path) == application)
  }

  @Test(arguments: [
    "/opt/homebrew/bin/node", "/usr/libexec/logd", "node", "",
    // Every Python script on a Mac runs from an application inside a framework.
    "/opt/homebrew/Cellar/python@3.14/3.14.2/Frameworks/Python.framework/Versions/3.14/"
      + "Resources/Python.app/Contents/MacOS/Python",
    // Parts of macOS that are not in its folder of applications.
    "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock",
    "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/MacOS/XProtect",
    // A folder with the name of an application and nothing of one inside.
    "/Users/me/Library/Caches/com.example.app/worker",
  ])
  func `a file outside an application belongs to none`(path: String) {
    #expect(SystemPlaces.application(of: path) == nil)
  }

  @Test(arguments: [
    "/Users/me/Library/Caches/ms-playwright/chromium-1200/chrome-mac/Chromium.app/Contents/MacOS/"
      + "Chromium",
    "/Users/me/.cache/puppeteer/chrome/mac_arm-140/chrome-mac-arm64/"
      + "Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
  ])
  func `a browser from the cache of a test tool is not an application`(path: String) {
    #expect(SystemPlaces.isTestBrowser(path))
    #expect(SystemPlaces.application(of: path) == nil)
  }

  /// A person can have Playwright keep its browsers in any folder, or beside itself.
  @Test(arguments: [
    "/work/browsers/webkit-2215/Playwright.app/Contents/MacOS/Playwright",
    "/work/storefront/node_modules/playwright-core/.local-browsers/webkit-2215/"
      + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent.Development",
    // Made for one version of macOS.
    "/work/browsers/webkit_mac14_arm64_special-2140/Playwright.app/Contents/MacOS/Playwright",
    "/work/browsers/firefox-1490/firefox/Nightly.app/Contents/MacOS/firefox",
    "/work/browsers/chromium-1200/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/"
      + "Google Chrome for Testing",
    "/work/browsers/chromium_tip_of_tree-1345/chrome-mac/Chromium.app/Contents/MacOS/Chromium",
    "/work/browsers/chromium_headless_shell-1200/chrome-headless-shell-mac-arm64/"
      + "chrome-headless-shell",
  ])
  func `a browser of Playwright is known by its folder, wherever that lies`(path: String) {
    #expect(SystemPlaces.isTestBrowser(path))
    #expect(SystemPlaces.application(of: path) == nil)
  }

  @Test(
    arguments: [
      // A version, and a number as long as a revision, on what a person has put there.
      ("/Users/me/Applications/firefox-140/Firefox.app", "/Contents/MacOS/firefox"),
      ("/Users/me/Applications/firefox-140.0.4/Firefox.app", "/Contents/MacOS/firefox"),
      ("/Users/me/Applications/firefox-1490/Firefox.app", "/Contents/MacOS/firefox"),
      ("/Users/me/Applications/chromium-1200/Chromium.app", "/Contents/MacOS/Chromium"),
      ("/Applications/Example-1200/Example.app", "/Contents/MacOS/Example"),
      // Nearly the name of one.
      ("/work/my-chromium-1200/chrome-mac/Chromium.app", "/Contents/MacOS/Chromium"),
      ("/work/chromium/1200/chrome-mac/Chromium.app", "/Contents/MacOS/Chromium"),
      ("/work/chromium-1200b/chrome-mac/Chromium.app", "/Contents/MacOS/Chromium"),
      ("/work/chromiumed-1200/chrome-mac/Chromium.app", "/Contents/MacOS/Chromium"),
      ("/work/webkit-nightly/Playwright.app", "/Contents/MacOS/Playwright"),
      ("/work/webkit-122/Playwright.app", "/Contents/MacOS/Playwright"),
    ])
  func `an application in a folder with a version in its name stays an application`(
    application: String, rest: String
  ) {
    #expect(!SystemPlaces.isTestBrowser(application + rest))
    #expect(SystemPlaces.application(of: application + rest) == application)
  }

  @Test(arguments: [
    // Projects that are called like it, and the folder itself.
    "/work/webkit-2215/build/tool", "/work/firefox-1490/node_modules/.bin/vite",
    "/work/browsers/webkit-2215", "/work/browsers/chromium-1200/",
    // What Playwright records videos with is no browser.
    "/work/browsers/ffmpeg-1011/ffmpeg-mac",
  ])
  func `what only lies in a folder of that name is no browser`(path: String) {
    #expect(!SystemPlaces.isTestBrowser(path))
  }

  @Test func `an installed browser is not one of a test tool`() {
    #expect(
      !SystemPlaces.isTestBrowser(
        "/Applications/Example Browser.app/Contents/MacOS/Example Browser"))
  }

  @Test(arguments: [
    // Nearly the folder first, and then the folder itself.
    ("/work/ms-playwright-old/ms-playwright/chromium-1200/chrome", true),
    ("/work//ms-playwright/chromium-1200/chrome", true),
    ("/work/puppeteer/", true),
    ("/work/ms-playwright", false),
    ("/work/puppeteer-tools/run", false),
    ("/ms", false),
    ("", false),
  ])
  func `only the whole name of a folder tells the browser of a test tool`(
    path: String, isOne: Bool
  ) {
    #expect(SystemPlaces.isTestBrowser(path) == isOne)
  }

  @Test(arguments: [
    "/Applications/Docker.app/Contents/Resources/bin/docker",
    "/Applications/Docker.app/Contents/Resources/cli-plugins/docker-compose",
    "/Applications/Docker.app/Contents/Resources/cli-plugins/docker-buildx",
    "/Applications/cmux.app/Contents/Resources/bin/cmux",
    // In the folders applications have for what a person runs in a terminal.
    "/Applications/Docker.app/Contents/Resources/bin/kubectl",
    "/Applications/Docker.app/Contents/Resources/cli-plugins/docker-mcp",
    "/Applications/Postgres.app/Contents/Versions/18/bin/psql",
    "/Users/me/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code-tunnel",
    "/Applications/OrbStack.app/Contents/MacOS/bin/orb",
    "/Applications/OrbStack.app/Contents/MacOS/xbin/kubectl",
    // A dot alone makes no bundle of a name.
    "/Applications/Example.app/Contents/Resources/sbin/mkfs.ext4",
    "/Applications/Example.app/Contents/Resources/bin/clang-format-18.1.8",
    // In others, where only their names tell.
    "/Applications/Example.app/Contents/Resources/docker",
    "/Applications/Ollama.app/Contents/Resources/ollama",
    "/work/build/Agent Activity Monitor.app/Contents/Helpers/aam",
    "/Applications/BBEdit.app/Contents/Helpers/bbedit_tool",
    "/Applications/Wireshark.app/Contents/MacOS/tshark",
  ])
  func `a command that only lies in an application is no part of it`(path: String) {
    #expect(SystemPlaces.application(of: path) == nil)
  }

  /// Much of it ends up below launchd, so nothing but its place tells whose it is.
  @Test(arguments: [
    // Data and machines that others work with, and what an editor asks about code.
    "/Contents/Versions/18/bin/postgres", "/Contents/Resources/lima/bin/limactl",
    "/Contents/Resources/bin/qemu-system-aarch64", "/Contents/Resources/bin/gopls",
    // Called like a bundle, or by what it is.
    "/Contents/Resources/bin/com.example.diagnose", "/Contents/Resources/bin/example-agent",
    "/Contents/Resources/bin/exampleDaemon", "/Contents/Resources/bin/Example Helper",
    "/Contents/Resources/bin/example_server", "/Contents/Resources/bin/ExampleService",
    // Nobody can tell what it runs.
    "/Contents/jbr/Contents/Home/bin/java",
    // In another folder, and in a bundle of its own.
    "/Contents/Resources/worker", "/Contents/Resources/bin/arm64/worker",
    "/Contents/Helpers/Reader.app/Contents/Resources/bin/worker",
    "/Contents/Frameworks/Example.framework/Versions/A/bin/worker",
    "/Contents/XPCServices/Example.xpc/Contents/Resources/bin/worker",
    "/Contents/PlugIns/Example.appex/Contents/Resources/bin/worker",
    "/Contents/PlugIns/Example.bundle/bin/worker", "/Contents/PlugIns/Example.plugin/bin/worker",
    "/Contents/Library/SystemExtensions/com.example.tunnel.systemextension/Contents/bin/worker",
    // The names of tools that lie in other applications.
    "/Contents/Resources/ollama", "/Contents/Helpers/aam", "/Contents/MacOS/tshark",
  ])
  func `what an application may run for itself is a part of it`(file: String) {
    #expect(SystemPlaces.application(of: "/Applications/Example.app" + file) != nil)
  }

  @Test func `the same name in the place of the main program is the application`() {
    #expect(
      SystemPlaces.application(of: "/Applications/cmux.app/Contents/MacOS/cmux")
        == "/Applications/cmux.app")
    #expect(
      SystemPlaces.application(of: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
        == "/Applications/Docker.app")
    #expect(
      SystemPlaces.application(of: "/Applications/docker.app/Contents/MacOS/docker")
        == "/Applications/docker.app")
  }

  // MARK: Xcode

  @Test(arguments: [
    "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/"
      + "swift-frontend",
    "/Applications/Xcode-beta.app/Contents/Developer/usr/bin/git",
    "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/"
      + "Xcode/Agents/xctest",
    // What /usr/bin/python3 really runs.
    "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/"
      + "Resources/Python.app/Contents/MacOS/Python",
  ])
  func `a developer tool that lies in Xcode is no part of it`(path: String) {
    #expect(SystemPlaces.application(of: path) == nil)
  }

  @Test(arguments: [
    ("/Applications/Xcode.app/Contents/MacOS/Xcode", "/Applications/Xcode.app"),
    (
      "/Applications/Xcode.app/Contents/SharedFrameworks/SwiftBuild.framework/Versions/A/PlugIns/"
        + "SWBBuildService.bundle/Contents/MacOS/SWBBuildService", "/Applications/Xcode.app"
    ),
    (
      "/Applications/Xcode-beta.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/"
        + "Simulator",
      "/Applications/Xcode-beta.app/Contents/Developer/Applications/Simulator.app"
    ),
    (
      "/Applications/Xcode.app/Contents/Applications/Instruments.app/Contents/MacOS/Instruments",
      "/Applications/Xcode.app/Contents/Applications/Instruments.app"
    ),
  ])
  func `Xcode and the applications inside it are applications of their own`(
    path: String, application: String
  ) {
    #expect(SystemPlaces.application(of: path) == application)
  }

  // MARK: Installed applications

  @Test(arguments: [
    "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
    "/Applications/Utilities/Example Tool.app/Contents/Resources/worker",
    "/Users/me/Applications/Sketches.app/Contents/MacOS/Sketches",
    "/System/Applications/Notes.app/Contents/MacOS/Notes",
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
  ])
  func `an application in a folder for applications is installed`(path: String) {
    #expect(SystemPlaces.isInstalledApplication(.make(1, path: path), home: "/Users/me"))
  }

  @Test(arguments: [
    // Built in a Project, not installed.
    "/Users/me/code/sketches/build/Sketches.app/Contents/MacOS/Sketches",
    // Installed by somebody else, for themselves.
    "/Users/other/Applications/Sketches.app/Contents/MacOS/Sketches",
    // A tool that lies in an installed application, and a file next to applications.
    "/Applications/Docker.app/Contents/Resources/bin/docker", "/Applications/helper",
    "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
  ])
  func `anything else is not an installed application`(path: String) {
    #expect(!SystemPlaces.isInstalledApplication(.make(1, path: path), home: "/Users/me"))
  }

  @Test func `without a home folder only the shared places count`() {
    #expect(
      SystemPlaces.isInstalledApplication(
        .make(1, path: "/Applications/Sketches.app/Contents/MacOS/Sketches"), home: nil))
    #expect(
      !SystemPlaces.isInstalledApplication(
        .make(1, path: "/Users/me/Applications/Sketches.app/Contents/MacOS/Sketches"),
        home: nil))
    #expect(
      !SystemPlaces.isInstalledApplication(
        .make(1, path: "/Users/me/Applications/Sketches.app/Contents/MacOS/Sketches"),
        home: ""))
  }

  // MARK: The main process of an application

  static let browser = "/Applications/Example Browser.app"

  func startedAs(_ process: ProcessRecord, among others: [ProcessRecord] = []) -> String? {
    SystemPlaces.application(startedAs: process, in: ProcessTree([process] + others))
  }

  @Test func `the program an application starts with is its main process`() {
    let main = ProcessRecord.make(10, path: Self.browser + "/Contents/MacOS/Example Browser")

    #expect(startedAs(main) == Self.browser)
  }

  @Test func `a helper is not, whether it lies deeper or was started by the application`() {
    let main = ProcessRecord.make(10, path: Self.browser + "/Contents/MacOS/Example Browser")
    let deeper = ProcessRecord.make(
      11, parent: 10,
      path: Self.browser + "/Contents/Frameworks/Example Browser Helper.app/Contents/MacOS/"
        + "Example Browser Helper")
    let beside = ProcessRecord.make(
      12, parent: 10, path: Self.browser + "/Contents/MacOS/Example Browser Service")

    #expect(startedAs(deeper, among: [main]) == nil)
    #expect(startedAs(beside, among: [main]) == nil)
  }

  @Test(arguments: ["crashpad_handler", "chrome_crashpad_handler"])
  func `a crash watcher that outlives its parent does not become the application`(name: String) {
    #expect(startedAs(.make(10, path: Self.browser + "/Contents/MacOS/" + name)) == nil)
  }

  @Test func `an application started by another one is still an application`() {
    let terminal = ProcessRecord.make(
      10, path: "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal")
    let main = ProcessRecord.make(
      11, parent: 10, path: Self.browser + "/Contents/MacOS/Example Browser")

    #expect(startedAs(main, among: [terminal]) == Self.browser)
  }

  @Test func `a command line tool is not an application`() {
    #expect(startedAs(.make(10, path: "/opt/homebrew/bin/node")) == nil)
  }

  @Test func `whatever has an icon in the Dock is an application, bundle or not`() {
    let script =
      "/opt/homebrew/Cellar/python@3.14/3.14.2/Frameworks/Python.framework/Versions/3.14"
      + "/Resources/Python.app/Contents/MacOS/Python"
    let window = ProcessRecord.make(10, path: script, arguments: ["python3.14", "plot.py"])
    let shown = ProcessRecord.make(
      11, path: script, arguments: ["python3.14", "plot.py"], inDock: true)
    let helper = ProcessRecord.make(
      12, path: Self.browser + "/Contents/Helpers/Example Reader", inDock: true)

    #expect(startedAs(window) == nil)
    #expect(startedAs(shown) == script)
    #expect(startedAs(helper) == Self.browser)
  }
}
