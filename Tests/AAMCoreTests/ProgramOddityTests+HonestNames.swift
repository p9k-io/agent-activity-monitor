import AAMCore
import Testing

/// Programs that carry a name of Apple because Apple has made them, or somebody else from its
/// sources.
extension ProgramOddityTests {
  /// `container` is open source, and Homebrew builds it under the names Apple gave it. Others have
  /// programs that are called like some of macOS.
  @Test(arguments: [
    ("/opt/homebrew/Cellar/container/1.8.0/bin/container-apiserver", true),
    ("/usr/local/Cellar/container/1.8.0/bin/container-apiserver", true),
    ("/opt/local/libexec/container/container-apiserver", true),
    ("/nix/store/abc-container-1.8.0/bin/container-apiserver", true),
    // Nix has moved it aside to put a starter in its place, and it goes by the name it had.
    ("/nix/store/abc-container-1.8.0/bin/.container-apiserver-wrapped", true),
    ("/Users/me/Library/Caches/example/.container-apiserver-wrapped", false),
    // What lies there somebody has downloaded or linked, or built for themselves.
    ("/Users/me/Library/Caches/example/container-apiserver", false),
    ("/Users/me/.cache/example/container-apiserver", false),
    ("/Users/me/go/bin/container-apiserver", false),
    ("/usr/local/lib/node_modules/example/bin/container-apiserver", false),
    ("/opt/homebrew/bin/container-apiserver", false),
    ("/usr/local/bin/container-apiserver", false),
    // Only called like such a folder.
    ("/Users/me/Library/opt/homebrew/Cellar/container/1.8.0/bin/container-apiserver", false),
    ("/Users/me/nix/store/abc-container-1.8.0/bin/container-apiserver", false),
    ("/opt/localhost/bin/container-apiserver", false),
    ("/opt/local/../../Users/me/Library/container-apiserver", false),
  ])
  func `what a package manager has built is called like that honestly`(
    path: String, isHonest: Bool
  ) {
    let byName = path.replacing("container-apiserver", with: "WindowServer")

    for signer in [CodeSigner.localOnly, .developer(name: "Example Inc.", team: nil)] {
      let odd = [
        Self.running(signer, at: path, as: "com.apple.container.apiserver").odd(),
        Self.running(signer, at: byName, as: "server").odd(),
      ]
      #expect(odd.map { $0.map(\.kind) } == (isHonest ? [[], []] : [[.poses], [.poses]]))
    }
    // A signature that is there has to be sound.
    #expect(
      Self.running(Self.broken, at: path, as: "com.apple.container.apiserver").odd().map(\.kind)
        == (isHonest ? [.invalidSignature] : [.invalidSignature, .poses]))
  }

  /// `container` once more, the way Apple gives it away.
  @Test func `what Apple makes besides macOS does not pose as Apple's`() {
    let signer = CodeSigner(
      certificate: "Developer ID Application: Apple Inc. - Containerization (UPBK2H6LZM)",
      team: "UPBK2H6LZM", identifier: "com.apple.container.apiserver")

    #expect(
      Self.running(
        signer, at: "/usr/local/bin/container-apiserver", as: "com.apple.container.apiserver"
      ).odd() == [])
  }

  /// There are not so many names, and others call their applications like a part of macOS too. The
  /// signature tells a person who that is.
  @Test(arguments: [
    ("/Applications/ControlCenter.app/Contents/MacOS/ControlCenter", "com.example.lights", true),
    ("/Users/me/Applications/Example.app/Contents/Helpers/WindowServer", "server", true),
    ("/Applications/Example.app/Contents/Resources/bin/ControlCenter", "lights", true),
    // It lies in no application.
    ("/Users/me/Library/Example/ControlCenter", "com.example.lights", false),
    ("/Applications/Example/ControlCenter", "com.example.lights", false),
    // Nobody but Apple calls a program like that, or a tool of Apple does for a person.
    ("/Applications/ControlCenter.app/Contents/MacOS/ControlCenter", "com.apple.lights", false),
    (
      "/Applications/ControlCenter.app/Contents/MacOS/ControlCenter",
      "com.apple.automator.ControlCenter", false
    ),
  ])
  func `an application that says who has made it may be called like a part of macOS`(
    path: String, identifier: String, isHonest: Bool
  ) {
    let developer = CodeSigner.developer(name: "Example Inc.", team: "ABCDE12345")

    #expect(
      Self.running(developer, at: path, as: identifier).odd().map(\.kind)
        == (isHonest ? [] : [.poses]))
    // Nobody Apple knows says so.
    for signer in [CodeSigner.localOnly, .unsigned, Self.broken] {
      #expect(Self.running(signer, at: path, as: identifier).odd().map(\.kind).contains(.poses))
    }
  }

  static let webKit =
    "/Applications/Browser.app/Contents/Frameworks/WebKit.framework/Versions/A/XPCServices/"

  /// WebKit is open source as well, and the names of its parts stay when a browser brings its own.
  @Test(arguments: [
    // One browser changes the names of the files a little, another one not at all.
    (webKit, "com.apple.WebKit.WebContent.Browser", "com.apple.WebKit.WebContent", true),
    (webKit, "com.apple.WebKit.GPU", "com.apple.WebKit.GPU", true),
    ("/Users/me" + webKit, "com.apple.WebKit.Networking", "com.apple.WebKit.Networking", true),
    // It is no part of WebKit.
    (webKit, "com.apple.sync", "com.apple.sync", false),
    (webKit, "WebKit", "com.apple.WebKit", false),
    // Nor is this one, but it says itself who has made it.
    (webKit, "com.apple.WebKit.GPU", "com.example.gpu", true),
    // It lies anywhere else.
    (
      "/Applications/Browser.app/Contents/Helpers/", "com.apple.WebKit.GPU",
      "com.apple.WebKit.GPU", false
    ),
    (
      "/Applications/Browser.app/Contents/Frameworks/NotWebKit.framework/", "com.apple.WebKit.GPU",
      "com.apple.WebKit.GPU", false
    ),
    (
      "/Users/me/Library/WebKit.framework/Versions/A/XPCServices/", "com.apple.WebKit.GPU",
      "com.apple.WebKit.GPU", false
    ),
    (
      "/Users/me/WebKit.framework/Browser.app/Contents/MacOS/", "com.apple.WebKit.GPU",
      "com.apple.WebKit.GPU", false
    ),
  ])
  func `a browser that brings its own WebKit calls it like that honestly`(
    folder: String, name: String, identifier: String, isHonest: Bool
  ) {
    let developer = CodeSigner.developer(name: "Example Inc.", team: "ABCDE12345")

    #expect(
      Self.running(developer, at: folder + name, as: identifier).odd().map(\.kind)
        == (isHonest ? [] : [.poses]))
    // Nobody Apple knows answers for it.
    for signer in [CodeSigner.localOnly, .unsigned, Self.broken] {
      #expect(
        Self.running(signer, at: folder + name, as: identifier).odd().map(\.kind).contains(.poses))
    }
  }
}
