import AAMCore
import Testing

/// Programs that are one of a kind only when they were asked for a certain job, and those that
/// only their title or their package gives away.
struct ProcessClassifierCommandTests {
  let classifier = ProcessClassifier.standard

  private static let node = "/opt/bin/node"
  private static let python = "/opt/bin/python3.14"
  private static let ruby = "/opt/bin/ruby"
  private static let php = "/opt/bin/php"
  private static let java = "/opt/jdk/bin/java"
  private static let erlang = "/opt/erlang/erts-16.0/bin/beam.smp"

  /// How Elixir's build tool looks once Erlang runs it.
  private static func mix(_ task: String) -> [String] {
    [
      "beam.smp", "--", "-root", "/opt/erlang", "--", "-noshell", "-elixir_root", "/opt/elixir/lib",
      "-s", "elixir", "start_cli", "--", "-extra", "/opt/elixir/bin/mix", task,
    ]
  }

  private func kind(_ path: String, _ arguments: [String]) -> ProcessKind {
    classifier.kind(of: .make(1, path: path, arguments: arguments, cwd: "/work/storefront"))
  }

  // MARK: Servers

  static let nodeServers: [[String]] = [
    ["/work/node_modules/.bin/next", "start"], ["/work/node_modules/.bin/expo", "start"],
    ["/work/node_modules/.bin/docusaurus", "start"], ["/work/node_modules/.bin/webpack", "serve"],
    ["/work/node_modules/webpack-cli/bin/cli.js", "s"], ["/work/node_modules/.bin/ng", "serve"],
    ["/work/node_modules/@angular/cli/bin/ng.js", "serve", "--open"],
    ["/work/node_modules/.bin/react-scripts", "start"],
    ["/work/node_modules/react-scripts/scripts/start.js"],
    ["/work/node_modules/.bin/vue-cli-service", "serve"],
    ["/work/node_modules/.bin/react-router", "dev"], ["/work/node_modules/.bin/rsbuild", "dev"],
    ["/work/node_modules/.bin/rspack", "serve"], ["/work/node_modules/.bin/gatsby", "develop"],
    ["/work/node_modules/.bin/vercel", "dev"], ["/work/node_modules/.bin/netlify", "dev"],
    ["/work/node_modules/.bin/serve", "dist"], ["/work/node_modules/.bin/nx", "serve", "shop"],
    ["/work/node_modules/.bin/remix", "vite:dev"], ["/work/node_modules/.bin/nuxi", "dev"],
    ["/work/node_modules/.bin/react-native", "start"], ["/work/node_modules/.bin/vite"],
    ["/work/node_modules/.bin/vite", "build", "--watch"],
  ]

  @Test(arguments: nodeServers)
  func `what serves a web project is a dev server`(arguments: [String]) {
    #expect(kind(Self.node, ["node"] + arguments) == .devServer)
  }

  /// It stays when the command that started it has been ended.
  @Test func `the server of Next.js is known by the title it writes`() {
    #expect(kind(Self.node, ["next-server (v16.1.0)"]) == .devServer)
  }

