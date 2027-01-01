import AAMCore
import Testing

/// What a command line really runs, seen through the name the program gets.
struct CommandShapeTests {
  static let frameworkPython =
    "/opt/homebrew/Cellar/python@3.14/3.14.2/Frameworks/Python.framework/Versions/3.14/Resources/"
    + "Python.app/Contents/MacOS/Python"
  static let xcodePython =
    "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/"
    + "Resources/Python.app/Contents/MacOS/Python"

  func program(_ path: String, _ arguments: [String], cwd: String? = nil) -> Program {
    ProgramCatalog.standard.program(of: .make(1, path: path, arguments: arguments, cwd: cwd))
  }

  // MARK: Scripts

  @Test(arguments: ["--", "-b", "-x-"], ["-batch.zsh", "+batch.zsh", "-task", "+task"])
  func `zsh takes the first word after options as a file unless reading standard input`(
    end: String, file: String
  ) {
    let tail = [end, file, "private.sh"]
    let script = program("/bin/zsh", ["zsh", "-f"] + tail)
    #expect(script.label == file)
    #expect(script.recordedName == "zsh")
    let stdin = program("/bin/zsh", ["zsh", "-fs"] + tail)
    #expect(stdin.label == "zsh")
    #expect(stdin.recordedName == "zsh")
  }

  @Test(arguments: ["-", "+", "--", "+-", "-token=value", "+job?key=private", "-host:private"])
  func `zsh shows neither stacked markers nor sensitive operands as scripts`(word: String) {
    let shell = program("/bin/zsh", ["zsh", "-b", word, "private.sh"])
    #expect(shell.label == "zsh")
  }

  @Test(arguments: [
    ["--shinstdin"], ["--SHIN_STDIN"], ["-o", "Shin_Stdin"], ["-oSHINSTDIN"],
    ["+o", "NO_SHIN_STDIN"], ["+xoNo_ShinStdin"], ["+-no-shin-stdin"],
    ["--stdin"], ["+o", "no_stdin"], ["+s", "-xs"], ["--no-stdin", "-xo", "stdin"],
    ["-s", "--", "+s"], ["-s", "-b", "+s"], ["-s", "-x-", "+s"], ["-sc", "+s"],
  ])
  func `zsh reading standard input keeps positional parameters private`(options: [String]) throws {
    let shell = ProcessRecord.make(
      200, path: "/bin/zsh", arguments: ["zsh", "-f"] + options + ["private.sh"])
    let scene = VerdictScene(processes: [shell])
    let profile = try #require(scene.profile(of: 200))
    #expect(profile.program.label == "zsh")
    #expect(profile.program.recordedName == "zsh")
    let dialog = try #require(scene.proposal(ending: 200))
    #expect(!dialog.title.contains("private.sh"))
  }

  @Test(arguments: [
    ["+o", "SHIN_STDIN"], ["+oShinStdin"], ["--no-shin-stdin"], ["+-shin-stdin"],
    ["-s", "+s"], ["-xs", "+xo", "stdin"], ["-soNO_SHIN_STDIN"],
    ["--stdin", "--no-stdin"], ["+o", "NO_STDIN", "-o", "no_shin_stdin", "--"],
  ])
  func `zsh names the script when the last setting turns off standard input`(options: [String]) {
    let shell = program("/bin/zsh", ["zsh", "-f"] + options + ["batch.zsh", "private.sh"])
    #expect(shell.name == "batch.zsh")
    #expect(shell.recordedName == "zsh")
  }

  @Test func `the Kotlin preloader names the compiler only in the main class position`() {
    let java = ["java", "-cp", "kotlin-preloader.jar", "org.jetbrains.kotlin.preloading.Preloader"]
    let compiler = "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler"
    let prefix = java + ["-cp", "kotlin-compiler.jar"]
    #expect(program("/opt/java", prefix + [compiler, "Example.kt"]).name == "Kotlin compiler")
    #expect(program("/opt/java", ["java", compiler]).name == "Kotlin compiler")
    #expect(program("/opt/java", prefix + ["example.Tool", compiler]).name == "Preloader")
  }

