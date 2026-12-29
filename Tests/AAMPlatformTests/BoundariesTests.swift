import Foundation
import Testing

/// `scripts/check-boundaries.sh` holds two promises: only the app acts on processes, and nothing
/// leaves this Mac but the question whether there is an update.
///
/// Here it looks at a small repository in which somebody has written what must not be there. What
/// the package depends on it is told by a `swift` that only prints it.
struct BoundariesTests {
  private let repository: TemporaryDirectory

  init() throws {
    repository = try TemporaryDirectory()
    let script = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../scripts/check-boundaries.sh")
    try repository.file("scripts/check-boundaries.sh", String(contentsOf: script, encoding: .utf8))
    for folder in ["Sources/AAMCore", "Sources/AAMCleanup", "Tests"] {
      try repository.directory(folder)
    }
    let swift = try repository.file(
      "bin/swift", "#!/bin/sh\ncat \"$(dirname \"$0\")/package.json\"\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: swift.path)
    try describe(Self.targets)
    try repository.file("App/project.yml", Self.project)
  }

  // MARK: The small repository

  static let targets = [
    "AAMCore": [], "AAMPlatform": ["AAMCore"], "AAMCleanup": ["AAMCore", "AAMPlatform"],
    "AAMUpdates": ["Sparkle"], "aam": ["AAMCore", "AAMPlatform", "ArgumentParser"],
    "AAMCleanupTests": ["AAMCleanup"], "AAMUpdatesTests": ["AAMUpdates"],
  ]

  static let project = """
    name: Example
    packages:
      AAM:
        path: ..
    targets:
      Example:
        dependencies:
          - package: AAM
            product: AAMUpdates

    """

  /// - Parameters:
  ///   - targets: What each target depends on. Whatever is no target is from a package.
  ///   - places: Where those lie that have no folder of their name.
  private func describe(
    _ targets: [String: [String]], packages: [String] = ["swift-argument-parser", "sparkle"],
    places: [String: String] = [:]
  ) throws {
    let described: [String: Any] = [
      "dependencies": packages.map { ["identity": $0] },
      "targets": targets.map { name, needs -> [String: Any] in
        [
          "name": name, "type": name.hasSuffix("Tests") ? "test" : "library",
          "path": places[name] ?? "Sources/\(name)",
          "target_dependencies": needs.filter { targets[$0] != nil },
          "product_dependencies": needs.filter { targets[$0] == nil },
        ]
      },
    ]
    try JSONSerialization.data(withJSONObject: described)
      .write(to: repository.url.appending(path: "bin/package.json"))
  }

  /// What the script prints, and whether it is content.
  private func check() throws -> (isContent: Bool, text: String) {
    let (process, output) = (Process(), Pipe())
    process.executableURL = URL(filePath: "/bin/sh")
    process.arguments = [repository.url.appending(path: "scripts/check-boundaries.sh").path]
    process.environment = [
      "PATH": repository.url.appending(path: "bin").path + ":/usr/bin:/bin", "LC_ALL": "C",
    ]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let text = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus == 0, String(decoding: text, as: UTF8.self))
  }

  /// Which of these pieces of code the script lets through in a file of this folder. It names every
  /// line it does not like.
  private func letThrough(_ code: [String], in folder: String) throws -> [String] {
    let path = folder + "/Planted.swift"
    try repository.file(path, code.joined(separator: "\n") + "\n")
    let named = try check().text.split(separator: "\n").compactMap { line in
      line.hasPrefix(path + ":")
        ? line.dropFirst(path.count + 1).split(separator: ":").first.flatMap { Int($0) } : nil
    }
    var next = 1
    return code.filter { piece in
      let lines = next...(next + piece.count { $0 == "\n" })
      next = lines.upperBound + 1
      return !named.contains(where: lines.contains)
    }
  }

  // MARK: The network

  static let everywhere = ["Sources/AAMCore", "Sources/AAMPlatform", "Sources/aam", "App/Sources"]

