# Agent Activity Monitor

A native macOS app, a command line tool (`aam`) and an MCP server that show what loads a Mac right now, which AI coding agent session it is there for, and what can safely go. This repository is public.

## Read first

- [GLOSSARY.md](GLOSSARY.md) is the domain language. Use its words in code, tests, UI text and commit messages, and avoid the words it lists under _Avoid_.
- [docs/adr/](docs/adr/) holds the decisions that must not be undone by accident. Read the one that covers the area you are changing.

## Layout

- `Sources/AAMCore/`: the domain with no I/O. Attribution, Groups, Verdicts, Stale and Cleanup rules, Proposals, ports, Oddities, history, and the words the app and `aam` have for all of it.
- `Sources/AAMPlatform/`: macOS adapters. Processes, the whole Mac, launchd, signatures, Harnesses, Hosts, the store, the Sampler, the MCP server.
- `Sources/AAMCleanup/`: the only code that acts on processes: it ends them, asks applications to quit and slows work down. Only the app links it.
- `Sources/AAMUpdates/`: updates through Sparkle. Only the app links it. Sparkle is declared in `Package.swift`, not in the app's project, so that there is one `Package.resolved`.
- `Sources/aam/`: the command line tool, including `aam mcp`.
- `App/`: the SwiftUI app. `App/project.yml` is an XcodeGen spec; the Xcode project is generated and not committed. The app holds views and their model only; anything worth a test belongs in the package.
- `Tests/`: Swift Testing suites with synthetic fixtures.
- `scripts/release.sh` builds, signs and notarizes a release on the maintainer's Mac; [docs/RELEASING.md](docs/RELEASING.md) says how. The Homebrew cask lives in [p9k-io/homebrew-tap](https://github.com/p9k-io/homebrew-tap).

## Commands

- Run `scripts/check.sh` before you push. It runs the local checks. CI also scans dependencies with OSV and runs tests serially with `AAM_TOOLS_MUST_ANSWER=1`.
- `swift test` runs the tests. `swift test --enable-code-coverage && scripts/check-coverage.sh` also checks the coverage floors.
- `AAM_MEASURE=1 swift test -c release --filter SamplerCostTests` measures what a look costs on this Mac, and fails when it takes 25 ms of CPU time or more in the median while no window is open. It says which part took how long. Neither CI nor `scripts/check.sh` runs it, because it needs a Mac in use: run it after a change to anything a look is made of.
- `swift format --in-place --recursive Package.swift Sources Tests App/Sources` formats. CI runs the same paths with `lint --strict`.
- `xcodegen generate --spec App/project.yml` generates `App/AgentActivityMonitor.xcodeproj`.
- `scripts/run-app.sh` builds the app and runs it. The app lives in the menu bar; these arguments make it easier to look at:
  - `-showWindow YES` opens the main window at launch, `-section <name>` chooses what it shows: `overview`, `processes`, `ports`, `projects`, `cleanup`, `requests`, `history`, `startup` or `services`.
  - `-showPanel YES` (debug builds only) shows the menu bar panel in an ordinary window.
  - `-demo YES` (debug builds only) shows a made-up Mac on an ordinary busy evening instead of the machine. Nothing real is read, and a Cleanup, a Cleanup rule and Slow Down act only on what is made up. Use it to look at Cleanup dialogs and to take screenshots.
  - `-scene <name>[,<name>…]` changes the demo: `bare` illustrates empty states, `cases` shows Cleanup dialog examples, `overloaded` a busy CPU and `first-day` the welcome card. See `DemoData.Name` for the list.
  - `kill -USR1 <pid>` of a demo takes the next step of its scene, to see what a dialog does when something changes while it is open. The terminal says what has happened.
- Set `AAM_ONLY_END` to the path of a program when you start a build that looks at your own Mac. It then ends, asks to quit and slows down nothing but that program.
- `scripts/measure-usage.sh <pid> <minutes>` measures what a running app uses. [docs/RELEASING.md](docs/RELEASING.md) has the limits.

## Rules

