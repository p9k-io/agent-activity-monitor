/// The tools around code: what helps an editor, checks, serves and tests it.
extension ProgramCatalog {
  // MARK: Language servers

  static let languageServers: [Entry] = [
    // It is a file of the compiler's package, and so is the one that fetches types for it.
    languageServer(
      "tsserver",
      files: [
        "tsserver", "typescript/tsserver", "typingsInstaller", "typescript/typingsInstaller",
      ],
      "JavaScript and TypeScript"),
    // Since version 7 the compiler itself does this for editors.
    languageServer(
      "TypeScript server", files: ["tsc", "tsgo"], commands: ["--lsp"], "JavaScript and TypeScript"
    ),
    languageServer("typescript-language-server", "JavaScript and TypeScript"),
    languageServer("gopls", "Go"),
    languageServer("rust-analyzer", "Rust"),
    languageServer("clangd", "C and C++"),
    languageServer("Pyright server", files: ["pyright-langserver"], "Python"),
    languageServer("ruff server", files: ["ruff"], commands: ["server"], "Python"),
    languageServer("lua-language-server", "Lua"),
    languageServer("sourcekit-lsp", "Swift"),
    languageServer("SourceKitService", "Swift"),
    languageServer("vscode-eslint-language-server", "JavaScript and TypeScript"),
    languageServer(
      "Biome language server", files: ["biome"], commands: ["lsp-proxy"],
      "JavaScript and TypeScript"),
  ]

  /// An editor or an agent starts it for a project and keeps asking it about the code.
  private static func languageServer(
    _ name: String, files: [String]? = nil, commands: Set<String> = [], _ language: String
  ) -> Entry {
    Entry(
      name, files: files, commands: commands, isScript: true,
      "Helps a code editor complete and check \(language) code.",
      busyWhen: "it reads a project for the first time or many files change",
      lost: "Completion and hints pause in the editor.",
      startsAgain: "the editor starts it again", comesBack: .byItself)
  }

  // MARK: Checks

  static let checks: [Entry] = [
    checkServer(
      "eslint_d", "Checks JavaScript code, and waits about 15 minutes for the next check.",
      startsAgain: "the next check starts it again"),
    checkServer(
      "Biome daemon", files: ["biome"], commands: ["__run_server"],
      "Checks and formats code for editors, and keeps running to answer faster.",
      startsAgain: "the next editor that needs it starts it again", stopCommand: "biome stop"),
    checkServer(
      "mypy daemon", files: ["dmypy"],
      "Checks the types in Python code, and keeps running to answer faster.",
      startsAgain: "the next dmypy run starts it again"),
    check("eslint", "Checks JavaScript code for mistakes."),
    check("Biome", files: ["biome", "@biomejs/biome"], "Checks and formats code for the web."),
    check("prettier", "Formats code."),
    check("tsgo", "Checks and compiles TypeScript code."),
    check("ruff", "Checks and formats Python code."),
    check("mypy", "Checks the types in Python code."),
    check("Pyright", files: ["pyright"], "Checks the types in Python code."),
    check("rubocop", "Checks and formats Ruby code."),
    Entry(
      "watchman", "Watches folders and tells other tools which files changed.",
      busyWhen: "many files change", lost: "Tools that wait for changes have to ask it again.",
      startsAgain: "the next tool that needs it starts it again",
      stopCommand: "watchman shutdown-server", comesBack: .withNextUse),
  ]

  private static func check(_ name: String, files: [String]? = nil, _ summary: String) -> Entry {
    Entry(
      name, files: files, isScript: true, summary, busyWhen: "it goes through a project",
      lost: "The current check stops.")
  }

  private static func checkServer(
    _ name: String, files: [String]? = nil, commands: Set<String> = [], _ summary: String,
    startsAgain: String, stopCommand: String? = nil
  ) -> Entry {
    Entry(
      name, files: files, commands: commands, isScript: true, summary,
      busyWhen: "it checks code", lost: "The next check takes longer to start.",
      startsAgain: startsAgain, stopCommand: stopCommand, comesBack: .withNextUse)
  }

  // MARK: Servers for the web