  static let connections = [
    "let session = URLSession.shared",
    "let session = Foundation.URLSession(configuration: .ephemeral)",
    "var request = URLRequest(url: url)",
    "NSURLConnection.sendSynchronousRequest(request, returning: nil)",
    #"let connection = NWConnection(host: "example.com", port: 443, using: .tls)"#,
    "let monitor = NWPathMonitor()",
    #"let service = NetService(domain: "", type: "_http._tcp", name: "example")"#,
    "CFStreamCreatePairWithSocketToHost(nil, host, 443, &reading, &writing)",
    #"Stream.getStreamsToHost(withName: "example.com", port: 443, inputStream: nil)"#,
    #"let port = SocketPort(remoteWithTCPPort: 443, host: "example.com")"#,
    "let descriptor = socket(AF_INET, SOCK_STREAM, 0)", "let descriptor = socket(2, 1, 0)",
    "let descriptor = socket(PF_INET, kind, 0)", #"let tool = URL(filePath: "/usr/bin/curl")"#,
    "let descriptor = Darwin.socket(AF_INET6, Int32(SOCK_DGRAM), 0)",
    "let view = WKWebView()", "  WebView(url: url)", "  AsyncImage(url: url)",
    "let text = NSAttributedString(html: page, documentAttributes: nil)",
    "let text = try NSAttributedString(url: page, options: [.documentType: kind])",
    "let flags = SecCSFlags(rawValue: kSecCSAllowNetworkAccess)",
    "SecStaticCodeCheckValidity(code, .allowNetworkAccess, nil)",
    "SecStaticCodeCheckValidity(code, .enforceRevocationChecks, nil)",
    "let isTrusted = SecTrustEvaluateWithError(trust, nil)",
    "application.registerForRemoteNotifications()",
    "let shared = files.url(forUbiquityContainerIdentifier: nil)",
    "let a = 1 // then URLSession.shared",
    "let request = NSMutableURLRequest(url: url)", "let load = NSURLDownload(request: request)",
    #"let kind = NSClassFromString("NSURLSession")"#,
    "let text = NSAttributedString(data: page, options: options, documentAttributes: nil)",
    "let stream = CFReadStreamCreateWithFTPURL(nil, address)",
    "CFNetServiceRegisterWithOptions(service, 0, nil)",
    "parser.shouldResolveExternalEntities = true",
  ]

  /// macOS may ask a server whether a certificate still holds, whatever somebody wants to know about
  /// a program that is signed with it.
  static let certificates = [
    "SecTrustCreateWithCertificates(certificates, policy, &trust)",
    "SecStaticCodeCheckValidity(code, .noNetworkAccess, nil)",
    "SecStaticCodeCheckValidityWithErrors(code, [], requirement, &problem)",
    "SecCodeCheckValidity(running, [], requirement)",
    "let status = SecCodeCheckValidityWithErrors(running, [], nil, &problem)",
    "SecCodeCopySigningInformation(code, [], &information)",
    "SecCodeCopyDesignatedRequirement(code, [], &requirement)",
    "let assessment = SecAssessmentCreate(file, 0, nil, &problem)",
    "let isAccepted = SecAssessmentTicketLookup(hash, kind, 0, nil, &problem)",
    // To give leave for that is enough.
    "flags.insert(.allowNetworkAccess)", "flags.insert(.enforceRevocationChecks)",
  ]

  /// Who asks for the name of a computer asks a server.
  static let names = [
    #"getaddrinfo("example.com", "443", nil, &list)"#, #"gethostbyname("example.com")"#,
    "getnameinfo(address, length, &name, 1025, nil, 0, 0)",
    "getipnodebyaddr(&address, 4, AF_INET, &problem)",
    #"res_query("example.com", 1, 1, &answer, 512)"#,
    #"res_9_search("example.com", 1, 1, &answer, 512)"#,
    #"dns_search(handle, "example.com", 1, 1, &answer, 512, nil, nil)"#,
    #"res_nquery(state, "example.com", 1, 1, &answer, 512)"#,
    #"res_nsearch(state, "example.com", 1, 1, &answer, 512)"#,
    #"DNSServiceGetAddrInfo(&service, 0, 0, 0, "example.com", answer, nil)"#,
    #"let reach = SCNetworkReachabilityCreateWithName(nil, "example.com")"#,
    "let host = CFHostCreateWithName(nil, name as CFString)",
    "let name = Host(address: address).name", "let name = Host.current().localizedName",
    "let name = NSHost.current().name", "let name = ProcessInfo.processInfo.hostName",
  ]