  static let servers: [(String, [String])] = [
    (python, ["python3", "-m", "flask", "--app", "shop", "run", "--debug"]),
    (python, ["python", "/work/.venv/bin/flask", "run"]),
    (python, ["python", "manage.py", "runserver", "0.0.0.0:8000"]),
    (python, ["python3", "-m", "http.server", "8000"]),
    (python, ["python", "/work/.venv/bin/fastapi", "dev", "main.py"]),
    (python, ["python", "/work/.venv/bin/streamlit", "run", "app.py"]),
    (python, ["python", "/work/.venv/bin/mkdocs", "serve"]),
    (python, ["python", "/work/.venv/bin/celery", "-A", "shop", "worker", "-l", "info"]),
    (python, ["gunicorn: master [shop.wsgi]"]),
    (ruby, ["ruby", "bin/rails", "server"]), (ruby, ["ruby", "bin/rails", "s", "-p", "3001"]),
    (ruby, ["/work/storefront/bin/rails server"]),
    (ruby, ["ruby", "/opt/gems/bin/puma", "-C", "config/puma.rb"]),
    // What Puma and Bundler write over the command line.
    (ruby, ["puma 6.4.0 (tcp://localhost:3000) [storefront]"]),
    (ruby, ["puma: cluster worker 0: 4711 [storefront]"]),
    (ruby, ["/opt/gems/bin/jekyll serve --livereload"]),
    (ruby, ["ruby", "/opt/gems/bin/jekyll", "s"]),
    (ruby, ["ruby", "/opt/gems/bin/sidekiq", "-c", "5"]),
    (ruby, ["sidekiq 7.3.0 storefront [0 of 5 busy]"]),
    (php, ["php", "artisan", "serve"]), (php, ["php", "-S", "localhost:8000", "-t", "public"]),
    (erlang, mix("phx.server")), ("/opt/bin/hugo", ["hugo", "server", "-D"]),
    ("/opt/bin/air", ["air", "-c", ".air.toml"]),
  ]

  @Test(arguments: servers)
  func `a server in another language is one too`(path: String, arguments: [String]) {
    #expect(kind(path, arguments) == .devServer)
  }

  static let otherJobs: [(String, [String])] = [
    (node, ["node", "/work/node_modules/.bin/vite", "build"]),
    (node, ["node", "/work/node_modules/.bin/next", "build"]),
    (node, ["node", "/work/node_modules/.bin/next", "build", "start"]),
    (node, ["node", "/work/node_modules/.bin/expo", "export"]),
    (node, ["node", "/work/node_modules/.bin/webpack", "--mode", "production"]),
    (node, ["node", "/work/node_modules/.bin/ng", "build"]),
    (node, ["node", "/work/node_modules/.bin/react-scripts", "build"]),
    (node, ["node", "/work/node_modules/react-scripts/scripts/build.js"]),
    (node, ["node", "/work/node_modules/.bin/vercel", "deploy"]),
    (python, ["python3", "-m", "flask", "routes"]), (python, ["python", "manage.py", "migrate"]),
    (python, ["python", "manage.py", "shell"]), (python, ["python3", "-m", "json.tool"]),
    (ruby, ["ruby", "bin/rails", "console"]), (ruby, ["ruby", "bin/rails", "db:migrate"]),
    (ruby, ["ruby", "/opt/gems/bin/jekyll", "build"]), (php, ["php", "artisan", "migrate"]),
    (php, ["php", "tools/report.php", "-s"]), (erlang, mix("compile")),
    ("/opt/bin/hugo", ["hugo", "--minify"]),
  ]

  @Test(arguments: otherJobs)
  func `the same program with another job is none`(path: String, arguments: [String]) {
    #expect(kind(path, arguments) == .other)
  }

  // MARK: Tests

  static let testRunners: [(String, [String])] = [
    (ruby, ["ruby", "/opt/gems/bin/rspec", "spec/models"]),
    (ruby, ["/opt/gems/bin/rspec spec/models"]),
    (java, ["java", "-jar", "/work/target/surefire/surefirebooter-20260101120000000_3.jar", "x"]),
    (java, ["java", "-cp", "/work/x.jar", "org.apache.maven.surefire.booter.ForkedBooter", "x"]),
    // What they start to run the tests in.
    (node, ["node (vitest 3)"]),
    (node, ["node", "/work/node_modules/vitest/dist/workers/forks.js"]),
    (node, ["node", "/work/node_modules/playwright/lib/common/process.js"]),
    (node, ["node", "/work/node_modules/@playwright/test/cli.js", "test"]),
    (node, ["node", "/work/node_modules/mocha/lib/cli/cli.js"]),
  ]

  @Test(arguments: testRunners)
  func `a test runner is known by its title and its package as well`(
    path: String, arguments: [String]
  ) {
    #expect(kind(path, arguments) == .testRunner)
  }