  static let webServers: [Entry] = [
    preview("vite"),
    preview("Next.js", files: ["next", "next-server", "next-build"]),
    preview("nuxt", files: ["nuxt", "nuxi"]), preview("astro"), preview("remix"),
    preview("React Router", files: ["react-router", "@react-router/dev"]),
    preview("docusaurus"), preview("Gatsby", files: ["gatsby", "gatsby-cli"]),
    preview("webpack", files: ["webpack", "webpack-cli", "webpack-dev-server"]),
    preview("Rspack", files: ["rspack", "@rspack/cli"]),
    preview("Rsbuild", files: ["rsbuild", "@rsbuild/core"]),
    preview("Angular CLI", files: ["ng", "@angular/cli"]),
    preview("Vue CLI", files: ["vue-cli-service", "@vue/cli-service"]),
    preview("Create React App", files: ["react-scripts", "react-scripts/start"]),
    preview("storybook", "Shows the components of a web project in a browser."),
    preview("metro", "Prepares the code of a mobile app while it is being written."),
    preview("expo", mobileApp),
    preview("React Native", files: ["react-native", "@react-native-community/cli"], mobileApp),
    preview("wrangler", "Runs and deploys programs for the servers of Cloudflare."),
    preview("workerd", "Runs programs on this Mac the way the servers of Cloudflare do."),
    preview("Vercel CLI", files: ["vercel"], "Runs and deploys web projects for Vercel."),
    preview(
      "Netlify CLI", files: ["netlify", "netlify-cli"], "Runs and deploys web projects for Netlify."
    ),
    preview(
      "http-server", "Serves the files of a folder to a browser.",
      busyWhen: "many files are asked for"),
    preview(
      "http.server", "Serves the files of a folder to a browser.",
      busyWhen: "many files are asked for"),
    preview(
      "live-server", "Serves the files of a folder and reloads the page when they change.",
      busyWhen: "many files change"),
    preview(
      "browser-sync", "Serves a web project to several browsers and keeps them in step.",
      busyWhen: "many files change"),
    Entry(
      "nodemon", isScript: true, "Starts a program again whenever its code changes.",
      lost: "The program it runs ends too."),
    Entry(
      "air", "Builds a program written in Go again and restarts it whenever its code changes.",
      busyWhen: "it builds the program", lost: "The program it runs ends too."),
    watcher("watchexec"), watcher("entr"),
    watcher("chokidar", files: ["chokidar", "chokidar-cli"], isScript: true),
    Entry(
      "fswatch", "Watches files and tells another program which ones changed.",
      busyWhen: "many files change", lost: "That program does not hear of changes any more."),
    application("uvicorn", language: "Python"), application("gunicorn", language: "Python"),
    application("flask", language: "Python"), application("fastapi", language: "Python"),
    application("streamlit", language: "Python"), application("rails", language: "Ruby"),
    application("puma", language: "Ruby"),
    worker("sidekiq", language: "Ruby"), worker("celery", language: "Python"),
    preview("jekyll", website), preview("Hugo", files: ["hugo"], website),
    preview("MkDocs", files: ["mkdocs"], website),
    webServer("nginx"), webServer("caddy"), webServer("Apache", files: ["httpd"]),
    tunnel("cloudflared"), tunnel("ngrok"),
  ]

  private static let mobileApp = "Prepares and starts a mobile app while it is being written."
  private static let website =
    "Builds a website from text files, or serves it while it is being written."

  /// It runs until a person stops it. By itself it does not come back, but whoever keeps it running,
  /// a process manager or launchd, starts it again.
  private static func preview(
    _ name: String, files: [String]? = nil,
    _ summary: String = "Serves a web project while it is being written, or builds it.",
    busyWhen: String = "it builds the project or its files change"
  ) -> Entry {
    Entry(
      name, files: files, isScript: true, summary, busyWhen: busyWhen,
      lost: "What it serves stops working until it is started again.")
  }

  private static func application(_ name: String, language: String) -> Entry {
    Entry(
      name, isScript: true, "Runs a web application written in \(language).",
      busyWhen: "the application gets requests",
      lost: "The application stops working until it is started again.")
  }

  private static func worker(_ name: String, language: String) -> Entry {
    Entry(
      name, isScript: true, "Does the background jobs of an application written in \(language).",
      busyWhen: "many jobs are waiting", lost: "Jobs wait until it is started again.")
  }