  /// Everything that loads something takes an address, and that begins as text.
  static let addresses = [
    #"let data = try Data(contentsOf: URL(string: "https://example.com")!)"#,
    "let text = try String(contentsOf: URL(string: address)!, encoding: .utf8)",
    "let page = NSURL(string: address)",
    #"var parts = URLComponents(string: "https://example.com")"#,
    "var parts = URLComponents()", "let parts = NSURLComponents()",
    "let raw = URL(dataRepresentation: bytes, relativeTo: nil)",
    #"let address: URL? = .init(string: "https://example.com")"#,
    "load(.init(dataRepresentation: bytes, relativeTo: nil))",
    #"let address = try URL("https://example.com", strategy: .url)"#,
    "let address = try URL.ParseStrategy().parse(text)",
    "let addresses = texts.compactMap(URL.init)",
    "let addresses = texts.compactMap(URL.init(string:))",
    "let address = try JSONDecoder().decode(URL.self, from: data)",
    "let address = CFURLCreateWithString(nil, text as CFString, nil)",
    "let address = URL(\n  string: \"https://example.com/a/path/that/needs/a/line/of/its/own\")",
    "let parts = NSURLComponents(\n  string: address)",
    "let raw = URL(\n  dataRepresentation: bytes, relativeTo: nil)",
  ]

  @Test(arguments: everywhere)
  func `whatever opens a connection is noticed`(folder: String) throws {
    #expect(try letThrough(Self.connections, in: folder) == [])
  }

  @Test(arguments: everywhere)
  func `so is whatever looks at a certificate`(folder: String) throws {
    #expect(try letThrough(Self.certificates, in: folder) == [])
  }

  /// Two lines tell who has signed a program, and the first tells macOS to stay off the network.
  @Test func `one file looks at certificates, in two lines`() throws {
    let place = "Sources/AAMPlatform/Trust/CodeSignatures.swift"
    let lines = [
      "return SecStaticCodeCheckValidity(code, flags.union(.noNetworkAccess), requirement)",
      "SecCodeCopySigningInformation(code, SecCSFlags(rawValue: flags), &information)",
    ]
    try repository.file(place, lines.joined(separator: "\n") + "\n")
    #expect(try check() == (true, ""))
    #expect(try letThrough(lines, in: "Sources/AAMPlatform/Trust") == [])

    let others =
      Self.certificates + [
        "return SecStaticCodeCheckValidity(code, flags, requirement)"
      ]
    try repository.file(place, others.joined(separator: "\n") + "\n")
    let text = try check().text
    #expect(others.indices.filter { !text.contains("\(place):\($0 + 1):") } == [])
  }

  @Test(arguments: everywhere)
  func `so is whatever asks a server for a name, or makes an address`(folder: String) throws {
    #expect(try letThrough(Self.names + Self.addresses, in: folder) == [])
  }

  static let modules = [
    "import Network", "@preconcurrency import Network", "import struct Network.NWEndpoint",
    "import WebKit", "import CFNetwork", "import MultipeerConnectivity", "import CloudKit",
    "internal import HTTPClient", "@_implementationOnly import HTTPClient",
    "import FoundationExtra",
    "import Foundation; import HTTPClient",
    // The library that looks for updates belongs to one module.
    "import Sparkle",
  ]

  @Test(arguments: everywhere)
  func `a module nobody has looked at is noticed`(folder: String) throws {
    #expect(try letThrough(Self.modules, in: folder) == [])
  }