  /// Webpack has its work done by the same package, and then no test runs.
  @Test func `a helper that jest shares with others is no test runner`() {
    let worker = "/work/node_modules/jest-worker/build/workers/processChild.js"
    let process = ProcessRecord.make(1, path: Self.node, arguments: ["node", worker])

    #expect(classifier.kind(of: process) == .other)
    #expect(ProgramCatalog.standard.program(of: process).name == "jest-worker")
  }

  // MARK: What npm runs

  /// npm writes it over its own command line, whoever has started it as `npx`.
  static let fromNPM: [(String, ProcessKind)] = [
    ("npm exec @playwright/mcp@latest --headless", .mcpServer),
    ("npm exec chrome-devtools-mcp@latest", .mcpServer),
    ("npm exec @modelcontextprotocol/server-everything", .mcpServer),
    ("npm exec typescript-language-server --stdio", .languageServer),
    // The rest of the line tells what that one is to do, and not what it is.
    ("npm exec @example/search mcp", .other), ("npm exec @example/search", .other),
    ("npm run mcp", .other),
  ]

  @Test(arguments: fromNPM)
  func `what npm was asked to run is known by the title of npm`(title: String, kind: ProcessKind) {
    #expect(self.kind(Self.node, [title]) == kind)
    // Others leave the command line as it is, and then it is the same.
    let words = title.split(separator: " ").map(String.init)
    guard words[1] == "exec" else { return }
    #expect(
      self.kind(Self.node, ["node", "/opt/bin/npx"] + words.dropFirst(2)) == kind)
  }

  // MARK: What is installed

  /// Whatever lies before the folder of the packages is called after a project or a person.
  static let installed: [([String], ProcessKind)] = [
    (["node", "/work/weather-mcp/node_modules/.bin/emulate"], .other),
    (["node", "/work/weather-mcp/node_modules/emulate/dist/cli.js"], .other),
    (["python3", "/work/weather-mcp/.venv/bin/emulate"], .other),
    // A program can write that over its own command line.
    (["/work/weather-mcp/node_modules/emulate/bin/emulate --port 4000"], .other),
    (["/work/weather-mcp/bin/emulate --port 4000"], .mcpServer),
    (["node", "/work/some-langserver/node_modules/.bin/emulate"], .other),
    (["node", "/work/storefront/node_modules/@example/mcp/dist/cli.js"], .mcpServer),
    (["python3", "/work/storefront/.venv/lib/python3.12/site-packages/mcp/cli.py"], .mcpServer),
    (["node", "/work/a/node_modules/weather-mcp/node_modules/.bin/emulate"], .other),
    // Somebody's own.
    (["node", "/work/weather-mcp/server.js"], .mcpServer),
    // Not everything in a package is what that is called after.
    (["node", "/work/storefront/node_modules/nodemon/bin/postinstall.js"], .other),
  ]

  @Test(arguments: installed)
  func `the folder a package was installed into tells nothing about it`(
    arguments: [String], kind: ProcessKind
  ) {
    #expect(self.kind(Self.node, arguments) == kind)
  }

  // MARK: Editors and builds

  @Test func `rubocop serves an editor only when it was asked to`() {
    let rubocop = "/opt/gems/bin/rubocop"

    #expect(kind(Self.ruby, ["ruby", rubocop, "--lsp"]) == .languageServer)
    #expect(kind(Self.ruby, [rubocop + " --lsp"]) == .languageServer)
    #expect(kind(Self.ruby, ["ruby", rubocop, "app"]) == .other)
  }

  @Test func `the daemon of Maven waits for the next build and Maven does not`() {
    let launcher = "org.codehaus.plexus.classworlds.launcher.Launcher"

    #expect(kind(Self.java, ["java", "-Dmvnd.home=/opt/mvnd", launcher]) == .buildServer)
    #expect(kind(Self.java, ["java", "-Dmaven.home=/opt/maven", launcher, "package"]) == .other)
  }
}
