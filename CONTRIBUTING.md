# Contributing

## Setup

You need macOS 26, Xcode 26 and XcodeGen (`brew install xcodegen`).

```sh
scripts/check.sh
```

runs the local checks: formatting, file length, module boundaries, tests with coverage floors, a release build of the package and a build of the app. CI also scans dependencies with OSV and runs tests serially with `AAM_TOOLS_MUST_ANSWER=1`.

## How we work

- Read [GLOSSARY.md](GLOSSARY.md) and use its words. If a change needs a new term, add it there in the same pull request.
- Write the failing test first, then the code that makes it pass.
- Keep `AAMCore` free of I/O. Anything that touches files, processes, the clock or the database goes behind a protocol in `AAMPlatform`.
- Test fixtures are synthetic. Do not paste process lists, paths or session files from a real machine.
- Tests must not signal any process they did not start themselves.
- Do not confirm a Cleanup of anything real to see whether it works. The next section says what to do instead.
- Only `AAMCleanup` acts on processes, and only `AAMUpdates` uses the network. `scripts/check-boundaries.sh` holds the lists of modules, packages and programs in use: add a new one there only after you have looked at what it does.
- A decision that is hard to reverse, surprising, and the result of a real trade-off gets a short record in [docs/adr/](docs/adr/).

## Looking at the app

`scripts/run-app.sh` builds the app and runs it beside the one you have installed.

With `-demo YES -showWindow YES` it shows a made-up Mac. Nothing real is read, and whatever you clean up or slow down there is made up as well. `-scene` makes it another one, for example `-scene overloaded`; [AGENTS.md](AGENTS.md) says more about that.

Without `-demo YES` it looks at your own Mac, and a Cleanup is real. Set `AAM_ONLY_END` to the path of one program, and the app can end, ask to quit and slow down nothing else:

```sh
swift build
AAM_ONLY_END="$PWD/.build/debug/aam-test-helper" scripts/run-app.sh -showWindow YES
```

A debug build keeps its store and its settings apart from those of the installed app. A newer version of the app adds tables to the store as it starts, and an older one saves nothing after that. A release build shares the store with the installed app, so start one with `AAM_STORE` set to another file. `aam` never changes a store that an older version has written.

## Adding a Harness

A Harness adapter finds the Sessions of one agent program and reports their identity and state. It reads what that program already writes. Return unknown when you can't establish a state. An incremental read can retain the last known state. Add fixtures for the shapes you support and for a broken one.

## Commits and pull requests

Commits follow [Conventional Commits](https://www.conventionalcommits.org/). Pull requests are squash-merged, so the pull request title becomes the commit message and ends up in the changelog. Say what changed for the person using the app.