  @Test(arguments: [
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/.bin/vite"], "vite"),
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/vite/bin/vite.js"], "vite"),
    ("/opt/bin/node", ["/opt/bin/node", "scripts/report.mjs", "--token", "abc"], "report.mjs"),
    ("/opt/bin/python3.14", ["python3.14", "/work/churn-model/train.py"], "train.py"),
    (frameworkPython, [frameworkPython, "train.py", "--epochs", "3"], "train.py"),
    (xcodePython, ["python3", "train.py"], "train.py"),
    ("/opt/bin/python3", ["python3", "-m", "churn.train"], "churn.train"),
    ("/bin/bash", ["/bin/bash", "./deploy.sh", "production"], "deploy.sh"),
    ("/bin/zsh", ["-zsh", "tools/release"], "release"),
    ("/opt/bin/ruby", ["ruby", "bin/import-orders"], "import-orders"),
    ("/usr/bin/perl5.34", ["perl", "-w", "count.pl"], "count.pl"),
    ("/opt/bin/deno", ["deno", "run", "--allow-net", "sync.ts"], "sync.ts"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsx", "watch", "jobs/sync.ts"], "sync.ts"),
    ("/opt/bin/php", ["php", "artisan", "queue:work"], "artisan"),
  ])
  func `a script is named instead of its interpreter`(
    path: String, arguments: [String], name: String
  ) {
    #expect(program(path, arguments).name == name)
  }

  @Test(arguments: [
    (["node", "--require", "./hook.js", "--import", "./loader.mjs", "report.js"], "report.js"),
    (["node", "--max-old-space-size=4096", "-r", "dotenv/config", "report.js"], "report.js"),
    (["perl", "-i.bak", "-MFile::Find", "convert.pl"], "convert.pl"),
    // Only a known option tells us that `value` cannot itself be the script.
    (["node", "--example-option", "value", "report.js"], "node"),
    (["node", "--require", "value", "report.js"], "report.js"),
    (["node", "--watch", "value", "report.js"], "value"),
    (["python3", "-W", "ignore", "-X", "dev", "train.py"], "train.py"),
    (["python3", "-OOu", "-Wignore", "train.py"], "train.py"),
    (["python3", "-um", "churn.train"], "churn.train"),
    (["python3", "-mchurn.train"], "churn.train"),
    (["bash", "-o", "pipefail", "-eu", "deploy.sh"], "deploy.sh"),
    (["bash", "+x", "deploy.sh"], "deploy.sh"),
    (["bash", "--", "deploy.sh"], "deploy.sh"),
    (["ruby", "-I", "lib", "-rjson", "orders.rb"], "orders.rb"),
  ])
  func `the value of an option is never taken for the script`(arguments: [String], name: String) {
    #expect(program("/opt/bin/" + arguments[0], arguments).name == name)
  }

  @Test(arguments: [
    (["node", "-e", "require('./abc')"], "node"),
    (["node", "--eval=require('./abc')"], "node"),
    (["node", "-pe", "process.env.abc", "abc.js"], "node"),
    (["node", "-", "abc.js"], "node"),
    (["python3", "-c", "import abc; abc.run()", "abc.py"], "Python"),
    (["python3.14", "-uc", "print('abc')"], "Python"),
    (["zsh", "-lc", "deploy.sh --token abc"], "zsh"),
    (["bash", "-euo", "pipefail", "-c", "deploy.sh --token abc"], "bash"),
    (["bash", "-s", "--", "--token", "abc"], "bash"),
    (["perl", "-ne", "print if /abc/"], "perl"),
    (["ruby", "-e", "puts 'abc'"], "ruby"),
    (["deno", "eval", "console.log('abc')"], "Deno"),
    (["npx", "-c", "example --token abc"], "npx"),
    (["npm", "exec", "--call", "example --token abc"], "npm"),
    (["python3", "-m", "abc; import os"], "Python"),
    (["java", "com.example.Main --token abc"], "Java"),
    // Nothing to run at all.
    (["node"], "node"), (["python3"], "Python"), (["-zsh"], "zsh"), (["pnpm"], "pnpm"),
  ])
  func `code on a command line is never taken for a name`(arguments: [String], name: String) {
    let program = program("/opt/bin/" + arguments[0].drop { $0 == "-" }, arguments)

    #expect(program.name == name)
    #expect(program.recordedName == name)
  }

  @Test(arguments: [
    ["node", "/work/a\nb.js"], ["node", "/work/\u{1B}[31m.js"],
    ["node", "/work/" + String(repeating: "a", count: 200) + ".js"],
    ["node", "https://me:abc@example.com/tool.js"],
    ["npx", "https://me:abc@example.com/tool.tgz"], ["npx", "github:example/tool#abc"],
    ["npx", "--example-option", "abc", "tool"], ["pnpm", "--example-option", "abc", "dev"],
    ["pnpm", "TOKEN=abc"],
  ])
  func `what cannot be a name is not shown as one`(arguments: [String]) {
    #expect(program("/opt/bin/" + arguments[0], arguments).name == arguments[0])
  }

  // MARK: Package runners

  @Test(arguments: [
    (["npm", "exec", "--", "example-tool@2", "--api-key", "abc"], "example-tool"),
    (["npx", "-y", "-p", "example-package", "example-tool"], "example-tool"),
    (["npx", "@example/tool@latest"], "@example/tool"),
    (["pnpm", "dlx", "example-tool"], "example-tool"),
    (["pnpm", "exec", "tsx", "jobs/sync.ts"], "sync.ts"),
    (["bunx", "example-tool"], "example-tool"),
    (["uvx", "--from", "example-package", "example-tool==1.2"], "example-tool"),
    (["uv", "tool", "run", "example-tool"], "example-tool"),
    (["uv", "run", "--with", "numpy", "train.py"], "train.py"),
    (["uv", "run", "python", "-u", "train.py"], "train.py"),
    (["uv", "run", "-m", "churn.train"], "churn.train"),
    // Scripts of a package, and what the package manager does itself.
    (["npm", "run", "dev", "--", "--token", "abc"], "npm run dev"),
    (["npm", "test"], "npm test"),
    (["pnpm", "dev"], "pnpm dev"),
    (["pnpm", "--filter", "web", "run", "build:web"], "pnpm build:web"),
    (["yarn", "workspace", "web", "dev"], "yarn dev"),
    (["bun", "run", "dev"], "bun run dev"),
    (["bun", "run", "jobs/sync.ts"], "sync.ts"),
    (["uv", "sync"], "uv sync"),
  ])
  func `a runner is named by what it runs`(arguments: [String], name: String) {
    #expect(program("/opt/bin/" + arguments[0], arguments).name == name)
  }

  @Test(arguments: [
    (["node", "/opt/bin/pnpm", "dev"], "pnpm dev"),
    (["node", "/opt/lib/node_modules/corepack/dist/pnpm.js", "dev"], "pnpm dev"),
    (["node", "/opt/lib/node_modules/npm/bin/npm-cli.js", "run", "dev"], "npm run dev"),
    (["node", "/work/storefront/.yarn/releases/yarn-4.12.0.cjs", "dev"], "yarn dev"),
    (["node", "/work/node_modules/tsx/dist/cli.mjs", "jobs/sync.ts"], "sync.ts"),
  ])
  func `a runner that is a script itself is followed further`(arguments: [String], name: String) {
    #expect(program("/opt/bin/node", arguments).name == name)
  }

  // MARK: Java and .NET

  @Test(arguments: [
    (["java", "-Xmx2g", "-cp", "a.jar:b.jar", "com.example.billing.InvoiceJob"], "InvoiceJob"),
    (["java", "-jar", "/opt/ledger/ledger.jar", "--token", "abc"], "ledger.jar"),
    (["java", "-p", "mods", "-m", "com.example.app/com.example.app.InvoiceJob"], "InvoiceJob"),
    // Every other program starts with a class called Main.
    (["java", "-cp", "a.jar", "com.example.billing.Main"], "billing.Main"),
    (["java", "-cp", "a.jar", "com.example.billing.MainKt"], "billing.MainKt"),
    (["dotnet", "/work/api/bin/Debug/net10.0/Example.Api.dll"], "Example.Api.dll"),
    (["dotnet", "exec", "--runtimeconfig", "x.json", "Example.Api.dll"], "Example.Api.dll"),
    (["dotnet", "watch", "run"], "dotnet watch"),
  ])
  func `Java and .NET are named by what they run`(arguments: [String], name: String) {
    #expect(program("/opt/bin/" + arguments[0], arguments).name == name)
  }

  // MARK: Names that say nothing by themselves

  static let generic: [(arguments: [String], cwd: String?, name: String)] = [
    (["node", "/work/storefront/server/index.js"], nil, "server/index.js"),
    (["node", "dist/index.js"], "/work/storefront", "storefront/index.js"),
    (["node", "./src/main.ts"], "/work/storefront/", "storefront/main.ts"),
    (["node", "../api/src/server.ts"], "/work/storefront/web", "api/server.ts"),
    (["node", "/work/node_modules/@acme/tools/dist/cli.js"], nil, "@acme/tools/cli.js"),
    (
      ["node", "/work/node_modules/.pnpm/example@1.0.0/node_modules/example/lib/run.js"], nil,
      "example/run.js"
    ),
    (["node", "."], "/work/storefront", "storefront"),
    // Nobody knows the folder.
    (["node", "server.js"], nil, "server.js"),
    // Only these few names are generic.
    (["node", "/work/storefront/server/worker.js"], nil, "worker.js"),
  ]

  @Test(arguments: generic)
  func `a script with a generic name is told apart by its folder`(
    arguments: [String], cwd: String?, name: String
  ) {
    #expect(program("/opt/bin/node", arguments, cwd: cwd).name == name)
  }

  // MARK: Titles

  @Test(arguments: [
    ("/opt/bin/node", ["next-server (v16.5.3)", "", ""], "Next.js"),
    ("/opt/bin/node", ["node (vitest 3)", ""], "vitest"),
    ("/opt/bin/node", ["npm exec @example/tool@latest --api-key abc", "", ""], "@example/tool"),
    ("/opt/bin/node", ["npm run dev", "", ""], "npm run dev"),
    ("/opt/bin/node", ["claude"], "Claude Code"),
    ("/opt/bin/ruby", ["puma 7.1.0 (tcp://localhost:3000) [storefront]", ""], "puma"),
    ("/opt/bin/node", ["example-worker: job abc", ""], "example-worker"),
    ("/opt/jdk/bin/java", ["bazel(storefront)", "-server", "-jar", "A.jar"], "Bazel server"),
  ])
  func `a program that writes a title over its command line is named by its first word`(
    path: String, arguments: [String], name: String
  ) {
    #expect(program(path, arguments).name == name)
  }

  @Test(arguments: [
    ("npm run deploy-customer", "npm run deploy-customer", "npm"),
    ("npm exec example-tool@latest --api-key abc", "example-tool", "npm"),
    ("node (storefront-worker)", "storefront-worker", "node"),
    ("node (vitest 3)", "vitest", "vitest"),
    ("next-server (v16.5.3)", "Next.js", "Next.js"),
    ("-zsh", "zsh", "zsh"),
    ("Example Driver (customer.driver)", "Example Driver", "Example Driver"),
    ("example-queue [storefront]", "example-queue", "example-queue"),
    // The kernel cuts the name of a file, and this one is `Example Browser for Testing`.
    ("Example Browser fo", "Example Browser fo", "Example Browser fo"),
    ("1Example Helper", "1Example Helper", "1Example Helper"),
    // What else follows the name are arguments, and none of them may get out.
    ("redis-server 127.0.0.1:6379", "Redis", "Redis"), ("redis-server *:6379", "Redis", "Redis"),
    ("example --token abc/hunter2", "example", "example"),
    ("bin/example abc/hunter2", "example", "example"), ("example hunter2", "example", "example"),
    ("Example me@example.com", "Example", "Example"),
    ("Example TOKEN=hunter2", "Example", "Example"),
  ])
  func `the title of another user's process, known in place of its path, is read the same way`(
    title: String, name: String, recorded: String
  ) {
    let program = program(title, [])

    #expect(program.name == name)
    #expect(program.recordedName == recorded)
  }

  /// It comes from the system and not from the program, so whatever is in there belongs to it.
  @Test(arguments: [
    ("/Users/me/bin/My Tools/example", "example"), ("/opt/bin/example tool", "example tool"),
    ("/Library/Example Tools/bin/Example Helper", "Example Helper"),
    ("/work/my shop -old/example", "example"),
  ])
  func `a path is no title, whatever spaces it has`(path: String, name: String) {
    #expect(program(path, []).name == name)
    #expect(program(path, [path, "--token", "abc/hunter2"]).name == name)
  }

  /// Bundler writes the path of the program it runs and all its arguments over its command line,
  /// as one string.
  static let pathTitles: [(title: String, cwd: String?, name: String)] = [
    ("/opt/gems/bin/example spec/models/user_spec.rb", nil, "example"),
    ("/opt/gems/exe/example app/models", "/work/storefront", "example"),
    ("/work/storefront/script/worker --queue a/b", nil, "worker"),
    // Nothing behind the path counts, whatever is in it.
    ("/opt/gems/bin/example --token abc/hunter2", nil, "example"),
    ("/opt/gems/bin/example --url https://me:abc@example.com/x", nil, "example"),
    ("/opt/gems/bin/example --with /opt/bin/python3", nil, "example"),
    ("/opt/gems/bin/server --token abc/hunter2", nil, "gems/server"),
    // Only the folder it works in may have spaces in it.
    ("/work/my shop/bin/example spec/models", "/work/my shop", "example"),
    ("/work/my shop/tools/worker --queue a/b", "/work/my shop/", "worker"),
    ("/work/my shop/tools/worker.rb app/models", "/work/my shop", "worker.rb"),
  ]

  @Test(arguments: pathTitles)
  func `a title that begins with a path is named by the path alone`(
    title: String, cwd: String?, name: String
  ) {
    let program = program("/opt/ruby/bin/ruby", [title, "", "", ""], cwd: cwd)

    #expect(program.name == name)
    #expect(program.recordedName == "ruby")
  }

  @Test(arguments: [
    "rspec spec/models/user_spec.rb", "rubocop app/models", "sidekiq -C config/sidekiq.yml",
    "jekyll serve --source docs/site",
  ])
  func `what developers in Ruby start through Bundler every day is explained`(command: String) {
    let process = ProcessRecord.make(
      1, path: "/opt/ruby/bin/ruby", arguments: ["/opt/gems/bin/" + command, "", ""])
    let name = command.prefix { $0 != " " }

    #expect(ProgramCatalog.standard.program(of: process).recordedName == name)
    #expect(ProgramCatalog.standard.note(on: process) != nil)
  }

  @Test(
    arguments: [
      // The path may go on behind the first space.
      ("/Users/me/My Gems/bin/example spec/models", nil),
      ("/work/storefront/my gems/bin/example spec/models", "/work/storefront"),
      ("/work/my shop/tools/worker --queue a", "/work/my"),
      ("/work/storefront/worker --token abc/hunter2", nil),
      // Nearly everything a person has lies in these, so they say nothing about where it ends.
      ("/Users/me/My Tools/worker --queue a", "/Users/me"),
      ("/Users/me/My Tools/worker --queue a", "/"),
    ] as [(String, String?)])
  func `a path that nobody can tell the end of is no name`(title: String, cwd: String?) {
    #expect(program("/opt/ruby/bin/ruby", [title, "", "", ""], cwd: cwd).name == "ruby")
  }

  @Test func `a program that was only called by another path is named by that`() {
    let cursor = ["/opt/bin/example-agent", "--use-system-ca", "/opt/example-agent/index.js"]

    #expect(program("/opt/example-agent/node", cursor).name == "example-agent")
    #expect(program("/opt/ruby/bin/ruby", ["/opt/gems/bin/example", "", ""]).name == "example")
  }

  @Test(arguments: ["/work/storefront/script/worker --queue x", "/work/storefront/script/worker"])
  func `a title that begins with a path tells where the script is`(title: String) {
    let process = ProcessRecord.make(
      1, path: "/opt/ruby/bin/ruby", arguments: [title, "", ""], cwd: "/work/storefront")

    #expect(
      ProgramCatalog.standard.sentence(
        for: process, belonging: .unknown, project: Project(root: "/work/storefront"))
        == "worker, a script of storefront.")
  }