  /// It waits for files to change, and only a person starts it again.
  private static func watcher(
    _ name: String, files: [String]? = nil, isScript: Bool = false
  ) -> Entry {
    Entry(
      name, files: files, isScript: isScript, "Runs a command again whenever files change.",
      busyWhen: "many files change", lost: "Changes do not run that command any more.")
  }

  private static func webServer(_ name: String, files: [String]? = nil) -> Entry {
    Entry(
      name, files: files, "Serves web pages from this Mac.", busyWhen: "many pages are asked for",
      lost: "Requests in progress fail.")
  }

  private static func tunnel(_ name: String) -> Entry {
    Entry(
      name, isScript: true, "Lets the internet reach a server on this Mac.",
      busyWhen: "a lot of data moves",
      lost: "The address it made stops working.")
  }

  // MARK: Process managers

  static let managers: [Entry] = [
    // The daemon writes this name over its command line. Until it has, its file tells.
    processManager(
      "PM2", files: ["PM2", "pm2/Daemon", "pm2-runtime", "pm2/pm2-runtime"],
      stopCommand: "pm2 kill"),
    // Without this option the same file only tells the daemon something.
    processManager(
      "PM2", part: "in the foreground", files: ["pm2"], commands: ["--no-daemon"],
      stopCommand: "pm2 kill"),
    processManager(
      "supervisord", files: ["supervisord", "supervisor.supervisord"],
      stopCommand: "supervisorctl shutdown"),
    processManager("forever", stopCommand: "forever stopall"),
  ]

  /// - Parameter stopCommand: It stops what the manager runs as well. It looks for the manager in
  ///   the usual place, so a person who has chosen another one has to name that, too.
  private static func processManager(
    _ name: String, part: String? = nil, files: [String]? = nil, commands: Set<String> = [],
    stopCommand: String
  ) -> Entry {
    Entry(
      name, part: part, files: files, commands: commands, isScript: true,
      "Keeps programs running and starts them again when they end.",
      lost: "What it runs ends too.", stopCommand: stopCommand)
  }

  // MARK: Tests

  static let tests: [Entry] = [
    testRunner("vitest"), testRunner("jest", files: ["jest", "jest-cli"]),
    Entry(
      "jest-worker", isScript: true, "Does a part of the work for jest, Metro or another tool.",
      busyWhen: "that tool has a lot to do", lost: "That part of the work stops."),
    testRunner("mocha"), testRunner("pytest"), testRunner("rspec"),
    testRunner(
      "Surefire", files: ["org.apache.maven.surefire.booter.ForkedBooter", "surefirebooter"],
      "Runs the tests of a project for Maven."),
    testRunner(
      "Playwright", files: ["playwright", "playwright-core", "@playwright/test"],
      "Runs the tests of a project in a browser."),
    testRunner("xctest", "Runs the tests of a Swift or Objective-C project."),
    testBrowser("Playwright browser", files: ["ms-playwright"]),
    testBrowser("Puppeteer browser", files: ["puppeteer"]),
    testBrowser("Headless Chrome", files: ["chrome-headless-shell"]),
    Entry(
      "chromedriver", "Lets a test drive the browser Chrome.",
      lost: "The test that uses it fails."),
  ]

  private static func testRunner(
    _ name: String, files: [String]? = nil, _ summary: String = "Runs the tests of a project."
  ) -> Entry {
    Entry(
      name, files: files, isScript: true, summary, busyWhen: "tests are running",
      lost: "The current run of tests stops.")
  }

  private static func testBrowser(_ name: String, files: [String]) -> Entry {
    Entry(
      name, files: files, "A browser that a test or an AI agent drives.",
      busyWhen: "a test is running or a page does a lot",
      lost: "The test or the agent that uses it has to start over.")
  }

  // MARK: Simulators and phones

