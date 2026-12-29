import AAMCore
import Testing

/// Interpreters and build tools with a way of their own to be started, and the folders and addresses
/// a script comes from.
extension CommandShapeTests {
  private func label(_ file: String, _ arguments: [String], cwd: String? = nil) -> String {
    program("/opt/bin/" + file, arguments, cwd: cwd).label
  }

  // MARK: Java

  static let launcher = "org.codehaus.plexus.classworlds.launcher.Launcher"

  @Test(arguments: [
    (
      [
        "-cp", "/opt/maven/boot/plexus-classworlds-2.9.0.jar", "-Dmaven.home=/opt", launcher,
        "test",
      ],
      "Maven"
    ),
    // Its daemon starts with the same class.
    (
      ["-cp", "a.jar", "-Dmvnd.home=/opt/mvnd", "-Dmaven.home=/opt/mvnd", launcher], "Maven daemon"
    ),
    (["-jar", "/work/target/surefirebooter-20260101120000000_3.jar", "/work/x"], "Surefire"),
    (["-jar", "/work/target/surefirebooter1234567890123456789.jar", "/work/x"], "Surefire"),
    (["-cp", "a.jar", "org.apache.maven.surefire.booter.ForkedBooter", "/work/x"], "Surefire"),
    (["-Xmx64m", "-jar", "/work/app/gradle/wrapper/gradle-wrapper.jar", "build"], "Gradle"),
    (["-Xms1g", "-jar", "/opt/sbt/bin/sbt-launch.jar"], "sbt"),
    (["-jar", "/Users/me/.cache/sbt/boot/sbt-launch/1.10.7/sbt-launch-1.10.7.jar", "run"], "sbt"),
  ])
  func `what builds and tests projects in Java goes by its own name`(
    arguments: [String], name: String
  ) {
    #expect(label("java", ["java"] + arguments) == name)
  }

  @Test(arguments: [
    (["@/work/app/build/args.txt", "com.example.demo.DemoApplication"], "Java"),
    (["com.example.demo.DemoApplication"], "DemoApplication"),
    (["-ea", "@/work/a.txt", "@/work/b.txt", "com.example.demo.Main", "abc"], "Java"),
    (["-ea", "com.example.demo.Main", "abc"], "demo.Main"),
    (
      [
        "@/Users/me/.gradle/.tmp/gradle-worker-classpath1txt", "-Xmx512m", "-Dfile.encoding=UTF-8",
        "-ea", "worker.org.gradle.process.internal.worker.GradleWorkerMain",
        "Gradle Test Executor 1",
      ], "Java"
    ),
    (
      [
        "-Xmx512m", "-Dfile.encoding=UTF-8", "-ea",
        "worker.org.gradle.process.internal.worker.GradleWorkerMain", "Gradle Test Executor 1",
      ], "Gradle · worker"
    ),
    // The file may name the program as well, and what follows are its arguments then.
    (["@/work/args.txt"], "Java"), (["@abc.def.Hunter2"], "Java"),
    (["@/work/args.txt", "hunter2"], "Java"), (["@/work/args.txt", "Hunter2"], "Java"),
    (["@/work/args.txt", "abc.hunter2"], "Java"), (["@/work/args.txt", "abc/hunter2.jar"], "Java"),
    (["@/work/args.txt", "--token", "abc.Hunter2"], "Java"),
    (["@/work/args.txt", "abc", "com.example.Hunter2"], "Java"),
    (["@/work/args.txt", "-m", "abc/com.example.Hunter2"], "Java"),
    (["@/work/args.txt", "-jar", "hunter2"], "Java"),
  ])
  func `even a class name can be a parameter after a file with more arguments`(
    arguments: [String], name: String
  ) {
    #expect(label("java", ["java"] + arguments) == name)
  }

  // MARK: Folders and addresses

  @Test(arguments: [
    "1.0.0", "v2.3.1", "22", "0.4.2-beta.1", "1.0.0+build.5", "2026.09.12-4852336",
    // A plugin without a version has a part of its commit there, or the whole one, or this word.
    "a1b2c3d4e5f6", "a1b2c3d4e5f6-0f9e8d7c", "1.2.0-a1b2c3d4e5f6",
    "0123456789abcdef0123456789abcdef01234567", "unknown",
  ])
  func `a folder that is only a version says nothing about what is in it`(version: String) {
    let folder = "/Users/me/.claude/plugins/cache/market/example/" + version

    #expect(label("node", ["node", folder + "/server.js"]) == "example/server.js")
    #expect(label("node", ["node", folder + "/dist/index.js"]) == "example/index.js")
  }

  @Test(arguments: ["2fa", "3d-viewer", "2026-report", "v8-tools", "1.x", "facade", "example-1.0"])
  func `a folder with more to it than a version is told`(folder: String) {
    #expect(label("node", ["node", "/work/" + folder + "/server.js"]) == folder + "/server.js")
  }

