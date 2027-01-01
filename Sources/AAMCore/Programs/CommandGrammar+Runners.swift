/// What runs the scripts of a package or programs from other packages, each the way its own source
/// or documentation says it reads its options.
extension CommandGrammar {
  static let runners: [String: CommandGrammar] = [
    "npm": npm, "npx": npx, "pnpx": npx, "pnpm": pnpm, "yarn": yarn, "bunx": bunx,
    "uv": uv, "uvx": uvx,
  ]

  /// What the package managers do themselves, as far as they share it.
  static let packageCommands: Set<String> = [
    "a", "add", "audit", "bin", "cache", "ci", "config", "create", "dedupe", "deploy", "fetch",
    "i", "import", "info", "init", "install", "licenses", "link", "list", "login", "logout", "ls",
    "npm", "outdated", "pack", "patch", "plugin", "pm", "prune", "publish", "rebuild", "remove",
    "rm", "root", "set", "store", "uninstall", "unlink", "unplug", "up", "update", "upgrade",
    "upgrade-interactive", "version", "versions", "why", "workspaces",
  ]

  // MARK: npm

  private static let npmValues = options(
    """
    --audit-level --auth-type --before --ca --cache --cache-max --cache-min --cafile --cert --cpu
    --depth --fetch-retries --fetch-retry-factor --fetch-retry-maxtimeout
    --fetch-retry-mintimeout --fetch-timeout --globalconfig --https-proxy --include
    --install-strategy --key --libc --local-address --location --lockfile-version --loglevel
    --logs-dir --logs-max --maxsockets --min-release-age --node-gyp --node-options --noproxy
    --omit --only --os --otp --package --prefix --registry --scope --script-shell --shell --tag
    --umask --user-agent --userconfig --which --workspace
    """)
  private static let npmSwitches = options(
    """
    --all --audit --dev --dry-run --engine-strict --force --foreground-scripts --fund --global
    --if-present --ignore-scripts --include-workspace-root --install-links --json
    --legacy-peer-deps --local --long --no --offline --optional --package-lock --parseable
    --prefer-dedupe --prefer-offline --prefer-online --production --progress --quiet --silent
    --strict-peer-deps --strict-ssl --timing --unicode --update-notifier --verbose --workspaces
    --ws --yes
    """)