  /// A title is one string. What an option takes can have a space in it, and so can a path.
  @Test(
    arguments: [
      ("npm exec --package my abc/hunter2 example", nil, "npm"),
      ("npm exec --package=my abc/hunter2 example", nil, "npm"),
      ("node --title my abc/hunter2.js server.js", nil, "node"),
      ("ruby -I/work/my abc/hunter2 tools/count", nil, "ruby"),
      ("node --example-option my abc/hunter2.js", nil, "node"),
      ("node /Users/me/My Project/worker.js", nil, "node"),
      ("npm exec /Users/me/My Tools/example abc", nil, "npm"),
      ("node  abc/hunter2", nil, "node"),
      ("node /work/storefront/my tools/bin/worker abc", "/work/storefront", "node"),
      // Here it is certain where the path ends.
      ("node /work/storefront/worker.js --token abc/hunter2", nil, "worker.js"),
      ("node /work/storefront/tools/worker", nil, "worker"),
      ("node /work/storefront/tools/worker --queue a/b", "/work/storefront", "worker"),
      ("node /work/my shop/tools/worker --queue a/b", "/work/my shop", "worker"),
      ("node /opt/gems/bin/example spec/models", nil, "example"),
      ("npm exec -- example --token abc/hunter2", nil, "example"),
    ] as [(String, String?, String)])
  func `in a title only what cannot go on behind a space is a name`(
    title: String, cwd: String?, name: String
  ) {
    let file = title.hasPrefix("ruby") ? "ruby" : "node"

    #expect(program("/opt/bin/" + file, [title, "", ""], cwd: cwd).name == name)
  }