  @Test func `what lies in a Cellar came with a package`() {
    let cellar = "/opt/homebrew/Cellar/"

    #expect(
      label("node", ["node", cellar + "yarn/1.22.22/libexec/bin/yarn.js", "dev"]) == "yarn dev")
    #expect(
      label("node", ["node", cellar + "example/1.2.0/libexec/server.js"]) == "example/server.js")
    #expect(label("node", ["node", "/work/storefront/tools/yarn.js", "dev"]) == "yarn.js")
  }

  @Test(arguments: [
    (["deno", "run", "-A", "npm:vite", "dev"], "vite"),
    (["deno", "run", "npm:vite@6.0.1"], "vite"), (["deno", "npm:/vite"], "vite"),
    (["deno", "run", "npm:@biomejs/biome@2", "check"], "Biome"),
    (["deno", "run", "-A", "jsr:@std/http/file-server", "abc"], "@std/http/file-server"),
    (["deno", "serve", "jsr:@std/http@1.0.0/file-server"], "@std/http/file-server"),
    (["deno", "run", "npm:"], "Deno"), (["deno", "run", "npm:@hunter2"], "Deno"),
    (["deno", "run", "npm:me:hunter2@example.com/x"], "Deno"),
    (["deno", "run", "npm:example/https://me:hunter2@example.com"], "Deno"),
    (["deno", "run", "--example-option", "npm:hunter2", "npm:vite"], "Deno"),
    // Nobody else knows such an address.
    (["node", "npm:vite"], "node"),
  ])
  func `the address of a package for Deno is told without where it comes from`(
    arguments: [String], name: String
  ) {
    #expect(label(arguments[0], arguments) == name)
  }

  // MARK: Other languages

  @Test(arguments: [
    ("lua5.4", ["lua", "build.lua", "abc"], "build.lua"),
    ("lua", ["lua", "-l", "posix", "-W", "tools/count", "abc"], "count"),
    ("luajit", ["luajit", "-jon", "-O3", "-j", "off", "tools/count", "abc"], "count"),
    ("R", ["/opt/bin/R", "--no-echo", "--no-restore", "--file=analysis.R"], "analysis.R"),
    ("R", ["R", "-g", "Tk", "abc.R", "-f", "tools/count", "--args", "abc"], "count"),
    ("Rscript", ["Rscript", "--vanilla", "analysis.R", "abc"], "analysis.R"),
    ("julia", ["julia", "--project=.", "-t", "4", "train.jl", "abc"], "train.jl"),
    ("julia", ["julia", "-O3", "--threads", "auto", "-L", "setup.jl", "tools/count"], "count"),
    ("julia", ["julia", "-m", "Example", "abc"], "Example"),
    ("pwsh", ["pwsh", "-File", "build.ps1", "abc"], "build.ps1"),
    ("pwsh", ["pwsh", "-NOLOGO", "-nop", "-Ex", "Bypass", "-fi", "tools/count", "abc"], "count"),
    ("pwsh", ["pwsh", "--noprofile", "-wd", "/work", "/WindowStyle", "Hidden", "x.ps1"], "x.ps1"),
    ("pwsh", ["pwsh", "/work/build.ps1", "abc"], "build.ps1"),
    ("dart", ["dart", "--enable-asserts", "tools/count.dart", "abc"], "count.dart"),
    (
      "dart", ["dart", "run", "-D", "x=abc", "--packages", "abc", "tools/count.dart"], "count.dart"
    ),
    ("dart", ["dart", "run", "build_runner", "watch"], "build_runner"),
    ("dart", ["dart", "run", "example:serve", "abc"], "example"),
    ("dart", ["dart", "run", "example@{git: https://me:abc@example.com/x}"], "example"),
    ("dart", ["dart", "pub", "get"], "dart pub"),
    ("dartvm", ["dartvm", "--enable-asserts", "tools/count.dart", "abc"], "count.dart"),
    (
      "dart",
      ["dart", "--packages=/x/package_config.json", "/opt/cache/flutter_tools.snapshot", "run"],
      "Flutter"
    ),
    ("osascript", ["osascript", "-l", "JavaScript", "-so", "tools/count", "abc"], "count"),
    ("osascript", ["osascript", "notify.scpt", "abc"], "notify.scpt"),
  ])
  func `a script in another language is named instead of its interpreter`(
    file: String, arguments: [String], name: String
  ) {
    #expect(label(file, arguments) == name)
  }

  @Test(arguments: [
    (["lua", "-e", "print('a/b')"], "Lua"), (["lua", "-lposix", "-e", "a/b"], "Lua"),
    (["lua", "-", "a/b"], "Lua"), (["luajit", "-O3", "-e", "a/b"], "LuaJIT"),
    (["luajit", "-bl", "a/b.lua"], "LuaJIT"),
    (["R", "-e", "x('a/b')"], "R"), (["R", "--no-save", "a/b.R"], "R"), (["R", "abc"], "R"),
    (["R", "--args", "--file=a/b.R"], "R"), (["R", "--file", "a/b.R"], "R"),
    (["Rscript", "-e", "x('a/b')"], "Rscript"), (["Rscript", "--verbose", "-e", "a/b"], "Rscript"),
    (["julia", "-e", "x(\"a/b\")"], "Julia"), (["julia", "-qE", "1/2"], "Julia"),
    (["julia", "--eval=1/2"], "Julia"), (["julia", "--pri", "1/2"], "Julia"),
    (["pwsh", "-Command", "Get-Example a/b"], "PowerShell"), (["pwsh", "-c", "a/b"], "PowerShell"),
    (["pwsh", "-COMM", "a/b"], "PowerShell"), (["pwsh", "--command", "a/b"], "PowerShell"),
    (["pwsh", "/c", "a/b"], "PowerShell"), (["pwsh", "-NoExit", "-cwa", "a/b"], "PowerShell"),
    (["pwsh", "-CommandWithArgs", "a/b", "x.ps1"], "PowerShell"),
    (["pwsh", "-EncodedCommand", "YWJj/b"], "PowerShell"), (["pwsh", "-e", "a/b"], "PowerShell"),
    (["pwsh", "-enc", "YWJj/b"], "PowerShell"), (["pwsh", "-ec", "YWJj/b"], "PowerShell"),
    (["pwsh", "-ea", "abc", "-c", "a/b"], "PowerShell"), (["pwsh", "-File", "-"], "PowerShell"),
    (["dart", "run", "-e", "x('a/b')"], "Dart"), (["dart", "run", "--eval=1/2"], "Dart"),
    (["dart", "run", "-P", "abc", "-e", "1/2"], "Dart"), (["dart", "run"], "Dart"),
    (["osascript", "-e", "say \"a/b\""], "osascript"), (["osascript", "-ie", "a/b"], "osascript"),
    (["osascript", "-l", "JavaScript", "-e", "a/b", "x.js"], "osascript"),
    (["osascript", "-", "a/b"], "osascript"),
  ])
  func `code in another language is never a name`(arguments: [String], name: String) {
    let program = program("/opt/bin/" + arguments[0], arguments)

    #expect(program.name == name)
    #expect(program.recordedName == name)
  }

  @Test func `only its own file makes something R or a runner of Elixir`() {
    #expect(label("bash", ["bash", "tools/r", "hunter2"]) == "r")
    #expect(label("bash", ["bash", "tools/mix", "hunter2"]) == "mix")
    #expect(label("mix", ["mix", "hunter2"]) == "mix")
  }

  // MARK: Elixir

  /// Erlang runs it, and has its own arguments before that.
  static let erlang = [
    "--", "-root", "/opt/erlang", "-progname", "erl", "--", "-home", "/Users/me", "--", "-noshell",
    "-elixir_root", "/opt/elixir/lib", "-pa", "/opt/elixir/lib/elixir/ebin", "-s", "elixir",
    "start_cli", "--", "--", "-extra",
  ]

  private func beam(_ arguments: [String]) -> Program {
    program("/opt/erlang/erts-17.0/bin/beam.smp", ["/opt/erlang/bin/beam.smp"] + arguments)
  }

  @Test(arguments: [
    (["/opt/bin/mix", "phx.server"], "mix phx.server", "Elixir"),
    (["/opt/bin/mix", "test", "a/b"], "mix test", "Elixir"), (["/opt/bin/mix"], "mix", "Elixir"),
    (["/opt/bin/mix", "me:abc@example.com/x"], "mix", "Elixir"),
    (["--no-halt", "+iex", "-S", "mix", "phx.server"], "mix phx.server", "IEx"),
    (["--no-halt", "+iex"], "IEx", "IEx"), (["--no-halt"], "Elixir", "Elixir"),
    (["--no-halt", "+iex", "--dot-iex", "abc", "--remsh", "me@example.com"], "IEx", "IEx"),
    (["-pa", "abc", "-r", "setup.exs", "tools/count.exs", "abc"], "count.exs", "Elixir"),
    (["-S", "tools/count", "abc"], "count", "Elixir"),
    (["-e", "IO.puts(\"a/b\")", "x.exs"], "Elixir", "Elixir"),
    (["--rpc-eval", "me@example.com", "a/b"], "Elixir", "Elixir"),
    (["+elixirc", "lib/example.ex"], "Elixir", "Elixir"),
  ])
  func `a program in Elixir is named by what stands behind the arguments of Erlang`(
    arguments: [String], name: String, recorded: String
  ) {
    let program = beam(Self.erlang + arguments)

    #expect(program.name == name)
    #expect(program.recordedName == recorded)
  }

  @Test(arguments: [
    (["-root", "/opt/erlang", "--", "-extra", "abc/hunter2"], "beam.smp"),
    (["-root", "/opt/erlang", "--", "-extra"], "beam.smp"),
    (["--", "-s", "storefront", "start"], "beam.smp"),
    (["--", "-s", "rabbit", "boot"], "RabbitMQ"),
    // This is how the build tool of Elixir is called, and nothing else.
    (["-root", "/opt/erlang", "--", "-extra", "/opt/bin/mix", "phx.server"], "mix phx.server"),
  ])
  func `Erlang stays Erlang unless something says that it runs Elixir`(
    arguments: [String], name: String
  ) {
    #expect(beam(arguments).name == name)
  }
}
