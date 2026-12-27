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
    // Nobody can list every option. What follows an unknown one counts if it looks like a file.
    (["node", "--example-option", "value", "report.js"], "report.js"),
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
  ])
  func `the title of another user's process, known in place of its path, is read the same way`(
    title: String, name: String, recorded: String
  ) {
    let program = program(title, [])

    #expect(program.name == name)
    #expect(program.recordedName == recorded)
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