  /// The command line tool is built from the package, so it could look for updates as well.
  @Test func `only the app may use the module that uses the network`() throws {
    let use = ["import AAMUpdates"]

    for folder in ["Sources/aam", "Sources/AAMPlatform", "Sources/AAMCleanup"] {
      #expect(try letThrough(use, in: folder) == [])
      try repository.file(folder + "/Planted.swift", "")
    }
    #expect(try letThrough(use, in: "App/Sources") == use)
  }

  static let harmless = [
    "import Foundation", "@preconcurrency import AppKit", "import IOKit.pwr_mgt // to ask",
    "public import AAMCore", "import struct Foundation.URL", "import AAMPlatform",
    #"// URLSession, NWConnection and URL(string: "https://example.com") are for others."#,
    "    /// Asks nobody: a WKWebView would load the page.",
    "let data = try Data(contentsOf: settings)", "let file = URL(filePath: path)",
    "let file = URL(\n    fileURLWithPath: path)",
    "case socket(ends: Substring, state: Substring)", "case string(String)",
    "private func connect() throws -> Database {", "let connection = try connect()",
    #"let names = ["com.apple.WebKit.Networking", "curl", "ssh"]"#, "case networkUse",
    "let network = DemoNetwork()", "let networks = [Networks.first]", "let info = socket_fdinfo()",
    "let kind = Int32(SOCKINFO_TCP)", "struct WebContentLinker {}",
    "inet_pton(AF_INET, String(address), &bytes)",
    "let status = SecStaticCodeCreateWithPath(file as CFURL, [], &code)",
    "let rights = SecTaskCopyValuesForEntitlements(task, names, nil)",
    "let text = NSAttributedString(string: name)",
    #"let words = [String].init(repeating: "host", count: 2)"#,
    "let place = HostPlace(host: host, hostPID: 1, location: nil, reference: [:])",
    "let host: Host = CmuxHost(tool: tool)", "let process = AttributedProcess(process: record)",
    "let monitor = Monitor.system(store: store)", "return system(store: nil)",
    "static func system() -> Monitor {", ".font(.system(.callout, design: .monospaced))",
    #"Text("Process (\(count))")"#,
    #"let found = "An import or an edit in progress stops.""#,
  ]

  @Test(arguments: everywhere)
  func `what only sounds like it is not`(folder: String) throws {
    try repository.file(folder + "/Planted.swift", Self.harmless.joined(separator: "\n") + "\n")

    let result = try check()

    #expect(result.text == "")
    #expect(result.isContent)
  }

  /// One line opens a page of System Settings, and one takes the address of a server apart.
  @Test(arguments: [
    (
      "App/Sources/Elsewhere.swift",
      "if let address = URL(string: page + app) { NSWorkspace.shared.open(address) }",
      "if let address = URL(string: page + app) { load(address) }"
    ),
    (
      "Sources/AAMPlatform/Harnesses/OpenCodeCommand.swift",
      "let host = URLComponents(string: address)?.host?.lowercased()",
      "let other = URLComponents(string: address)?.path"
    ),
  ])
  func `two lines make an address and load nothing`(
    path: String, line: String, other: String
  ) throws {
    try repository.file(path, "      \(line)\n")
    #expect(try check() == (true, ""))

    try repository.file(path, "      \(line)\n      \(other)\n")
    #expect(try check().text.contains("\(path):2:"))

    try repository.file(path, "")
    try repository.file("App/Sources/Other.swift", "      \(line)\n")
    #expect(try check().text.contains("App/Sources/Other.swift:1:"))
  }

  // MARK: Other programs

  static let programs = [
    #"let tool = try Process.run(URL(filePath: "/usr/bin/env"), arguments: ["curl", address])"#,
    "let shell = Process()", "let shell: Process = .init()", "let shell = Process.init()",
    "posix_spawn(&child, path, &files, nil, arguments, nil)", "execv(path, arguments)",
    #"let answer = popen("curl example.com", "r")"#, "NSAppleScript(source: text)",
    "let task = try NSUserUnixTask(url: script)",
    #"system("curl example.com")"#, "let status = Darwin.system(command)",
    "if system(command) == 0 {",
    "NSWorkspace.shared.openApplication(at: browser, configuration: options)",
    "let event = NSAppleEventDescriptor.currentProcess()",
  ]

