# Domain Wiki — Copiator Knowledge Asset

> **Memory Category:** TencentDB LLM-Wiki Knowledge Asset
> **Scope:** Domain workflows, the rsync CLI contract, security boundaries, job lifecycle and macOS integration.
> **Quotes:** the user's instructions quoted in this file are English translations of the Turkish originals.

---

## 1. System Overview

**Copiator** is an Apple Silicon (`arm64`) macOS backup and sync app (macOS 26+) split into two SwiftPM targets:
- **`CopiatorCore`**: rsync argument generation, output parsers, outcome classification, sandbox profiles, disk-space guards, quarantine propagation, the engine-independent job model and queue rules, persistence, sleep assertions, engine discovery/updating, update signatures and localization tables.
- **`Copiator`**: `@MainActor` SwiftUI app (`AppModel`, `AppSettings`, Finder service, views).

Version 1.0 scope: local disk → local disk. Remote rsync over SSH and scheduled jobs were rejected by the user on 2026-10-21 (see `user_rejected_spec.md`).

## 2. rsync Command Contract (`RsyncCommand`)

| Operation | Arguments | Notes |
| :--- | :--- | :--- |
| **Transfer** | `-rltDh8X --filter='-x com.apple.provenance' --info=progress2 [-i] --partial [-pogA\|-pog] [--modify-window=1] [--delete] [--exclude=…] -- <source>[/] <destination>/` | `X` and the provenance attribute rule dropped together when xattrs are off (the rule keeps macOS's own `com.apple.provenance` out of copying and comparison; other attributes are kept); `-pog*` never on exFAT/FAT/NTFS; `--modify-window=1` on FAT; trailing `/` on the source = "copy its contents". |
| **Verify** | `-rltDh8X --filter='-x com.apple.provenance' -n -i [-c] [-pog…] --delete [--exclude=…] -- <source>[/] <destination>/` | Dry run; `--delete` lists extra items only; sandbox has no writable folder. |
| **openrsync (fallback)** | `-rltDh [--extended-attributes] --partial [-pog] …` | No `--info=progress2`, no `-X`, no ACLs; progress is indeterminate. Unsupported advanced options are dropped and logged. |
| **Advanced (per job)** | `--info=progress1\|2[,name1][,flist2][,stats2] [--no-inc-recursive] [-i]` + selection, attribute, link, write, comparison, reference, backup and output flags + `--filter/--include/--exclude/-F/--*-from` | All defaults add nothing. Verify keeps only comparison-affecting flags. Order of filters: protected, system, user. |

### rsync Facts Verified on 3.5.1

1. `--info=progress2` lines: `"   29.70K  81%    0.61kB/s    0:00:47 (xfr#4801, to-chk=1199/6041)"`; `ir-chk` while the incremental file list is still growing; some lines have no `(xfr#…)` group. At completion the time column is the elapsed time.
2. `-h` makes byte counts 1000-based with two decimals; rates are always 1024-based (`progress.c`).
3. Itemize (`-i`) codes are 11 characters (`YXcstpoguax`) then a space; deletions print `*deleting` padded to 11; non-printable bytes are escaped as `\#ooo`.
4. Exit codes: 0 ok, 1 syntax, 3 file selection, 4 unsupported, 11 file I/O, 12 stream, 20 SIGINT/SIGTERM (partial file kept with `--partial`), 23 partial transfer, 24 vanished source files, 30/35 timeouts.
5. Under `sandbox-exec` with `(deny network*)`, `(deny mach-lookup)` and `(deny process-exec)` except rsync itself, a local copy works (rsync forks and uses a socketpair, no exec); a blocked write reports `Operation not permitted (1)` and exit 23; a blocked connection reports `Operation not permitted` instead of `Connection refused`.
6. On macOS 27, exFAT and FAT32 destinations accept `-pogA` silently; FAT32 keeps times in 2-second steps, so re-runs recopy everything without `--modify-window=1`.
7. A shallow git checkout of the tag lacks `configure.sh`; rsync's `mkgitver` appends `-g<commit>` to the version when `.git` exists.
8. `--info=name1` prints names as `\n` lines between `\r` progress records; `--info=progress1` lines have the progress2 format but per-file values; `flist2` prints ` N files...` only with `--no-inc-recursive`; `stats2` prints a `Number of files:` block at the end.
9. `--stop-at`/`--stop-after` → `stopping at requested limit`, exit 30 (same code as a timeout).
10. Under the sandbox, `--link-dest` links only if the previous backup is writable (a hard link is a write on the existing file); `--files-from` inside a denied folder fails because rsync opens list files component by component; sources inside a denied folder with a file-level allow work.
11. This build reports `no prealloc`: `--preallocate` fails with "preallocation is not supported".

## 3. Security & Isolation Architecture

- Decided with the user on 2026-11-04 (roadmap 9l): the sandbox fails closed. When `/usr/bin/sandbox-exec` is missing, sandboxed jobs, previews and verifications are refused with a clear message; rsync runs without the sandbox only when the user turns the setting off.

1. **Kernel sandbox (`SandboxProfile.forTransfer`):** `(allow default)`, deny network, deny all writes, allow writes to `/dev` and the destination, then deny writes to the sources, deny reads of personal-data folders, then allow reads of explicitly chosen sources inside them, deny `mach-lookup`, deny `process-exec` except rsync's real path. Parameters are passed with `-D` (no quoting issues).
2. **Personal folders inside a source** (e.g. backing up `~`) are excluded with anchored patterns (`/Name/.ssh` in folder mode, `/.ssh` in contents mode) and logged (`logProtectedSkipped`).
3. **Overlap refusal (`JobValidation`):** the source's target (`destination/Name` or `destination`) must neither be inside the source nor contain it.
4. **Quarantine:** with xattrs off, `Quarantine.propagate` copies `com.apple.quarantine` from source items to fresh counterparts (owner write bit granted temporarily on read-only files).

## 4. Job Lifecycle

`waiting` → (`AppModel.start`) `scanning` (validation, size, free-space preflight) → `copying` (rsync running, progress events) → `finished` (success, notes, vanished) | `failed` (any other result) | `paused` (cancelled by the user or quit). `paused`/`failed` → resume → `waiting`; `finished` → run again → `waiting`. One job runs at a time; the queue can be held (`queueHeld`).

## 5. Release Packaging & Integrity

- `Scripts/package.sh`: tests → `build_app.sh` (`arm64` app + bundled rsync, ad-hoc signed) → `verify_bundle.sh` → `.dmg` → Ed25519 `.dmg.sig` (bytes of the `.dmg`, for Copiator 1.2.7 and earlier) and `.dmg.relsig` (version-bound: `copiator-update-v1\n<version>\n<SHA-256>\n`, required by the in-app update), each verified, failing on error (keychain item `com.babadogantech.copiator.update-signing`, public key `CopiatorUpdatePublicEDKey`) → `SHA256SUMS.txt`.
- `Scripts/release.sh` tags `v<version>` and uploads the `.dmg`, `.dmg.sig`, `.dmg.relsig` and `SHA256SUMS.txt` with `gh release create`; no GitHub Actions. Release notes over 120,000 bytes are replaced by a link to the version's `CHANGELOG.md` section at the tag.

## License

- Decided with the user on 2026-11-04: Copiator's own code is GPL-3.0-only (previously GPL-3.0-or-later). Every Swift source starts with `// SPDX-License-Identifier: GPL-3.0-only`; About, license viewer, `NSHumanReadableCopyright`, README and `THIRD_PARTY_NOTICES.md` say GPL-3.0-only. The `LICENSE` file is the unchanged GPLv3 text.
- The bundled rsync keeps its own GPL-3.0-or-later license (with its linking exception); lines that describe rsync (`Scripts/build-rsync.sh`, `Vendor/rsync/SOURCE.txt`, the engine entry of the license viewer) are not changed.
- The project the derived components come from is GPL-3.0-only with the same copyright holder (Babadogan Tech and Edu); the earlier MIT notice was outdated and was replaced. That project is named only in `THIRD_PARTY_NOTICES.md`.

## Agent Tooling

- Decided with the user on 2026-11-04 ("bring the agents files to the latest version; add graphify"): the `.agents/` rule files follow the current 42 Core Standards with their current names (nine files renamed, the invented reasoning-trace standard removed), and the documents link to each other and to Graphify.
- Graphify builds a local, code-only knowledge graph without an LLM (`.graphifyrc`, `.graphifyignore`, git-ignored `graphify-out/`). The project-scoped Claude Code skill and pre-search reminder (`CLAUDE.md`, `.claude/`) are versioned; git hooks and the merge driver are per clone. The skill files keep their Apache-2.0 license and are listed under "Repository-only files" in `THIRD_PARTY_NOTICES.md`; they are not part of the app.

## Dock Tile

- Decided with the user on 2026-11-04: the Dock tile looks like the sister download app's, a bright green progress bar drawn at the bottom of the icon with a pill showing the copy speed while a job runs, and no red number badge. The system progress control did not show in the Dock and is not used.

## Permissions (macOS privacy)

- Decided with the user on 2026-11-04: no waiting for a Developer ID. Notification permission is requested at launch (`AppModel.refreshPermissions(ask: true)`, options alert, sound and badge). The missing prompt was caused by the app's location, not its ad-hoc signature: the same ad-hoc build gets UNErrorDomain 1 "Notifications are not allowed for this application" when opened from `/tmp` or `build/`, and the system prompt when opened from `/Applications`.
- Curatare-style banners (`PermissionBanners`, top of the detail column, fixed height): notifications when the permission is denied or unavailable and a notifying setting is on (finish notifications, old backup reminder, integrity on connect); Full Disk Access when the probe says it is missing and a job or route path is inside or covers a protected location not skipped by the sandbox, or a job result has a sender-side "Operation not permitted (1)". "Later" hides a banner for the session; both are re-checked when the app becomes active. Decided with the user on 2026-11-04: whatever permission is needed is announced and asked for, so a Full Disk Access need that arises while the main window is hidden is also posted as one notification per launch, and Settings › General › Permissions shows both permissions with their System Settings buttons at any time.
- `FullDiskAccess.protectedLocations` lists home-relative folders that returned EPERM from a process without the permission on 2026-11-04 (Calendars, Reminders, Group Containers and iCloud Drive did not and are not listed). The probe opens TCC.db, Safari, Suggestions and CoreSpotlight; without the permission TCC.db reports ENOENT, the others EPERM.
- Ad-hoc signing ties TCC grants to the code hash, so Full Disk Access may stop working after an update while the switch still looks on; the banner and the README tell the user to toggle it. An Apple Development certificate would keep grants across builds but embeds the developer's e-mail in public binaries, so releases stay ad-hoc unless the user decides otherwise.
- `Info.plist` explains the on-demand prompts (Desktop, Documents, Downloads, removable and network volumes, file providers) in every language (`InfoPlist.strings`); `permissionPromptsAreExplainedInEveryLanguage` guards the key set.

## Log Window (Console)

- Added with the user on 2026-11-04 ("a console like the ones in Arhivar and Curatare"): the same three-way log as the sister archiver app (memory, private file under `~/Library/Logs/Copiator`, unified log with a public summary and private detail). Summaries never carry paths or file names; jobs appear as the first eight characters of their id. Tests keep the log in memory only.

## Undo Last Run

- Decided with the user on 2026-11-04 (roadmap 9d, "safe part"): snapshot jobs undo by moving the newest snapshot to the Trash; other jobs only move the items the last run created. Replaced or deleted files are never restored (no hidden backup folder), nothing is deleted permanently, and items that existed before the run or changed after it are never touched.

## Moving to Another Mac

- Decided with the user on 2026-11-04 (roadmap 9i): the setup file carries standalone jobs and portable settings only. Imported jobs always arrive paused. Security and consent choices (sandbox, update check, AI opt-in) and machine-specific paths are never exported or applied; routines keep their own export.

## Open at Login

- Decided with the user on 2026-11-04: Copiator can open at login (`SMAppService.mainApp`) so disk-triggered jobs, the old backup reminder and the integrity check on connect survive a restart. This is not scheduling (R1 stays rejected): the app only opens. The state belongs to macOS and is re-read, never stored; approval waits and "not found" are explained in Settings.

## App Icon

- Decided with the user on 2026-10-23: the icon drawn by `Scripts/make_icon.swift` is the final app icon (no longer temporary).

## Archive Health and Portability

- Decided with the user on 2026-10-23 ("All of them. The notification is a good idea"): an old backup reminder, snapshot restore, an archive integrity check, a duplicate finder and routine export/import. A backup status widget was deferred until Developer ID signing (roadmap 9f).
- The reminder is a notification, not a schedule (time-based jobs stay rejected): it fires when a disk is connected and once at launch, only for jobs and routines that copy to that disk and have had no successful run for the chosen number of days (default 30), at most once a day per item. Jobs that start on their own when the disk is connected are left out.
- Restore never writes into a snapshot and never deletes: it queues an ordinary copy job to the original place or another folder, so same-name files are asked about.
- The integrity check distinguishes silent corruption (same size and date, different contents; reported until fixed) from legitimate changes (size or date changed; recorded). Its list is the only file Copiator writes at a destination by itself.
- Duplicates inside snapshot folders are intentional (hard links or kept history) and are not reported; extras go only to the Trash.
- Imported routines are always new routines; nothing is merged or replaced.
- Decided with the user on 2026-11-23: the sidebar has a Home row that always shows the welcome screen, with or without jobs, and the app opens on it (the job lists must not replace the main screen); routines are reordered by dragging them in the sidebar; several routine files can be chosen in one import, and an unreadable file is named without blocking the others.
- Decided with the user on 2026-10-23 ("do the first three and write the others to the roadmap"): repair damaged files from intact copies, eject the destination disk when done and buttons in notifications were built; snapshot search and compare, a fill forecast, low-priority I/O, moving jobs and settings, a diagnostic bundle and sleeping after the queue went to the roadmap (9g–9k, 7).
- Repair rewrites a damaged file only with a copy whose SHA-256 equals the digest recorded in the integrity list; any such copy is acceptable whatever its name, because the list, not the name, defines the correct contents.
- Eject is per job and routine and waits for everything that uses the disk (waiting, running or decision-waiting jobs, checks and repairs). A disk the user paused a job on can still be ejected.
- Clicking a notification only shows Copiator; work starts only from an explicit button ("Back Up Now").

## Copy Routines

- A routine is a named, reusable set of routes; each route is "files in this source folder that match these rules → this destination folder", keeping the folder structure. Several routes send different files to different places (decided with the user on 2026-10-22).
- Rules work like Finder smart folders: All / Any / None groups that can nest; conditions on name, extension, any folder name in the path, relative path (contains, is, begins with, ends with, regex) and file kind. Text matching ignores case (the Turkish dotted and dotless I letters count as one letter); regexes are applied as written.
- Running a routine queues one job per route; the same jobs are requeued on later runs. Routines never delete at the destination and are not scheduled (time-based scheduling is rejected); they start manually, from the menu bar, from Shortcuts, or when the destination disk is connected.
- Advanced criteria (added on 2026-10-22 at the user's request, shown under "Advanced"): size, date modified/created/added, Finder tags, visibility, folder depth, extension lists, photo/video date taken, resolution, duration, camera model, and text inside files. Metadata is read only when a condition needs it. Text inside PDFs and plain text files is read directly (`ContentReader`), so it also works on volumes without a Spotlight index; Spotlight is asked only for items whose text cannot be read (Office documents, PDFs without a text layer), lazily and once per text per scan (`SpotlightLookup`, since 2026-11-23), and finds nothing on volumes without an index. Spotlight folds case with the system locale (in Turkish the capital I lowercases to the dotless i, U+0131, and the dotted capital I, U+0130, to the plain i), so the query searches every i-like letter both as the plain i and as the dotless i to keep the rule's meaning, in which dotted and dotless count as one letter.

## Same-Name Files at the Destination

- Decided with the user on 2026-10-22: every copy asks when a file with the same name already exists at the destination, even if the contents are identical. Choices: 1 · Replace, 2 · Keep Both (the incoming file gets a Finder-style number: "report 2.xlsx"), 3 · Skip; for all files or file by file; "remember for this job/routine" turns the choice into the job's or routine's policy.
- Unattended runs (e.g. a routine started by connecting a disk) pause as "Needs decision", notify and let the next jobs run.
- An item of another type under the same name is also asked about (rsync would delete it): a folder arriving where a file or link exists, a file arriving where an empty folder or a link exists. Keep Both for an incoming folder renames the existing item ("documents 2") instead of numbering the folder, so the folder's contents keep their place in the structure. A file arriving where a non-empty folder exists is refused by rsync (partial result, nothing lost).
- Only undecided files are listed in a sheet; decisions from earlier sheets are kept.
- Placement (added on 2026-10-22 at the user's request, from their `ev` archive scripts): routes may file documents into date folders and rename them from a template; dates come from the photo, the file name or the contents (Turkish, English and Romanian month names). Keep Both and same-name questions work on the new names.
- Requested together: a "copy with the same contents at the destination" criterion, sending Finder selections to a routine, a destination overview and folder suggestions in the routine editor. Moving or deleting the source, undo, cloud AI and two-way sync were left for a later decision.
- Decided with the user on 2026-10-22: move-to-Trash after a verified copy (opt-in, confirmed, never permanent deletion) plus a clean-up tool; two-way sync routines without deletions (ask, newer wins, A wins, B wins, skip); on-device AI suggestions only (Apple Intelligence, no cloud), always for approval. Undo was deferred.
- Naming modes and suggested placement (decided with the user on 2026-10-22, from the naming habits of their `ev` scripts, with no personal data in the app): text around `{name}` is not repeated, `{targetFolder}` and `{targetNumber}` (number in parentheses in the destination path, e.g. a subscriber folder) are tokens, name fixes are ordered regex replacements with upper/lower/title case. "Suggest a folder for each file and ask me" pauses the job before copying, preselects the best folder per file and copies only after Apply; "Remember" maps similar names (same words and extension apart from numbers and month names) to a folder for later runs. Works for external disks and folders on the Mac alike.
- The on-device model works best in English; the user asked for a visible warning that Turkish, Romanian and other names may get weaker suggestions.
- Decided with the user on 2026-10-22: Ollama and LM Studio (as in their Python scripts) can be chosen instead of Apple Intelligence, on 127.0.0.1 only and never with cloud models; Settings picks the provider and the local model. The AI may also suggest paths: a subfolder template from the destination's folders and, in the folder decision sheet, the folder for each file or a new folder when none fits. The language warning shows only while Apple Intelligence can answer. Then (same day) the user asked for an automatic mode: the three models answer in a chosen order with defaults and fallbacks, and an unreachable model must not cause an error; Automatic is the default model source. After the three-language evaluation (2026-10-23) the user kept Apple Intelligence first in the order and asked to tune Apple instead; a model error must never crash the app, the app must say the suggestion engine is unavailable, and all three models may be unavailable at once. The user then asked for rule-based templates, a fit check for new folders and a larger evaluation (81 questions in three languages plus a rules-only baseline). Next (same day): in Automatic mode, when Apple picks an existing folder the next ready model checks the fit and its decision wins on disagreement. Then (2026-10-23) the user made AI suggestions optional (off by default) with a prerequisite check when turning them on.
- "Replace" follows rsync's quick check: a same-name file with the same size and modification time counts as identical and is not rewritten.

## From the `ev` Scripts, Second Round (2026-11-07)

- Decided with the user on 2026-11-07 ("let us do these six first"), after comparing the `ev` archive scripts with Copiator: undo of a moving run, archive search, a name per file in the decision sheet, a run report, Windows and Office leftovers, and the small ones (photo location criterion, folder tree export, Dock drop).
- Undo of a moving run mirrors `ev`'s `perform_undo` (sources go back) but keeps Copiator's rules: the Trash is never emptied, nothing is restored over an existing file, and a copy whose source cannot come back stays.
- Archive search follows `ev`'s `--search` (name, PDF/text contents, photo data; open, extract a copy, delete) with "delete" replaced by "move to the Trash after confirmation" and "open" refusing kinds that can run code. EXIF GPS is only a yes/no criterion: turning coordinates into place names needs the network.
- The name per file follows `ev`'s `predict_standard_name` (imitate the names already in the chosen folder) through the existing rule-first template inference; the personal naming rules of the scripts (family names, plates, company prefixes) stay out of the app.
- Rejected for good by the existing rules, not proposed again: cloud models such as Gemini (on-device AI only), a batch mode where the AI places files without asking, permanent deletion, renaming the source in place.
- Decided with the user on 2026-11-07 ("Yes, add it", after "skip OCR"): values from the contents go into names through route content fields (`{c:name}`, a regex with one capture group), not through AI and not through OCR. A missing value never yields a name with a gap: the file waits for a decision and only its name is asked. Content tokens are allowed in the name template only.
- Decided with the user on 2026-11-07 ("Yes, close it. Do it for the date too."), closing the last gaps to `ev`'s `auto_renamer`: the content criterion accepts regular expressions (for `\bASI\b`-style word matches), and an explicitly chosen date source that finds no date asks for the date in the decision sheet instead of using the date modified, the way `auto_renamer` skips a file without a date. "Automatic" keeps the date modified as its documented last step.
- Decided with the user on 2026-11-07 ("Yes, fix it", for "nothing can be added or updated when the disk or the location is missing"): an unplugged disk is not an error. Jobs, routines and imports save; such jobs wait for the disk even without "start when connected", so a multi-destination routine copies to what is connected and catches up later. Missing folders on the Mac or a connected disk are offered to be created. Follow-up raised: with "Move to the Trash", the first route trashes the source, so later routes (or a route waiting for its disk) get nothing.
- Decided with the user on 2026-11-07 ("Yes, do it that way"): in a routine with several destinations, "Move to the Trash" moves a source only after every route of that run has copied it; a route waiting for its disk keeps the source. The user plans one routine with three destinations (Mac archive, Kopyalama Kutusu, YEDEK) the way `ev` files a bill.
- Decided with the user on 2026-11-07 ("Yes, fix it", after asking whether "Send to a Copiator Routine" works from folders other than Downloads): items sent to a routine follow the same disk rule as Run. The route to an unplugged disk queues a job that waits for it, and the other routes copy. The user now keeps two routines: "Çiçekli Ödeme Yerleştir" (Downloads → Mac archive and Kopyalama Kutusu, named from the contents) and "Diske Ödeme Kopyala" (Kopyalama Kutusu → YEDEK, copy only, sorted by name prefix).
- Decided with the user on 2026-11-08 ("Why do 12 jobs appear for one piece of work? It should find the right one and do that."): a routine scans before it queues. Running "Çiçekli Ödeme Yerleştir" on one BESA invoice had queued all twelve route jobs, about five seconds each, and the queue was cleared before the Sıcak Su route ran. Now the rule routes are scanned together first and only the routes that found files are queued: the same invoice opens two jobs (Mac archive › Sıcak Su and Kopyalama Kutusu, `128820964_SS_2026_11.pdf`), and the pre-scan took 0.2 s.
- Decided with the user on 2026-11-23 ("Yes, fix it", after a bill whose copy was already archived was reported as matching no route): a routine run or send that queues nothing names the reason. When every matching file has an identical copy in its destination, the toast says the matching files are already in the destination; "no files match any route" stays for files that match no route. The reason comes from `RoutineScan.matchesAlreadyInDestination`, a second pre-scan that treats the destination as holding no copies and runs only when nothing was queued (`toastRoutineAlreadyInDestination`).

## Interface Performance (2026-11-24)

- Reported by the user: "edit" on a long routine showed the busy cursor for a long time and the sheet then stuttered. Their routines have 16 routes with 300 conditions and 4 routes with 107.
- Decided with the user on 2026-11-24 ("Düzelt", after the four proposed changes were listed and the first was named as the only visible one): in the routine editor each route is closed to a one-line summary and builds its editor only while open. The first route opens with the sheet, a new route opens when added, several may be open together. A closed route forgets unsaved trial text and a pending suggestion in its placement editor; nothing saved is affected. A route with a problem does not open by itself: the problem list at the bottom names its number.
- Decided with the user on 2026-11-24 ("Bunları düzelt", after a general interface test found two weak points with long job lists): jobs are saved in the background. A change reaches `jobs.json` a moment after the action instead of before it returns; a crash in that moment loses the last change, the file itself stays whole, and the app waits for the last write before quitting. A save error is shown after the write fails.
- Measured only off-screen, in a debug build, with synthetic data (jobs with 500 log lines and 100 runs each). The user's own data at the time: 2 jobs (`jobs.json` 30 KB) and 2 routines, so the job-list problems had not reached them yet; a routine run reuses one job per route, so the list grows with routes and one-off jobs, not with runs.
- The lag the user mentioned in "some settings" was not found in the Settings window (every tab opens in under 0.4 s and a change takes under 10 ms off-screen); the options inside the routine sheet shared the routine's state and were covered by the editor change. Open until the user names a tab.

## Update Band (2026-12-10)

- User request: every app with an engine (Arhivar, Copiator, Curatare, Descarcator) must announce updates the same way. Until now Copiator's silent launch check (`checkForUpdates(interactive: false)`, `checkForAppUpdate(interactive: false)`) changed only `updateState` and `appUpdateState`, which Settings › Advanced shows.
- `UpdateBanners` (`Views/UpdateBanners.swift`, a top `safeAreaInset` of the detail column next to `PermissionBanners`) shows `AppModel.updateBanners`: `.app(AppRelease)` while `appUpdateState` is `.available` and the download is not yet verified, then `.engine(latest:installed:)` while `updateState` is `.available`. The buttons call what Settings calls (`downloadAndVerifyAppUpdate`, `openAppDownload`, `installUpdate`); the rsync button is disabled while a job or another operation runs.
- **Later** stores `UpdateBanner.id` (kind and version) in `dismissedUpdateBanners` for the session only, so a newer version or the next launch shows the row again.
- Every row is one line, so the band's height does not depend on the width (`ViewRenderTests.updateBannersRenderAtEveryWidthInEveryLanguage`; see `rules/ui_rules.md` on bands above the job list).

