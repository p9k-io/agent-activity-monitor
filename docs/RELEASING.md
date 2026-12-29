# Releasing

A release is built, signed and notarized on the maintainer's Mac. CI builds and tests; it holds no secret and publishes nothing.

## Once

1. A `Developer ID Application` certificate in the login keychain.
2. An App Store Connect API key in `~/.appstoreconnect/private_keys/AuthKey_<key id>.p8`.
3. The identifier of the key's issuer, from [Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), in a file:

   ```sh
   mkdir -p ~/.config/agent-activity-monitor
   pbpaste > ~/.config/agent-activity-monitor/asc-issuer-id
   ```

4. The key that signs updates. Sparkle keeps the private half in the login keychain and prints the public half, which goes into `App/Info.plist` as `SUPublicEDKey`:

   ```sh
   scripts/sparkle-tool.sh generate_keys
   ```

   The private half exists only in that keychain. Export a copy with `scripts/sparkle-tool.sh generate_keys -x <file>` and keep it somewhere safe: without it, the copies people have installed can never be updated.

## Every release

1. Merging pull requests into `main` keeps the release pull request up to date. It carries the version and the changelog. Do not merge it yet.
2. Check out the release pull request's branch and build what it describes:

   ```sh
   scripts/release.sh
   ```

   The script archives the app, adds the command line tool, signs everything from the inside out, has Apple notarize the app and the disk image, staples both, and writes the update feed. It ends with the path of the disk image and its checksum. `--no-notarize` stops short of Apple, for a dry run.
3. Open the disk image on a clean account or another Mac and try the app.
4. Start it on your own Mac [beside the installed app](#beside-the-installed-app), over a copy of your data. What the installed app shows has to be there as well. Then measure what it uses while the Mac does its ordinary work:

   ```sh
   scripts/measure-usage.sh <pid of the app> 30
   ```

   | What | Limit |
   | --- | --- |
   | Processor, no window open | 0.5 % of one core |
   | Processor, Processes open | 8 % of one core |
   | Written to the disk | 200 MB a day |

   A Mac that is overloaded or short of memory makes the app save more often, so what it writes then does not count.

   Keep the window in view and the screen unlocked while you measure Processes. A window nobody can see costs as much as none, and the figure would say nothing.
5. Merge the release pull request. That creates the tag and the GitHub Release.
6. Attach `dist/Agent-Activity-Monitor-<version>.dmg` and `dist/appcast.xml` to the release.
7. Put the version and the checksum into `Casks/agent-activity-monitor.rb` in [p9k-io/homebrew-tap](https://github.com/p9k-io/homebrew-tap).

Steps 5 to 7 are the ones other people see. Everything before them can be repeated.

## Beside the installed app

A build has the identifier of the app you use. Opened like any other app, it takes the same database, and when it brings new tables, it changes the file. From then on the installed app saves nothing. So start the build from a terminal, with a copy of the database:

```sh
copy=$(mktemp -d)/aam.sqlite
sqlite3 "file:$HOME/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite?mode=ro" \
  "VACUUM INTO '$copy'"
swift build --product aam-test-helper
AAM_STORE=$copy AAM_ONLY_END=$PWD/.build/debug/aam-test-helper \
  "dist/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor" \
  -showWindow YES -SUEnableAutomaticChecks NO -NSQuitAlwaysKeepsWindows NO &
```

With `AAM_STORE` the build has settings of its own too; only the layout of its windows is saved among those of the installed app. `AAM_ONLY_END` names the only program it may end.

`aam report` of both versions has to begin with the same lines, apart from what has happened since the copy was made:

```sh
aam report --days 30 | head -20
AAM_STORE=$copy "dist/Agent Activity Monitor.app/Contents/Helpers/aam" report --days 30 | head -20
```

Quit the build when you are done and delete the copy. It holds the names of your Projects and Sessions.

## Going back

A version that has changed the database is not undone by installing the one before. That one refuses the file, runs without it and saves nothing. So copy the database with `VACUUM INTO`, as above, to a folder that stays, and do it before step 5: once the release is public, the installed app may update itself. Copying `aam.sqlite` alone would leave out what is still in its log.

To go back:

1. Mark the release as a pre-release on GitHub. The one before is then the latest again. Otherwise the older app would soon update itself once more.
2. Quit the app and install the version before from its release.
3. Delete `aam.sqlite`, `aam.sqlite-wal` and `aam.sqlite-shm`. All three have to go: what the newer version has left in the log would get into the copy and damage it.
4. Put the copy there as `aam.sqlite` and open the app.

## Checking a build by hand

```sh
codesign --verify --deep --strict --verbose=2 "dist/Agent Activity Monitor.app"
spctl --assess --verbose=2 "dist/Agent Activity Monitor.app"
xcrun stapler validate dist/Agent-Activity-Monitor-*.dmg
```

After `--no-notarize` the last two say no, because Apple has not seen the build.