  /// Here `-p` is short for `--parseable`, and only for npx it names a package.
  private static let npm = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "x": .package, "run": .task, "run-script": .task],
    packageScripts: .only(["restart", "start", "stop", "t", "test"]), passesWordsToShell: true,
    valueLetters: "wLCm", codeLetters: "c", switchLetters: "adfghlnpqsvyBDEHOPS?",
    valueOptions: npmValues, codeOptions: ["--call"], switches: npmSwitches,
    switchPrefixes: ["--no-"])

  private static let npx = CommandGrammar(
    expects: .package, passesWordsToShell: true, valueLetters: "pwLCmn", codeLetters: "c",
    switchLetters: "adfghlqsvyBDEHOPS?", valueOptions: npmValues.union(["--npm", "--node-arg"]),
    codeOptions: ["--call"], switches: npmSwitches, switchPrefixes: ["--no-"])

  private static let pnpm = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "dlx": .package, "run": .task, "run-script": .task],
    silentVerbs: ["run", "run-script"], packageScripts: .allBut(packageCommands),
    passesWordsToShell: true, valueLetters: "CF", codeLetters: "c",
    switchLetters: "dfghilpqrsvwDEHLOPS?",
    valueOptions: options(
      """
      --allow-build --cache-dir --changed-files-ignore-pattern --child-concurrency --config-dir
      --cpu --dir --dlx-cache-max-age --fetch-timeout --fetching-concurrency --filter
      --filter-prod --global-bin-dir --global-dir --global-pnpmfile --hoist-pattern --libc
      --lockfile-dir --loglevel --maxsockets --minimum-release-age --modules-dir
      --network-concurrency --node-linker --noproxy --npm-path --os --package
      --package-import-method --patches-dir --pnpmfile --prefix --public-hoist-pattern
      --registry --reporter --resolution-mode --resume-from --script-shell --state-dir
      --store-dir --test-pattern --use-node-version --userconfig --virtual-store-dir
      --workspace-concurrency --workspace-packages
      """),
    codeOptions: ["--shell-mode"],
    switches: options(
      """
      --aggregate-output --bail --enable-pre-post-scripts --fail-if-no-match --force
      --frozen-lockfile --global --if-present --ignore-scripts --ignore-workspace
      --ignore-workspace-cycles --include-workspace-root --json --offline --parallel --parseable
      --prefer-offline --prefer-workspace-packages --quiet --recursive --report-summary
      --reporter-hide-prefix --reverse --sequential --shell-emulator --silent --sort --stream
      --use-stderr --verbose --verify-deps-before-run --workspace-root
      """), switchPrefixes: ["--no-"])

  /// With the options of its first version and those of the later ones.
  private static let yarn = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "dlx": .package, "run": .task, "workspace": .nothing],
    silentVerbs: ["run", "workspace"], packageScripts: .allBut(packageCommands),
    passesWordsToShell: true, valueLetters: "p", switchLetters: "hqsvBT",
    valueOptions: options(
      """
      --cache-folder --cwd --global-folder --https-proxy --link-folder --modules-folder --mutex
      --network-concurrency --network-timeout --otp --package --preferred-cache-folder --proxy
      --registry --require --use-yarnrc
      """),
    switches: options(
      """
      --binaries-only --check-files --flat --force --frozen-lockfile --ignore-engines
      --ignore-optional --ignore-platform --ignore-scripts --inspect --inspect-brk --json
      --non-interactive --offline --prefer-offline --pure-lockfile --quiet --silent
      --skip-integrity-check --strict-semver --top-level --verbose
      """), switchPrefixes: ["--no-"])

  private static let bunx = CommandGrammar(
    expects: .package, passesWordsToShell: true, valueLetters: "p", switchLetters: "bv",
    valueOptions: ["--package"], switches: ["--bun", "--silent", "--verbose", "--no-install"])

  // MARK: uv

  private static let uvValues = options(
    """
    --allow-insecure-host --build-constraint --build-constraints --cache-dir --color --config-file
    --config-setting --config-settings --config-settings-package --constraint --constraints
    --default-index --directory --env-file --exclude-newer --exclude-newer-package --extra
    --extra-index-url --find-links --fork-strategy --from --group --index --index-strategy
    --index-url --keyring-provider --link-mode --max-recursion-depth --no-binary-package
    --no-build-isolation-package --no-build-package --no-editable-package --no-extra --no-group
    --no-sources-package --only-group --override --overrides --package --prerelease
    --prerelease-package --preview-features --project --python --python-platform
    --python-preference --refresh-package --reinstall-package --resolution --tls-ca-store
    --torch-backend --trusted-host --upgrade-group --upgrade-package --with --with-editable
    --with-requirements
    """)
  private static let uvSwitches = options(
    """
    --active --all-extras --all-groups --all-packages --allow-python-downloads --compile
    --compile-bytecode --dev --exact --force-reinstall --frozen --gui-script --inexact --isolated
    --lfs --locked --managed-python --native-tls --no-active --no-all-extras --no-binary
    --no-build --no-build-isolation --no-cache --no-cache-dir --no-color --no-config
    --no-default-groups --no-dev --no-editable --no-env-file --no-exact --no-frozen --no-index
    --no-managed-python --no-offline --no-preview --no-progress --no-project
    --no-python-downloads --no-require-build-hashes --no-sources --no-sync --offline --only-dev
    --preview --quiet --refresh --reinstall --require-build-hashes --script --show-resolution
    --show-settings --system-certs --upgrade --verbose
    """)

  private static let uv = CommandGrammar(
    expects: .task, fileAfterDoubleDash: true,
    verbs: ["run": .package, "tool": .task, "uvx": .package],
    valueLetters: "pifwCP", moduleLetters: "m", switchLetters: "hnqsvU", valueOptions: uvValues,
    moduleOptions: ["--module"], switches: uvSwitches)

  private static let uvx = CommandGrammar(
    expects: .package, valueLetters: "pifwCPbc", switchLetters: "hnqvU", valueOptions: uvValues,
    switches: uvSwitches)
}