  /// What stands in a title is written over everything, so a program with arguments behind the
  /// first word has none. Somebody has only called it by another name then.
  @Test(arguments: [
    ["abc", "report.js"], ["abc def", "report.js"], ["/work/my tools/abc def", "report.js"],
    ["npm run abc", "report.js"], ["", "report.js"],
  ])
  func `a first word with arguments behind it is no title`(arguments: [String]) {
    #expect(program("/opt/bin/node", arguments).name == "report.js")
  }

  @Test func `the kind of a program is told by the path in its title, too`() {
    func kind(_ title: String) -> ProcessKind {
      ProcessClassifier.standard.kind(
        of: .make(1, path: "/opt/ruby/bin/ruby", arguments: [title, "", ""]))
    }

    #expect(kind("/opt/gems/bin/example spec/vite") == .other)
    #expect(kind("/opt/gems/bin/vitest spec/example") == .testRunner)
    #expect(kind("/opt/gems/bin/example-mcp --token a/b") == .mcpServer)
  }

  // MARK: What may be stored

  @Test(arguments: [
    (["node", "/work/storefront/scripts/report.mjs"], "node"),
    (["node", "/work/node_modules/@acme/tools/dist/cli.js"], "node"),
    (["node", "example-worker"], "node"),
    (["python3.14", "train.py"], "Python"),
    (["python3", "-m", "churn.train"], "Python"),
    (["bash", "deploy.sh"], "bash"),
    (["java", "-cp", "a.jar", "com.example.billing.InvoiceJob"], "Java"),
    (["dotnet", "Example.Api.dll"], ".NET"),
    (["pnpm", "dev"], "pnpm"),
    (["npm", "run", "deploy-customer"], "npm"),
    (["npx", "example-tool"], "npx"),
    (["uv", "run", "train.py"], "uv"),
  ])
  func `a script nobody knows is stored as its interpreter`(arguments: [String], recorded: String) {
    let program = program("/opt/bin/" + arguments[0], arguments)

    #expect(program.recordedName == recorded)
    #expect(program.name != recorded)
  }

  @Test func `a title nobody knows is not stored either`() {
    #expect(program("/opt/bin/node", ["example-worker: abc", ""]).recordedName == "node")
  }

  @Test func `a title that does not begin with a name is not shown`() {
    #expect(program("/opt/bin/node", ["TOKEN=abc example", ""]).name == "node")
  }
}