- **Only the app acts on processes** ([ADR 0001](docs/adr/0001-only-the-app-terminates-processes.md)). Only `AAMCleanup` ends them or changes how fast they run. The command line tool and the MCP server read and file Cleanup requests. Nothing else. `scripts/check-boundaries.sh` enforces it.
- **Keep launchd observation read-only.** Only `AAMCleanup` may act on a verified personal meter after a separate confirmation in Services ([ADR 0007](docs/adr/0007-manual-background-items.md)). No rule, Cleanup request, CLI or MCP action may authorize it. Never log the arguments. `AAM_ONLY_END` disables all three service actions on the Mac.
- **Use demo mode for Services dialogs and every public screenshot.** Any end-to-end service check requires a dedicated, isolated test item you created yourself. Never act on an existing item. Follow [the release checks](docs/RELEASING.md#checking-a-build-by-hand).
- **Keep Application totals separate from Cleanup.** Never use an accounting link to widen a Proposal. Keep individual event readings and growth samples in memory. Test gaps, sleep, changed membership and PID reuse with synthetic data.
- **Network access is for updates only.** `AAMUpdates` uses Sparkle to check for and download updates. `scripts/check-boundaries.sh` checks selected source patterns, modules, packages and programs. Review any addition before allowing it.
- **Tests never signal a process they did not start themselves.** No test may touch a real Session.
- **Never confirm a Cleanup of something real while checking the app.** Look at Cleanup dialogs in demo mode. To check a Cleanup end to end, start `aam-test-helper`, then the app with `AAM_ONLY_END` set to the helper's path and `AAM_STORE` to a scratch file. File a request for the helper in the same store, and confirm only after reading that the dialog lists nothing but that helper. Address buttons by their accessibility identifier, never by position.
- **A build you try out never opens the store of the installed app.** A newer version changes its tables, and from then on the installed app saves nothing. A debug build has a store and settings of its own; start a release build with `AAM_STORE` set to a scratch file.
- **Fixtures are synthetic.** No real project names, paths, user names, Session identifiers or command lines from anyone's machine.
- **Never store or log command lines or transcript content.** Read environment variables only by name from the explicit list. Only Session identifiers may be stored from those values. Never log the values.
- **`AAMCore` does no I/O.** Files, processes, the clock and the database are reached through protocols implemented in `AAMPlatform`. Mock only at that boundary.
- **Harness adapters tolerate missing or unexpected files** ([ADR 0002](docs/adr/0002-passive-observation-of-harness-files.md)). Report unknown when no state is available. An incremental read can retain the previous state. Never throw into the sampler.
- **Public system interfaces only** ([ADR 0003](docs/adr/0003-public-apis-only.md)).
- **The app runs all the time, so a look must stay cheap** ([ADR 0004](docs/adr/0004-always-running-sampler-with-lineage.md)). The budget is 0.5 % of one core without a window and 8 % with Processes open. What does not change is read once and kept; what is expensive is done every few looks. Measure before and after a change to the Sampler or to anything it calls.
- **Views in the window read `model.sample`, and whatever acts reads `model.newest`.** While nobody can see the window it keeps the look it got last, for hours if need be, and a button that goes by it would act on processes that have long ended. `newest` is not observed, so a view that reads it does not follow it. The panel in the menu bar reads `model.inPanel`.
- **No look waits for somebody who may hang.** Start other programs with `ToolRunner`, which gives up on them after a while. What may take seconds is done beside the looks, and the last answer holds until then.
- Check a change to the app by looking at it: run it, capture the window and compare live data with `aam … --json`. Keep the window visible. A covered window normally stops following after its first complete look, except during a Cleanup dialog or in demo mode. An open menu can hold rows in place. The CLI reads the real Mac even during a demo.
- **Cells of a `Table` get what they show handed to them** and never read `AppModel` from the environment. SwiftUI draws the cells of a line once more after the line has gone, without the environment, and the app crashes.
- **Work out what a menu offers when it opens** and hand it on as values. SwiftUI keeps every menu that was ever open and asks it again with every look.
- Write the failing test first. Tests finish within 5 seconds each.
- In an `async` test, do not call `Process.waitUntilExit` after an `await`: it runs the run loop of the thread it is called on, which may not be the one the process reports to, and then it never returns. Wait for the termination handler instead, as `RunningHelper.exit()` does.
- UI text, identifiers, comments and documentation are in English.
- Commits follow Conventional Commits. Pull requests are squash-merged, so the pull request title is the commit message.

## Deviations from the DX Heroes engineering standard

- Biome, Knip, TypeScript, Vitest, Playwright, pnpm and Node do not apply: this is a Swift repository. Their counterparts are swift-format (2 spaces, 100 columns), the Swift 6 language mode and Swift Testing.
- Coverage floors are 90 % for `AAMCore` and `AAMCleanup` and 70 % for `AAMPlatform`, because adapters at the system boundary can only partly run without a live machine. The command line tool and the app are thin shells and are not measured.
- The 500-line limit is enforced per file by `scripts/check-file-length.sh` and per function by review, because swift-format has no such rule.
- release-please uses `release-type: simple`, because there is no `package.json`.
- Docker, deployment and runtime configuration do not apply: this is a desktop app.

## Ship recipe
- Integrace: branch + PR (squash)
- Release: merging the release-please PR creates tag vX.Y.Z and the GitHub Release; only prokopsimek merges it. The disk image comes from `scripts/release.sh` and is attached by hand (docs/RELEASING.md). Nothing is published by CI
- Deploy: none
- Ověření: CI is green on main; `aam --version` prints the tagged version
- Board: none