  @Test(arguments: everywhere)
  func `another program is started only where that is done with care`(folder: String) throws {
    #expect(try letThrough(Self.programs, in: folder) == [])
  }

  /// What is looked up needs neither an import nor a name that anybody could notice.
  @Test(arguments: everywhere)
  func `one file only looks something up by its name`(folder: String) throws {
    let lookups = [
      "let library = dlopen(path, RTLD_LAZY)", #"let open = dlsym(library, "connect")"#,
      #"let kind = NSClassFromString("Browser")"#, #"@_silgen_name("connect") func open()"#,
      #"let kind = objc_getClass("Browser")"#,
    ]
    let place = "Sources/AAMPlatform/Launch/SystemJobs.swift"
    try repository.file(place, lookups.joined(separator: "\n") + "\n")

    #expect(try letThrough(lookups, in: folder) == [])
    #expect(try !check().text.contains(place + ":"))
  }

  /// Any of these could do what the app itself must not.
  @Test(arguments: ["Sources/AAMPlatform", "Sources/AAMCleanup"])
  func `only programs somebody has looked at are started there`(folder: String) throws {
    let unknown = [
      #"ToolRunner(URL(fileURLWithPath: "/usr/bin/ssh"), arguments: ["example.com"])"#,
      #"ToolRunner(URL(filePath: "/bin/sh"), arguments: ["-c", "curl example.com"])"#,
      #"let tool = URL(filePath: "/usr/bin/env")"#, #"let tool = "/opt/homebrew/bin/wget""#,
      #"let tool = usr.appending(path: "bin/curl")"#, #"let tool = "/usr/bin/" + name"#,
      #"let tools = ["/bin/ps", "/usr/bin/curl"]"#, #"let tool = "/usr/libexec/PlistBuddy""#,
      #"let browser = "/Applications/Browser.app/Contents/MacOS/Browser""#,
    ]
    let known = [
      #"let tool = "/bin/ps""#, #"let tool = "/usr/bin/nettop""#,
      #"let tool = "/opt/homebrew/bin/cmux""#,
      #"let application = "/OpenCode.app/Contents/MacOS/OpenCode""#,
      #"/// Not `launchctl print`, and no "/usr/bin/curl" either."#, #"let folder = "/usr/lib/""#,
      "let runner = ToolRunner(tool, limit: limit)",
    ]

    #expect(try letThrough(unknown + known, in: folder) == known)
  }

  @Test(arguments: ["Sources/AAMCore", "Sources/aam", "App/Sources"])
  func `nobody else starts any`(folder: String) throws {
    #expect(try letThrough(["let runner = ToolRunner(tool)"], in: folder) == [])
  }

  /// The catalog says what programs are for, and the demo makes some up.
  @Test(arguments: ["Sources/AAMCore", "App/Sources"])
  func `who cannot start one may name it`(folder: String) throws {
    let named = [
      #"let data = DemoProcess(1, "/opt/homebrew/bin/node")"#, #"let files = ["/usr/bin/make"]"#,
    ]

    #expect(try letThrough(named, in: folder) == named)
  }

  /// What slows a process down belongs to the module that ends them. Another one only has to see
  /// through it, to the program it starts.
  @Test func `one tool is run in one module only`() throws {
    let tool = #"let path = "/usr/sbin/taskpolicy""#
    let grammar = #"  "taskpolicy": CommandGrammar(expects: .file),"#

    #expect(try letThrough([tool], in: "Sources/AAMCleanup") == [tool])
    try repository.file("Sources/AAMCleanup/Planted.swift", "")
    #expect(try letThrough([tool, grammar], in: "Sources/AAMCore") == [grammar])
    try repository.file("Sources/AAMCore/Planted.swift", "")
    #expect(try letThrough([tool, grammar], in: "Sources/AAMPlatform") == [])
  }