  static let simulators: [Entry] = [
    Entry(
      "Simulator", files: ["Simulator.app"],
      "Shows simulated iPhones, iPads and other devices on which developers try apps."),
    Entry(
      "launchd_sim",
      "Usually the first process inside a running simulator, which starts everything in it.",
      busyWhen: "the simulator starts", lost: "Usually that simulator shuts down."),
    Entry(
      "CoreSimulatorService", files: ["com.apple.CoreSimulator.CoreSimulatorService"],
      "Usually manages the iPhone and iPad simulators that developers use.",
      busyWhen: "a simulator starts", lost: "Running simulators may stop.",
      startsAgain: whenNeeded, comesBack: .byItself),
    Entry(
      "simdiskimaged", "Usually opens the system images that simulators start from.",
      busyWhen: "a simulator starts", lost: "Running simulators may stop.",
      startsAgain: whenNeeded, comesBack: .byItself),
    Entry(
      "adb server", files: ["adb"], commands: ["fork-server", "server", "nodaemon"],
      "Connects developer tools to Android phones and emulators.",
      busyWhen: "an app is copied to a device", lost: "Connections to devices break off.",
      startsAgain: "the next adb command starts it again", stopCommand: "adb kill-server",
      comesBack: .withNextUse),
    Entry("adb", "Gives one command to an Android phone or emulator.", lost: "That command ends."),
  ]

  // MARK: Other tools

  static let tools: [Entry] = [
    Entry(
      "git file watcher", files: ["git"], commands: ["fsmonitor--daemon"],
      "Watches a project so that git answers faster.", busyWhen: "many files change",
      lost: "Nothing that lasts.", startsAgain: "the next git status starts it again",
      comesBack: .withNextUse),
    Entry(
      "git", "Keeps the versions of a project.",
      busyWhen: "it goes through a large project or copies one", lost: "That command ends."),
    Entry("gh", "Works with GitHub from a command line.", lost: "That command ends."),
    Entry(
      "ssh", "Keeps a connection to another computer.", busyWhen: "a lot of data moves",
      lost: "That connection ends."),
    Entry(
      "ssh-agent", "Remembers your SSH keys, so that you type their passwords only once.",
      lost: "You may have to type those passwords again."),
    Entry(
      "tmux", "Keeps terminal tabs alive when their window closes.",
      busyWhen: "a program in it writes a lot", lost: "Everything that runs in it ends."),
    Entry("kubectl", "Controls a Kubernetes cluster.", lost: "That command ends."),
    Entry(
      "Jupyter", files: ["jupyter", "jupyter-lab", "jupyter-notebook"], isScript: true,
      "Shows notebooks with code in a browser.",
      lost: "Its notebooks stop running. What was saved stays."),
    Entry(
      "Jupyter", part: "notebook", files: ["ipykernel_launcher"], isScript: true,
      "Runs the code of one notebook and remembers its results.",
      busyWhen: "a cell of the notebook is running",
      lost: "Everything the notebook has in memory is gone."),
    Entry(
      "Unity", files: ["Unity.app"], "The editor for games and 3D apps.",
      busyWhen: "it imports files or a game is running", lost: "Scenes you did not save are gone."
    ),
    Entry(
      "Unity", part: "shader compiler", files: ["UnityShaderCompiler"],
      "Prepares graphics code for the Unity editor.", busyWhen: "Unity imports files",
      lost: "The import it works on takes longer.", startsAgain: "Unity starts it again",
      comesBack: .byItself),
    Entry(
      "ffmpeg", "Converts and records video and sound.", busyWhen: "it converts something",
      lost: "The file it writes may stay unfinished."),
    command("ripgrep", files: ["rg"], "Searches for text in many files at once."),
    command("grep", "Searches for text in files."),
    command("find", "Looks for files in a folder and everything below it."),
    command("curl", "Loads something from the network or sends it there."),
    command("rsync", "Copies folders and keeps the copies up to date."),
    command("jq", "Picks out and rearranges data in the JSON format."),
    command("tail", "Shows the end of a file, and can wait for more to come."),
    command("pino-pretty", isScript: true, "Makes the log of a server easier to read."),
    command("bunyan", isScript: true, "Makes the log of a server easier to read."),
    command("sleep", "Does nothing for a set time, usually to make a script wait."),
  ]

  /// It does one thing and ends.
  private static func command(
    _ name: String, files: [String]? = nil, isScript: Bool = false, _ summary: String
  ) -> Entry {
    Entry(
      name, files: files, isScript: isScript, summary,
      lost: "What it was started for is not finished.")
  }
}
