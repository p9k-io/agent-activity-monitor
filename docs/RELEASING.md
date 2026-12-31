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

   The script archives the app, adds the command line tool, signs everything from the inside out, has Apple notarize the app and the disk image, staples both, and writes the update feed. It ends with the path of the disk image and its checksum. `--no-notarize` skips notarization and stapling for a dry run. Signing still requests a timestamp.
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

   Record whether Cleanup rules are on. CPU includes completed child processes. The disk figure projects the observed rate over 24 hours. Overload and memory pressure make the app save more often, so only use runs under normal load to check the disk budget.

   To measure CPU use with Processes visible, keep the window unobscured and the screen unlocked for the entire run. Close the menu bar panel and any Cleanup dialog first. With the window fully covered, CPU use can drop to about the same level as with no window open.
5. Make and verify a [rollback backup](#going-back) before merging the release pull request. The merge creates the tag and the GitHub Release.
6. Attach `dist/Agent-Activity-Monitor-<version>.dmg` and `dist/appcast.xml` to the release.
7. Put the version and the checksum into `Casks/agent-activity-monitor.rb` in [p9k-io/homebrew-tap](https://github.com/p9k-io/homebrew-tap).

Steps 5 to 7 are the ones other people see. Everything before them can be repeated.

## Beside the installed app

A release build shares the installed app's identifier. Opening it normally can upgrade the installed database and prevent the old app from saving. Use two disposable copies of one snapshot. Keep the rollback backup separate. Run these commands from the repository root in the same shell. Stop on any error.

```sh
store="$HOME/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite"
scratch=$(mktemp -d) &&
  (cd "$scratch" && sqlite3 -readonly "$store" "VACUUM INTO 'before.sqlite'") &&
  copy="$scratch/after.sqlite" &&
  cp "$scratch/before.sqlite" "$copy"
swift build --product aam-test-helper
```

Check that both copies exist and that `sqlite3 -readonly "$copy" 'PRAGMA integrity_check'` prints `ok`. Then launch the build:

```sh
test -s "${copy:?Missing scratch path}" &&
  AAM_STORE="$copy" AAM_ONLY_END="$PWD/.build/debug/aam-test-helper" \
  "dist/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor" \
  -showWindow YES &
```

`AAM_STORE` selects a shared scratch suite for monitor preferences. The release builds still share an identity for login, window restoration and updates. Leave those settings alone. Use a separate account to check Sparkle and window restoration. `AAM_ONLY_END` restricts process actions to the helper's executable path and disables simulator shutdown. Never confirm a Cleanup of real work.

After the new app opens its copy, quit that build. Compare the installed and candidate reports. Check that recent Projects and Sessions carried over. New samples, retention cutoffs and formatting can change the totals and row order.

```sh
AAM_STORE="$scratch/before.sqlite" "/Applications/Agent Activity Monitor.app/Contents/Helpers/aam" report --days 30
AAM_STORE="$copy" "dist/Agent Activity Monitor.app/Contents/Helpers/aam" report --days 30
```

Remove the disposable folder after the checks. The copies contain Project paths and Session titles.

## Going back

Before publishing, make a snapshot with the old version still installed. Use a new private folder outside temporary storage. A file copy of a live `aam.sqlite` can miss committed changes in the write-ahead log.

```sh
store="$HOME/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite"
backup=$(mktemp -d "$HOME/aam-backup.XXXXXXXX") &&
  (cd "$backup" && sqlite3 -readonly "$store" "VACUUM INTO 'aam.sqlite'") &&
  sqlite3 -readonly "$backup/aam.sqlite" 'PRAGMA integrity_check'
```

Stop on any error. Require `ok`, record the backup location and version, and check that a disposable copy opens with the old version. This snapshot covers the database only. Restoring it loses later changes, including History, requests and Keep decisions. Installing an older app alone leaves it unable to save to a newer schema.

To go back:

1. Mark the affected release as a pre-release on GitHub. Verify that the latest stable release and its update feed point to the intended version.
2. Quit both apps and close all `aam` and MCP connections to the store. Install the previous version without opening it.
3. Move the current `aam.sqlite` and any `aam.sqlite-wal` and `aam.sqlite-shm` files together to a different private folder. Keep them for recovery. Never pair a snapshot with another database's log or shared memory file.
4. Copy the verified snapshot into the original folder as `aam.sqlite`. Restrict it to your account (`chmod 600 "$store"` after setting `store` as above). Open the old version, check its usage report and confirm that it saves new samples. Review any Cleanup rules and kept processes before allowing unattended Cleanup.

## Checking a build by hand

Run `scripts/check.sh` and `AAM_MEASURE=1 swift test -c release --filter SamplerCostTests` on the integrated revision. The second check observes the local Mac. Keep the results private. Repeat the two 30-minute measurements under [Every release](#every-release) on the candidate build. Record the revision, window visibility, load, rule settings, CPU and projected daily writes for each run.

### Demo checks

Start the debug build with `scripts/run-app.sh -demo YES -showWindow YES -section services`. Use the sidebar for the other sections. Check keyboard navigation, focus after dismissing a dialog and VoiceOver labels. Capture only the demo window. Inspect each image for real names, paths, notifications and other windows before adding it to `docs/images/`.

| Image | What to check |
| --- | --- |
| `services.png` | Search and refresh. Check manager, source, triggers, unavailable items and read-only explanations. Verify the demo indication before reviewing a meter. Cancel and check the row again. |
| `slowdown.png` | Open **Overview → Why was my Mac slow?** Compare the ten completed minutes with History. Check gaps and the separate timestamp for the current Cleanup estimate. |
| `application-totals.png` | Expand an application in **Overview → Application totals**. Reconcile members with the same Look, count each process once and check that shared processes stay separate. Check that the Cleanup targets stay the same. |
| `events.png` | Open **History → Events & memory**. Mark a stall, open it and inspect the preceding minute. Check the distinction between individual readings and saved minutes, and the starting value and medians for growth. |

Use synthetic tests for unavailable evidence, expired confirmation, a changed target, partial restart, repeated events, sleep, gaps, PID reuse and changed Group membership. Check the growth alert defaults to off, skips existing episodes and respects the hourly limit across relaunches. The CLI observes the real Mac even during a demo. Never use its output as demo evidence.

### Isolated checks

Keep `AAM_ONLY_END` set for the [side-by-side rehearsal](#beside-the-installed-app). Check that Services offers no actions on the Mac. For a separate end-to-end action test, use only a disposable account with an isolated personal test meter created for that test. Verify its identity, interval and registration before each confirmation. Never touch pre-existing items. Check the observed outcome after each step and verify that no file or login setting changed. If isolation or identity is uncertain, skip the action and record the missing evidence.

On a private disposable copy, record counts of History rows younger than 30 days before and after migration. Compare equivalent reports over a fixed period and account for new readings and hourly aggregation. Verify retention with synthetic records on both sides of the three-day and 30-day boundaries, more than 256 stall marks and three boots. Reopen the copy and check that marks survive, individual readings do not and the growth alert reservation still applies. Check the store, its companion files and logs for synthetic argument and environment markers. Keep copies, logs and live screenshots out of the repository.

Include Startup in the release evidence. Capture the debug build with `-demo YES -showWindow YES -section startup`. Check the two different offsets, missing ranges, program measurements and suggestions. Search for a stopped item with the keyboard. Check VoiceOver reads the sources and states. Try `-scene bare` and `-scene no-data` separately. In the demo, click **Open Login Items** and check that the terminal prints `Opens System Settings: Login Items`. System Settings should stay closed.

With an isolated store and demo mode off, start outside Startup and check that the first look is recorded. Open Startup, check the times against macOS and distinguish incomplete sources from an empty list. Click **Open Login Items** and verify that System Settings opens to Login Items. Leave all settings unchanged. Repeat the CPU and disk checks above after this change. Record the build and results, including the release rehearsal on a disposable copy.

```sh
codesign --verify --deep --strict --verbose=2 "dist/Agent Activity Monitor.app"
spctl --assess --verbose=2 "dist/Agent Activity Monitor.app"
xcrun stapler validate dist/Agent-Activity-Monitor-*.dmg
```

Record each result for the exact build. A `--no-notarize` run skips submission and stapling for both the app and disk image. Gatekeeper's assessment depends on the system. Repeat the checks on the notarized artifacts before distribution.