  /// Whatever runs in a simulator ends with it, and nobody is asked about any of that a second time.
  @Test(arguments: ["Sources/AAMCleanup", "Sources/AAMPlatform", "Sources/aam"])
  func `one file only shuts a simulator down`(folder: String) throws {
    let tool = #"let tool = URL(fileURLWithPath: "/usr/bin/xcrun")"#
    let place = "Sources/AAMCleanup/SimulatorControl.swift"
    try repository.file(place, tool + "\n")

    #expect(try letThrough([tool], in: folder) == [])
    #expect(try !check().text.contains(place + ":"))
    // It may run nothing else either.
    try repository.file(place, #"let tool = "/usr/bin/curl""# + "\n")
    #expect(try check().text.contains(place + ":"))
  }

  // MARK: What it is built from

  @Test(arguments: [
    (["aam": ["AAMPlatform", "AAMUpdates"]], "aam depends on AAMUpdates"),
    (["AAMPlatform": ["AAMCore", "AAMUpdates"]], "AAMPlatform depends on AAMUpdates"),
    (["AAMPlatform": ["AAMCore", "Sparkle"]], "AAMPlatform depends on Sparkle"),
    (["AAMCleanup": ["AAMCore", "AAMUpdates"]], "AAMCleanup depends on AAMUpdates"),
    (["AAMPlatform": ["AAMCleanup"]], "AAMPlatform depends on AAMCleanup"),
    (["AAMCore": ["AAMCleanup"]], "AAMCore depends on AAMCleanup"),
    (["aam": ["AAMPlatform", "AAMCleanup"]], "aam depends on AAMCleanup"),
  ])
  func `what only the app may have no other target depends on`(
    change: [String: [String]], complaint: String
  ) throws {
    try describe(Self.targets.merging(change) { $1 })

    let result = try check()

    #expect(result.text.split(separator: "\n").dropFirst() == [complaint[...]])
    #expect(!result.isContent)
  }

  @Test func `a new package is noticed`() throws {
    try describe(Self.targets, packages: ["swift-argument-parser", "sparkle", "http-client"])

    let result = try check()

    #expect(result.text.contains("http-client"))
    #expect(!result.isContent)
  }

  /// Nobody looks at code that lies anywhere else.
  @Test func `a target with a folder of its own is noticed`() throws {
    try describe(
      Self.targets.merging(["Widget": [], "aam-test-helper": []]) { $1 },
      places: ["Widget": "Widget", "aam-test-helper": "Tests/TestHelper"])

    let result = try check()

    #expect(result.text.split(separator: "\n").dropFirst() == ["Widget lies in Widget"])
    #expect(!result.isContent)
  }

  /// Without an answer nobody knows what the command line tool is built from.
  @Test(arguments: ["", "{}", #"{"dependencies": [], "targets": [{"name": "aam"}]}"#])
  func `an answer that says nothing about the package is no good answer`(answer: String) throws {
    try repository.file("bin/package.json", answer)

    #expect(try !check().isContent)
  }

  @Test(arguments: [
    "  Client:\n    url: https://example.com/client", "  Client: {github: example/client}",
    "      - package: Client", "      - sdk: WebKit.framework",
    "      - framework: Client.framework", "    sources: Client",
    "include: other.yml",
  ])
  func `the app is built from nothing but the package`(line: String) throws {
    try repository.file("App/project.yml", Self.project + line + "\n")

    let result = try check()

    #expect(result.text.contains(line.split(separator: "\n").last ?? ""))
    #expect(!result.isContent)
  }

  // MARK: Processes

  static let signals = [
    "kill(pid, SIGTERM)", "killpg(group, 9)", "application.terminate()",
    "let end = process.terminate",
    "process.interrupt()", "application.forceTerminate()", #"let tool = "/usr/bin/killall""#,
    "setpriority(PRIO_PROCESS, id, 10)", #"let tool = "/usr/sbin/taskpolicy""#, "import AAMCleanup",
  ]

  @Test(arguments: ["Sources/AAMCore", "Sources/AAMPlatform", "Sources/aam"])
  func `whatever ends a process or slows it down is noticed`(folder: String) throws {
    #expect(try letThrough(Self.signals, in: folder) == [])
  }
}
