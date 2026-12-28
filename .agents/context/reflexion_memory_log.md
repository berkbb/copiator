# Reflexion Memory Log — Self-Correction & Episodic Memory

> **Memory Category:** Google DeepMind Reflexion Asset (Episodic Memory & Self-Correction)
> **Scope:** Non-obvious root causes and verified lessons discovered while building Copiator 1.0 (2026-10-21).

---

## Episode 1: Apple Silicon (`arm64`) Native Toolchain Baseline (Retired Legacy Cross-Compile)
- **Context:** Building rsync natively on Apple Silicon running macOS 27.
- **Root Cause:** Older cross-architecture configuration tried running foreign test programs during autoconf on Apple Silicon Macs without Rosetta.
- **Guardrail:** Standardized Copiator strictly on Apple Silicon (`arm64`) native builds (`Scripts/build-rsync.sh`) on 2026-12-02, retiring non-`arm64` slices completely.

## Episode 2: rsync Git Tags Lack `configure.sh`; `.git` Changes the Version
- **Root Cause:** `configure` calls `prepare-source`, which needs `aclocal` (automake) to regenerate `configure.sh`; and `mkgitver` turns the version into `3.5.1-g<commit>` whenever `.git` exists.
- **Guardrail:** Recreate `aclocal.m4` from `m4/*.m4` with `m4_include` lines (rsync uses no automake macros), run `autoconf`/`autoheader`, record the commit, then delete `.git`. The result is byte-identical to the release-tarball build.

## Episode 3: `cmd | grep -q` Under `set -o pipefail`
- **Root Cause:** `grep -q` exits on the first match and closes the pipe; the producer dies with SIGPIPE and `pipefail` reports failure although the text was present.
- **Guardrail:** Capture the output once (`TEXT="$(cmd)"`) and grep the variable.

## Episode 4: A 1 GiB Reserve Makes Small USB Sticks Unusable
- **Context:** Real FAT32/exFAT disk images of 64 MB refused a 4-byte copy.
- **Root Cause:** The fixed system-volume reserve (1 GiB) and 512 MiB floor exceeded the whole volume.
- **Guardrail:** Scale both to the destination volume: `min(1 GiB, capacity/50)` and half of it (`DiskSpace.reserve(forVolumeCapacity:)`). Always test against real small volumes (`COPIATOR_VOLUME_TESTS=1`).

## Episode 5: Cancel Hung Until a Grandchild Exited
- **Root Cause:** The runner waited for EOF on stdout/stderr; a killed shell's `sleep` child kept the pipe open for 30 s.
- **Guardrail:** After the process exits, wait at most `CommandRunner.drainGracePeriod` (2 s) for the readers, then deliver the result and ignore later output.

## Episode 6: Quit Marked the Job Interrupted, Then the Completion Handler Un-marked It
- **Root Cause:** `prepareForTermination` saved `paused + wasInterrupted`, but the cancelled task's `finishRun` later applied `JobQueue.finish(.cancelled)`, clearing the flag and logging a plain pause.
- **Guardrail:** An `isTerminating` flag makes `finishRun` keep the interrupted state and stops the queue from starting the next job.

## Episode 7: A Started Job Looked "Waiting" and Could Be Removed
- **Root Cause:** The status changed only when the engine's first event arrived on the main actor; between `start` and that event, `JobQueue.canRemove` was true while rsync was already running.
- **Guardrail:** `AppModel.start` sets `.scanning` synchronously.

## Episode 8: Substring Error Classification Is Fooled by File Names
- **Root Cause:** Checks like `stderr.contains("No space left on device")` or `contains("chown ")` match file names such as `No space left on device (28).txt` or `chown notes.txt`.
- **Guardrail:** Match at rsync's message position (`RsyncOutcome.messageBody`) or as the line's trailing errno text (`endsWithErrno`). Tested in `fileNamesDoNotFakeErrorClasses`.

## Episode 9: A Sandbox Network Test Must Prove the Sandbox Blocked It
- **Root Cause:** Connecting to a closed local port fails with or without a sandbox.
- **Guardrail:** Assert `Operation not permitted` under the sandbox and `Connection refused` without it (`networkIsDenied`).

## Episode 11: `--link-dest` Silently Copied Instead of Linking Under the Sandbox
- **Root Cause:** macOS's sandbox treats `link()` as a write on the existing file. With the previous backup outside the writable destination, rsync's link failed and it fell back to a full copy without an error. No individual operation (`file-link`, `file-write-create`, …) is enough; only `file-write*` on the reference works.
- **Guardrail:** grant write access to the `--link-dest` reference only; assert identical inodes in a live test (`linkDestSnapshots`). Do not trust exit code 0 for "linked".

## Episode 12: A File-Level Allow Does Not Let rsync Read a List in a Denied Folder
- **Root Cause:** rsync 3.5.1 opens `--files-from`/`--*-from` files component by component (symlink-safe open), so it needs to read the denied folder itself; `cat` with the same profile works.
- **Guardrail:** the app reads list files itself and passes a private temporary copy (`stageListFiles`); never open the whole personal folder.

## Episode 13: Shared Assertion Names Make Parallel Tests Lie
- **Root Cause:** suites run in parallel; every model used the reason "Copiator copy job", so "still present after release" was true because of another suite's job.
- **Guardrail:** `AppModel(sleepReason:)` is unique per test model; verification compares exact names.

## Episode 10: FAT Re-runs Copy Everything
- **Root Cause:** FAT stores modification times in 2-second steps; rsync's quick check sees every file as changed.
- **Guardrail:** Add `--modify-window=1` for FAT destinations; verify with a real FAT32 image that a re-run has no differences.

## Episode 14: Swift Testing Suites Share One Process
- **Root Cause:** core and app test targets run in one test process; a test that sets global state (`ChildProcessGuard.configure(stateFile:)`) can redirect another suite's records mid-test.
- **Guardrail:** tests of global registries assert only additive in-memory state (`registeredPIDs`); file persistence of the registry is checked once, in the app's launch-reaping test.

## Episode 15: Off-Screen Snapshots Lose Light Text
- **Root Cause:** `cacheDisplay` draws only the hosting view; non-`Form` views have no background, so dark-mode text vanished on a transparent PNG.
- **Guardrail:** the render helper draws `windowBackgroundColor` behind every view.

## Episode 16: App Intents Metadata Is Not Produced by SwiftPM
- **Root Cause:** SwiftPM's build emits `*.swiftconstvalues` but, unlike Xcode, never runs `appintentsmetadataprocessor`, so Shortcuts would not see the actions.
- **Guardrail:** `Scripts/build_app.sh` runs the processor and bundles `Metadata.appintents`; `verify_bundle.sh` fails if an action or the Siri phrases are missing. `@Parameter` properties cannot live in a `nonisolated struct` under default MainActor isolation; keep that intent main-actor and mark its static metadata `nonisolated`.

## Episode 17: A Wrapping Banner in `safeAreaInset` Crashed the App When a Job Started
- **Root Cause:** `PowerStatusBanner` (shown above the job list while a job runs) used `.fixedSize(horizontal: false, vertical: true)`, so the detail column's minimum height depended on its width. In the real window (min size taken from the content, toolbar bridged) the split view re-evaluated column sizes on every pass until AppKit raised `NSGenericException` ("more Update Constraints in Window passes than there are views"). Plain `NSHostingView` render tests never ran that path, and an on-screen check was not possible without Accessibility permission. Introduced with the power banner in commit 3b96b34; found when the user added a single-file job.
- **Guardrail:** `ui_rules.md` §6; `WindowLayoutTests` hosts `ContentView` in an `NSHostingController` window (toolbar bridging, off-screen, display cycle running) and adds and runs jobs. Verified to crash without the fix and pass with it.
- **Side finding:** macOS's own `/usr/bin/rsync` failed under the sandbox; fixed in Episode 18.

## Episode 18: macOS's openrsync Never Worked Under the Sandbox
- **Root Cause:** openrsync runs its local receiver with `execvp("rsync")`; Homebrew's rsync came first in `PATH`, and the sandbox only allows the engine itself (`EPERM` → "exec on 'rsync'"). After that, `--extended-attributes` made it create `/private/tmp/.<pid>.._name` AppleDouble files (denied) and made `-n` runs open nonexistent `._` files. Its `-i` output is 9 columns, so verify found nothing. Earlier tests only checked openrsync's arguments, never a live run.
- **Guardrail:** `--rsync-path=<resolved engine path>` for openrsync only; no xattr flag for openrsync (quarantine still propagated, `-X` logged as dropped); `ItemizeParser.Format`. `SystemRsyncTests` copies, verifies and checks quarantine with `/usr/bin/rsync`, sandboxed and not, with a decoy `rsync` first in `PATH`.

## Episode 19: `--from0` After `--exclude-from` Silently Used Only the First Pattern
- **Root Cause:** rsync parses an `--exclude-from` file when it reads that option; `--from0` placed later did not apply, so the NUL-separated list was read as one line and only its first pattern (up to the first NUL) excluded anything. `--files-from` is read later, so routines were unaffected, which hid the problem.
- **Guardrail:** `RsyncCommand.exclusions` emits `--from0` first; `from0PrecedesListOptions` checks transfer, verify and conflict-check arguments; live tests check that skipped files keep their old contents.

## Episode 20: `--link-dest` Made Absent Files Look Present
- **Root Cause:** with a reference directory, `rsync -n -ii` reports files matching the previous backup as unchanged even though the destination is empty, so the conflict check saw "same-name files" that did not exist.
- **Guardrail:** `RsyncCommand.conflictCheck` drops reference-directory options.

## Episode 21: Spotlight Folds Case With the System Locale
- **Root Cause:** the content criterion relied on the `c` modifier of `kMDItemTextContent == "*text*"cd`. On a Mac set to Turkish, Spotlight indexes and folds the capital I as the dotless i (U+0131) and the dotted capital I (U+0130) as the plain i, so "isparta" did not find a file containing "Isparta" and an uppercase search with "I" missed lowercase text. Unit tests only checked the query string; the gap showed up in the first test against a real index (`mdimport` + `MDQuery`).
- **Guardrail:** `Spotlight.query(for:)` searches each i-like letter both as the plain i and as the dotless i; `SpotlightContentTests` indexes a real folder under `build/` (temporary folders are not indexed) and checks the dotted/dotless variants. It runs only when `mdutil` reports indexing enabled.

## Episode 22: Jobs Saved Before a New "Ask" Default Asked Every Time
- **Root Cause:** the same-name policy defaults to Ask, so jobs and routines saved before the setting existed suddenly asked on every run, although their users never chose that.
- **Guardrail:** `CopyOptions.suggestsRememberingConflictChoice` is decoded as true when the saved options have no `conflictPolicy`; the conflict sheet pre-checks "Remember" for them and `AppModel.resolveConflicts` clears the flag on the job and its routine. Covered by `conflictOptionsDecodeWithAskAsDefault` and `legacyJobsSuggestRememberingOnce`.

## Episode 23: An Opt-In Suite Hid a Regression From the Same-Name Check
- **Root Cause:** `StressTests` runs only with `COPIATOR_STRESS_FILES`, so the full suite skipped it after the same-name check was added. Its cancel-then-resume step drove the engine directly without applying `.conflictsSettled` to the job, so the resumed run stopped as "Needs decision". A fixed one-second cancel also made the outcome depend on tree size: with 20000 files the cancel fell inside the conflict check and the test still passed.
- **Guardrail:** the test cancels once bytes are being copied and applies the run's events with `JobQueue.apply`, as the app does. After a change to the engine's run flow, run the opt-in rounds too (`COPIATOR_STRESS_FILES=2000 swift test --filter StressTests`, `COPIATOR_VOLUME_TESTS=1 swift test --filter ForeignVolumeTests`).

## Episode 24: rsync Silently Deleted a File to Make Room for a Folder
- **Root Cause:** the same-name check only read `f` lines that were not new. When the destination held a file named like an incoming folder (or a link or empty folder where a file arrives), rsync showed the item as new (`cd+++`, `>f+++`) and deleted what was there; nobody was asked. Found by the red-team matrix case.
- **Guardrail:** `ConflictDetector` treats a new item whose path exists at the destination (`lstat`, parents must be real folders) as a conflict with `incomingFolder`; Keep Both renames the existing item. Covered by `redTeamItemsOfAnotherTypeAreAskedAbout` for every decision.

## Episode 25: An Escaped Backslash Never Matched
- **Root Cause:** `escapePattern` always escaped `\`. rsync treats a pattern as a wildcard pattern only when it contains `*`, `?` or `[`; otherwise it compares literally, so a pattern with the backslash doubled never matched a file name that contains a single backslash, and a skipped file was replaced. The unit fuzz test checked the escaping shape, not rsync's behavior.
- **Guardrail:** escape the whole pattern once and only when it is a wildcard pattern; `redTeamWildcardNamesAreExcludedLiterally` runs the real rsync.

## Episode 26: A Regex Could Hang a Scan Forever
- **Root Cause:** `NSRegularExpression.firstMatch` has no limit, and the scanner checks cancellation only between items, so `(a+)+$` on a 40-character name never finished (nor did the Try field on the main thread).
- **Guardrail:** `.reportProgress` with a step budget (a count, not a clock); `RunawayRegex` fails the job with `logRuleRegexTooComplex`.

## Episode 27: Unchecked Number Conversions in Rule Evaluation
- **Root Cause:** "within the last N days" converted the rule's `Double` to `Int` without bounds; validation accepted any finite positive number, so 1e19 crashed the app. Video sizes were converted the same way.
- **Guardrail:** clamp to `maxCalendarAmount`, range-check pixels; `volumeHugeRuleNumbersNeverTrap`, `volumeMediaPixelSizesAreRangeChecked`.

## Episode 28: Numbered Copies Lost the Quarantine Flag
- **Root Cause:** quarantine propagation runs on the main transfer's paths before keep-both copies exist; without `-X` (openrsync or attributes off) the numbered copy of a downloaded file had no quarantine.
- **Guardrail:** `copyKeepingBoth` writes the source's quarantine value on each numbered copy when attributes are not copied; `penetrationQuarantineReachesNumberedCopies`.

## Episode 29: Matrix Fixtures That rsync Considered Identical
- **Root Cause:** several new tests wrote "yeni" and "eski" (same size) in the same second; rsync's quick check (size + mtime) skipped them, so "replace" seemed broken. A 0555 folder also turned out not to block the owner's rsync, which makes it writable temporarily.
- **Guardrail:** fixtures for replacement use different sizes; "cannot write" scenarios use a Finder-locked (`uchg`) file.

## Episode 30: Pipe Readers Starved on the GCD Pool
- **Root Cause:** `CommandRunner` drained stdout and stderr with blocking reads on `DispatchQueue.global()`. When the matrix ran many processes beside other suites, a reader for `/bin/cat` was not scheduled before the 2-second `drainGracePeriod` that starts at process exit, so `runnerFeedsInput` saw empty output. `Process` itself does not leak pipe descriptors (checked with `lsof`).
- **Guardrail:** each pipe is drained on its own `Thread`; the grace period only covers grandchildren holding a pipe open.

## Episode 31: A Single Trim Let a Template Climb Out of the Destination
- **Root Cause:** `RoutePlacement.component` trimmed spaces, removed leading dots, then trimmed spaces again. ". .." lost its first dot and its space and came out as "..", so a folder template could stage a path above the destination. Found by `fuzzPlacementAndDatesStaySafe` minutes after the feature was written; the hand-written red-team case used "../.." and passed.
- **Guardrail:** trim spaces and leading dots in a loop until the value stops changing, and refuse staged targets with "." or ".." components (`redTeamPlacementNeverLeavesTheDestination` now uses ". ..").

## Episode 32: rsync -L Reads Attributes From the Link
- **Root Cause:** when building the placement staging tree, `rsync -L`/`--copy-unsafe-links` copied the referent's contents and times but took extended attributes from the symbolic link itself, so quarantine and Finder tags were lost; `-L` also followed links inside packages, turning `Versions/Current` into a copy and an absolute link into the contents of a file outside the source.
- **Guardrail:** copy the source's attributes onto each staging link, use `--copy-unsafe-links`, mirror packages with only package-internal relative links, and test tags, quarantine and package links in `LivePlacementTests`.


## Episode 33: A Fixed Sleep Before Cancel in the Resume Test
- **Root Cause:** `interruptedCopyResumesWithTheSameCommand` cancelled after 400 ms. With the larger suite running in parallel, the cancel sometimes landed before the same-name check finished, so no `.conflictsSettled` event existed and the test's expectation about the resolution failed (the same timing flaw as Episode 23).
- **Guardrail:** cancel once a progress event reports transferred bytes; never cancel on a fixed delay in engine tests.

## Episode 34: The On-Device Model Wrapped Tokens in Brackets
- **Root Cause:** asked for a name template, Apple's on-device model answered `123456789_El_({month}_{yy}).pdf`: right idea, wrong form. Model output cannot be used as is.
- **Guardrail:** `Suggestions.cleanTemplate` strips quotes, brackets, prefixes and extensions and validates tokens; ranking answers are reduced to candidate numbers. Tests use a fake model; a live smoke test only checks that results are valid.


## Episode 35: Packages With the Same Total Size Looked Identical to Sync
- **Root Cause:** `SyncPlanner.same` treated two package folders (.app, .photoslibrary…) as the same when their total sizes matched, so a changed package whose files happened to add up to the same size was never synced. Found when a mutation (sync with `--delete`) went unnoticed and the package test written to catch it failed for this other reason.
- **Guardrail:** packages are compared file by file (`sameTree`: same names, sizes, and equal times or SHA-256); `packagesAreCopiedWithoutDeletingInside` also proves that a sync never deletes inside a package.

## Episode 36: Name Fixes Renamed Files That Had No Fixes
- **Root Cause:** the first version of `RoutePlacement.target` ran every name through `component()` after the (empty) fix list, so with only a folder template `.gizli` became `gizli` and `a:b.txt` became `a-b.txt`. No existing test pinned the name of a file whose route had no name template.
- **Guardrail:** names change only when a name template or a fix with a pattern exists; `namingModes` asserts that hidden and `:` names pass through unchanged, and the mutation round checks that guard.

## Episode 37: A Real Account Number in Tests and Docs
- **Root Cause:** an example template copied from the user's own scripts carried what looks like a real subscriber number into tests, README, CHANGELOG and a code comment (commit 178c8b4, not pushed). A test folder also used the user's first name.
- **Guardrail:** examples and fixtures use dummy values (`123456789`, `987654321`, `Belgeler(MacBook)`-style names); before writing a sample from the user's files, replace every identifier. Search with `grep -rI` over the working tree, not `git grep`: the first sweep used `git grep` and missed two untracked test files. The pushed history has no copy; the unpushed commit still does and needs the user's decision.

## Episode 38: The App Fixture Already Had Files in Its Source Folder
- **Root Cause:** the first app test for suggested placement used `Kaynak`, where `Fixture` already writes `not.txt` and `alt/b.txt`; three files were undecided instead of one, so the job kept asking after the test answered for one file.
- **Guardrail:** app tests that count selected files use their own source folder (`Faturalar`), not the fixture's `Kaynak`.

## Episode 39: A Local Model Server Is Not Automatically Local
- **Root Cause:** the user's Ollama lists cloud models (`…:cloud`, `remote_host: https://ollama.com:443`) next to local ones; picking one would send file names and contents to the internet through 127.0.0.1. A local server can also redirect a request elsewhere, and a system proxy could see localhost traffic.
- **Guardrail:** `LocalModelServer` filters cloud models from the list and `LocalServerSuggestionModel` refuses them by name, the address is fixed to 127.0.0.1, the session has no proxy, cache or cookies, redirects are refused (`localServersAreAskedOnLoopbackOnly` redirects to a 200 endpoint so following it would pass), and only 200 responses from 127.0.0.1 are read.

## Episode 40: Two Suites Raced on the Shortcut Target
- **Root Cause:** `IntentTarget.model` is one process-wide closure. `AutomationAppTests` and `RoutineAppTests` are each `.serialized`, but they run in parallel with each other; a routine test reset the target to `AppModel.shared` while the shortcut test was still calling it, so "job not found" came from another model. Added suites shifted the timing and exposed it.
- **Guardrail:** tests that set `IntentTarget.model` take `IntentTargetLock` first (an async FIFO lock on the main actor) and release it after restoring the target.

## Episode 41: A Successful Push Reported as Rejected
- **Root Cause:** git spoke HTTP/2 to GitHub. GitHub's activity log shows a single push (f0594b0 → 623b80a) and the local tracking ref was updated by that push, yet the client printed `cannot lock ref 'refs/heads/main': is at 623b80a but expected f0594b0`: the ref update was sent a second time after the server had applied the first one.
- **Guardrail:** the repository is pinned to `http.version HTTP/1.1` (local git config). After every push, `git ls-remote origin refs/heads/main` must equal the local SHA and the GitHub activity log must show exactly one push; a reported rejection is checked on the server before anything else, never retried blindly and never force-pushed.

## Episode 42: The Model Copied the Example Answer
- **Root Cause:** the three-language evaluation (`AIEvaluationTests`) showed Apple Intelligence picking the third candidate first in 8 of 9 folder questions, in every language: the ranking and placement instructions said "for example: 3, 1". The placement prompt also showed an example new folder, and the folder-template prompt's example was exactly the answer the evaluation expected, which would have inflated that score. Name templates failed for every model because the instructions did not say to keep the examples' fixed text instead of the new file's words; one answer also ended with a dot.
- **Guardrail:** instructions describe the answer format but never contain an answer that can be copied (`instructionsHaveNoAnswersToCopy`); `cleanTemplate` trims trailing dots and spaces; every prompt change is measured with `COPIATOR_AI_EVAL=1` before and after.

## Episode 43: Apple's Model Chose by Position, Not by Meaning
- **Root Cause:** with the example numbers removed from the prompts, Apple Intelligence still picked the first candidate in English and Romanian (before, it picked the third, copying "3, 1"): the small on-device model answers with a list position, not the folder that fits. Accuracy went from 5/18 to 3/18 while Ollama stayed at 15/18.
- **Guardrail:** Apple chooses by folder name through guided generation (only listed names can be produced), with greedy sampling, and is asked twice with the list reversed; disagreeing answers are not used (`byNameChoiceCatchesPositionalBias`). Templates must reproduce the destination's examples. Real fine-tuning (a LoRA adapter for the system model) needs Apple's adapter toolkit and entitlement and is on the roadmap as a decision.

## Episode 44: Templates Were the Wrong Job for a Language Model
- **Root Cause:** both models failed most name and subfolder templates even after prompt fixes, yet a template is fully determined by the examples' fixed text and date parts. Asking a 2–3B model to derive it was slower and less reliable than a deterministic rule.
- **Guardrail:** `TemplateInference` derives templates by rule first and a model is asked only when the rule finds nothing; every template must still reproduce the examples. A single odd example must not decide the template (the fallback group needs at least two examples), and folder templates never get a `{name}` part.

## Episode 45: Apple's Guardrails Refuse Insurance, Tax and Health Files
- **Root Cause:** in the 81-question evaluation Apple Intelligence returned errors (counted as "engine unavailable") only for insurance, tax return, health insurance, prescription and vaccination files: its safety guardrails refuse these topics. The rule baseline (`FolderSuggester` top choice) already chose 28 of 30 folders with contents, more than Apple's 21. A full test run right after the evaluation also failed a timing-sensitive pause test once while Ollama's 8 GB model was still loaded on the 16 GB Mac; alone it passed three times in a row.
- **Guardrail:** a guardrail refusal is just another failed attempt: Automatic moves on to the next model and the rule order stays, never an error dialog. Measure the Automatic chain, not only single models, because that is what users see; unload local models (`ollama stop`) before running the full suite after an evaluation.

## Episode 46: Apple Answered First and Pre-empted the Better Model
- **Root Cause:** in Automatic mode Apple answers first; when it was confident (consensus and its own fit check passed) its wrong existing-folder picks for documents with no fitting folder (a lease or a diploma under payslips) were used and Ollama was never asked. Automatic scored 71/81 while Ollama alone scored 74.
- **Guardrail:** Apple's existing-folder picks are cross-checked by the next ready model and its decision wins on disagreement (`automaticCrossChecksApplesFolderPicks`). Automatic then matched Ollama alone (73/81, run-to-run variance is about one question) with fewer wrong suggestions (7 instead of 10).

## Episode 47: Skipping a Hidden File Skipped the Whole Folder
- **Root Cause:** the integrity walk called `NSDirectoryEnumerator.skipDescendants()` for every skipped name, including `.DS_Store`. Called while the enumerator stands on a file, it skips the rest of the enclosing directory, so a folder listed after `.DS_Store` was never checked. `Suggestions.exampleFolders` had the same pattern for its depth limit.
- **Guardrail:** call `skipDescendants()` only when the current item is a directory (checked with `lstat`); `archiveIntegrityFindsSilentCorruption` puts a `.DS_Store` before a subfolder and a mutation that drops the directory check fails it. Recorded in the code graph impact map.

## Episode 48: A Safety Check That No Test Could Reach
- **Root Cause:** mutation testing removed the re-hash before moving a duplicate to the Trash and the test still passed: the test changed the file's size after the scan, so the earlier size check already refused it and the content check was never exercised.
- **Guardrail:** when guards are layered (size, then contents), each test case must get past the earlier guards and be caught only by the one under test; the duplicate test now changes the contents without changing the size. All 11 guards of the archive health features were checked by removing them.


## Episode 49: Spotlight Answered One Spelling Before the Other
- **Root Cause:** under the full suite's load (integrity hashing, live rsync runs) `SpotlightContentTests` found the new file for the lowercase word but not, a moment later, for the uppercase spelling: the index was still settling and only the first query waited for it. Alone the test passed three times in a row.
- **Guardrail:** every query against an external, eventually consistent index waits for its own result (the test's `search` helper polls each spelling); only the expected-empty query is asked once.

## Episode 50: A Folder's Volume Name Is Not the Disk's Name
- **Root Cause:** the eject log and notification first took the disk name from `volumeLocalizedName` of the volume URL. In the app test the fake disk is a folder on the internal disk, so the name came back as the internal disk's name; on a real mount point both agree, which hid the dependency.
- **Guardrail:** names shown for a disk come from `FileManager.displayName(atPath:)` of the mount point; `LiveDiskEjectTests` checks on a real APFS disk image mounted at a custom folder that the shown name is the volume name, not the folder's.


## Episode 51: A Build Error Counted as a Surviving Mutant
- **Root Cause:** the mutation harness classified a run as a build error only when the output contained ": error:", but the Swift driver printed "error: <path>:<line> …" for a test that used the keyword `internal` as a variable name. Three mutants were reported as missed although no test had run.
- **Guardrail:** a mutation run counts as caught only with a failed test (✘) and as missed only when "Test run with" appears; anything else is a build error that must be fixed first. Always run the edited test once before mutating.

## Episode 52: The Stress Probe Never Looked Inside the Job List
- **Root Cause:** `Scripts/StressProbe.swift` came from a project whose outlines hold tens of thousands of archive entries, so it skipped every `AXOutline`, `AXTable` and `AXRow`. Copiator's job list is an outline (`copiator.joblist`), so `copiator.job.toggle` was never found, pause and resume failed, and the copy checks that followed reported an unfinished copy.
- **Guardrail:** the probe searches the job list's rows and still skips other long lists; when a probe reports "element not found", measure the real accessibility path (the button sat at depth 12) before suspecting the app.

## Episode 53: Notifications Passed Every Test and Never Appeared
- **Root Cause:** every notification test injects `notifier`, so the suites proved what the app asks for, not what macOS shows. In the installed ad-hoc signed app, `requestAuthorization` fails with "Notifications are not allowed for this application", and the Dock does not show Copiator's badge, although `DockProgress.update` runs with the right values.
- **Guardrail:** features that go through the operating system (notifications, Dock tile, App Intents) are checked in the real, signed bundle before a release, with a bare probe app to separate system policy from app code; a release does not claim them until that check passes.

## Episode 54: The Check on Connect Raced the Backup on Connect
- **Root Cause:** `volumeDidMount` started the integrity check at once, in parallel with the job that also starts on that disk, so the first check recorded an empty folder and could have recorded rsync's temporary files as later "missing" ones.
- **Guardrail:** checks on connect wait in `pendingIntegrityChecks` until `DiskEject.isBusy` is false for the volume, and `integrityOnConnectWaitsForTheDisksJobs` (with two guards checked by mutation) keeps the order: jobs, then the check, then the eject.

## Episode 55: Blaming the System for a Dock Bar the App Never Drew
- **Root Cause:** the Dock showed no progress for Copiator, and after a bare test app under Copiator's bundle id could not show a badge, the report blamed system policy. The user remembered a green bar, which came from the sister download app: it draws its tile itself, while Copiator placed a system `NSProgressIndicator` on the tile, which never appeared in the Dock (a build from before the session behaved the same). Requesting notification permission without `.badge` also keeps a registered app's drawn tile hidden.
- **Guardrail:** when a user says something used to work, compare with the sister app or an older build before concluding; the Dock tile is drawn (`DockTileView`), notification permission includes `.badge`, and `DockProgressTests` checks the drawn pixels. A live check during a real copy is part of the hands-on round.

## Episode 56: Blaming the Signature for a Prompt the Location Withheld
- **Root Cause:** notifications never appeared and `requestAuthorization` failed with UNErrorDomain 1, so the report pointed at the ad-hoc signature and parked the problem behind Developer ID (roadmap 11). The comparison mixed two variables: the copy that got the prompt was both differently signed and opened from `/Applications`. An ad-hoc probe copied to `/Applications` got the prompt too; the same probe in `/tmp` or `build/` did not.
- **Guardrail:** change one variable at a time before blaming signing or system policy; for privacy features test the installed app in `/Applications`. Copiator now asks at launch and explains a blocked permission in a banner (`PermissionTests`), and hands-on rounds run from `/Applications`.

## Episode 57: Deleting the Backup in the Same Command as the Check
- **Root Cause:** after a hands-on round the settings were restored with `defaults import` and compared with the backup, but the same shell command also deleted the backup, so when the comparison reported a difference (most likely AppKit's own window and open-panel state) there was nothing left to compare or restore from. The job list matched; the user settings visibly did too.
- **Guardrail:** delete backups only in a separate step after the comparison passed; when a restore check fails, keep the backup and report the exact difference. During UI rounds, check that the app is frontmost before every keystroke, prefer accessibility actions over keys, and keep the display awake with a time-limited `caffeinate -d` that is stopped afterwards.

## Episode 58: A Flaky Test That Was a Real Bug
- **Root Cause:** "undo last run" decided whether a file was created by the run from its creation time. rsync `-t` sets the copy's modification time to the source's, and macOS then moves the creation time back to it, so every copy of an older source file looked older than the run and undo would have moved nothing in real use. The tests passed because their source files were written seconds before the run; under parallel load the gap grew past the 2-second tolerance and the test failed only sometimes.
- **Guardrail:** time-based evidence must be checked against realistic data (old source files, preserved times); the undo test now uses year-old sources and the decision uses the status-change time. A test that fails only under load is investigated with recorded timestamps before it is called flaky.


## Episode 59: Undo That Sent Both Sides to the Trash
- **Root Cause:** "undo last run" knew only what a run created at the destination. A run with "Move to the Trash after copying" had also moved its sources to the Trash, so undoing it moved the copies there too and left the only copies of the files in the Trash. Found by comparing Copiator with the `ev` scripts, whose undo puts moved files back. The same comparison showed the undo log line printing pointer-sized numbers: log arguments are stored as text, and the string used `%ld`.
- **Guardrail:** the trash step returns where each item went (`SourceTrash.systemTrashLocating`) and the undo record carries it; `RunUndo.restoreSources` puts sources back first and keeps the copy of any source it cannot restore. `logStringsTakeTextArguments` keeps every `log…` string on `%@`. When adding a destructive step, check what its undo means for the other side of the copy.

## Episode 60: `standardizedFileURL` Is Not a Neutral Normalizer
- **Root Cause:** archive search built relative paths from `url.standardizedFileURL.path`, which turns "/private/var/…" into "/var/…" while the resolved root kept "/private", so every result fell back to its bare file name.
- **Guardrail:** compare paths that come from the same source of truth (the enumerator's raw `url.path` against the resolved root); use `standardizedFileURL` only on both sides of a comparison, never against a `realpath` result.

## Episode 61: A Timeout on the Shared Pool
- **Root Cause:** the 1.2.0 release run failed `runnerTimesOut` (no timeout for `sleep 5` with a 0.3-second limit), while five full runs before it passed. Instead of calling it flaky, a measurement showed that a `DispatchQueue.global().asyncAfter` timer fired after 8.8 seconds while the shared pool was full of blocking work; a private serial queue fired on time. A private *concurrent* queue did not help: it waits for the same pool. `CommandRunner` used the shared pool for the timeout, the forced stop and the blocking wait for the last output.
- **Guardrail:** timers live on `CommandRunner.timers` (serial), the drain wait on its own thread; `runnerTimesOutWhileTheSharedPoolIsBusy` fills the pool briefly and fails when the timeout goes back to the shared pool (checked by doing exactly that). A test that fails only under load gets a measurement before it is called flaky.


## Episode 62: A Rule Changed at One Entry Point but Not Its Twin
- **Root Cause:** when an unplugged disk stopped being an error, `saveRoutine`, `runRoutine` and the import switched to `JobValidation.check(allowUnmounted: true)`, but `runRoutine(_:on:)`, which serves "Send to Routine" (Finder service, drops, Shortcuts), kept the strict check. Sending items to a routine with a route to YEDEK while the disk was unplugged refused the whole send. It surfaced only when the user asked whether the Finder service works from other folders.
- **Guardrail:** when a validation rule changes, list every caller of the validator (`grep "JobValidation.check("`) and every entry point that queues the same kind of job, and decide for each. `sentItemsWaitForAnUnpluggedDisk` covers the send path and fails with the strict check (verified).


## Episode 63: Arhivar's 2026-11-08 Lessons Applied Here Before They Could Bite
- **Context:** Arhivar's 7-Zip update failed on 2026-11-08 because GitHub's Frankfurt edge answered 504 for every `releases/download` URL while the API worked; the same day its tests were found to have left thousands of empty plists in `~/Library/Preferences`. Copiator shares both patterns: `update-rsync.sh` had one download URL, and the `Fixture` and `SettingsTests` opened plain-named `UserDefaults` suites (about 4,900 `CopiatorAppTests-…plist` and `CopiatorSettings-…plist` files were on this Mac).
- **Solution & Guardrail:** `update-rsync.sh` reads the asset's API URL from the release listing it already fetches, accepts it only under `api.github.com/repos/RsyncProject/rsync/releases/assets/` and retries the download there with `Accept: application/octet-stream`; the SHA-256 check is unchanged. `package.sh` fails when `lipo -archs` of the bundled rsync lacks an architecture in `ARCHS`. `LaunchServicesRegistration.registerIfBuildChanged()` re-registers the bundle on the first launch of a new build (never in the test bundle). Tests open settings only through `TestDefaults` (Descarcator's class, path-named domains in a temporary folder, `CFPreferencesAppSynchronize` before deleting), `TestDefaultsTests` scans `Tests/` for any other suite opening, and `package.sh` compares `~/Library/Preferences` before and after the run.
- **Pitfall:** the scanning test flagged its own doc comment, which quoted `UserDefaults(suiteName:)`; comments in that file must not spell the pattern.
- **Same day:** `update-rsync.sh check` showed rsync 3.5.2 (4 Nov 2026: CVE-2026-119741, interrupted `--append`/`--inplace` writes, an out-of-bounds write after a read error). Because the in-app update needs the Command Line Tools, the new engine ships as Copiator 1.2.1; `update-rsync.sh install` took the github.com path (the edge had recovered), so the API fallback has still only been exercised by reading the script, not by a failed download.
- **Not covered:** when `api.github.com` itself is unreachable both the rsync check and the app update check fail with "Could not reach GitHub" (correct, no mirror). The old plist files were left in place.

## Episode 64: rsync 3.5.2 Changed Its Progress Numbers and Escapes Turkish Letters in the C Locale
- **Context:** the first full test run with the vendored rsync 3.5.2 (built for 1.2.1) failed nine tests: every progress-driven test (`fraction` nil, interrupted copies that never interrupted and then asked for a decision), the conflict red-team test and the diagnostics report, plus the three tests that spell the version.
- **Evidence:** the 3.5.1 and 3.5.2 binaries were run side by side on the same folder with Copiator's flags. 3.5.2 prints `15,000B  99%       0B/s`, `3.00MB  99%    231MB/s`, `1B 100%      83B/s`; 3.5.1 printed `15,000  99%    0.00kB/s`, `3.00M`, `0.09kB/s`. With an empty environment (`env -i`, as Launch Services starts an app) 3.5.2 wrote `Foto\#237raflar` for a folder name whose fifth letter is the g-breve (U+011F, bytes 0xC4 0x9F) while 3.5.1 and 3.5.2 under `LANG=en_US.UTF-8` wrote the raw bytes: the new "escape terminal control characters" rule treats UTF-8 continuation bytes 0x80–0x9F as C1 controls in the C locale, and the Turkish g-breve and s-cedilla letters (U+011E, U+011F, U+015E, U+015F) all have one. Swift had already decoded stdout as a String, so the lone 0xC4 became U+FFFD and `ItemizeParser.unescape` could not repair it.
- **Second measurement:** with `-8` the itemized names were raw again, but the unreadable-file error on stderr still read `okunamaz \xC4\#237.jpg`: `-8` covers the file list only. `LC_CTYPE=UTF-8` (or `LC_ALL=en_US.UTF-8`) in the child's environment fixed both; `CommandRunner.childEnvironment` adds it when `LC_ALL`, `LC_CTYPE` and `LANG` name no UTF-8 locale, and drops a non-UTF-8 `LC_ALL`.
- **Solution & Guardrail:** `RsyncProgressParser.parseBytes` strips a trailing `B`, `parseRate` knows `B/s`, `KB/s` and `TB/s`; `parsesRsync352ProgressLines` keeps the 3.5.2 lines. `baseFlags` adds `-8` (`-rltDh8X`), which openrsync also accepts; the 3.5.1 escaping of real control characters is unchanged. The release NEWS said "escaped terminal control characters in filenames … while preserving printable text in the active locale", which is only safe when the process has a locale: an app launched from Finder has none. After every engine update, run the full suite with the new binary before touching the version number, and diff the engine's output with the old binary under `env -i`, not only in a shell that has `LANG`.

## Episode 65: Spotlight Was Asked Up Front for Every Content Text
- **Context:** on 2026-11-23 the user reported that a 16-route bill routine (252 "text inside files" conditions, 26 different texts, every route limited to PDFs) did its job but was slow, and asked whether the rules stop at the first decisive result.
- **Root Cause:** per-file evaluation did short-circuit, but `RuleScanner.scan` asked Spotlight for every content text of every rule set before looking at a single file. `Spotlight.query(for:)` searches each dotted or dotless I letter both ways (Episode 21), so a text with six such letters is 64 wildcard terms. The queued job then scanned again with its own route's texts.
- **Evidence:** the same queries through `mdfind -onlyin ~/Downloads` took 13.2 s for a three-word bill heading with six I-like letters (64 terms), 9.0 s and 6.8 s for two 32-term texts, about 1 s for the short ones. A probe built from the core sources ran the routine's pre-scan on the almost empty Downloads folder: 52.17 s and 51.13 s at HEAD, 0.02 s and 0.01 s after the change. The folder size did not matter; the wildcard query walks the index.
- **Solution & Guardrail:** `RuleEvaluator` decides a content condition from `RuleItem.textContent` whenever the text can be read and asks Spotlight (`contentLookup`) only for items without readable text; `SpotlightLookup` memoizes each text for one scan and is shared by all rule sets. `spotlightIsAskedOnlyForUnreadableItems` counts the lookups (none for readable files, matching or not) and checks the memo; `scanMatchesReadableFilesWithoutSpotlight` runs two rule sets over an unindexed folder.
- **Accepted trade-off:** a PDF with a text layer no longer matches through a word that only Spotlight's index holds (the user chose the lazy lookup after this was named). A PDF without any text layer still goes to Spotlight.
- **Not covered:** the full suite had three failures that also fail at HEAD without this change (`snapshotsLinkUnchangedFilesAndPrune`, `linkDestSnapshots`, `browseVersionsAndRestore`: unchanged files in a second snapshot were not hard links); see Episode 66. `ArchiveSearch` still asks Spotlight up front (one text per search).

## Episode 66: A Provenance-Tracked rsync Binary Broke `--link-dest` in the Tests
- **Context:** on 2026-11-23 three tests failed in the full suite and also at HEAD: `snapshotsLinkUnchangedFilesAndPrune`, `linkDestSnapshots` and `browseVersionsAndRestore`. Every job succeeded, but an unchanged file in the second snapshot had its own inode.
- **Root Cause:** macOS tracked this Mac's `Vendor/rsync/rsync` file for provenance, so every file that binary created received `com.apple.provenance` (the binary's own 11-byte value). Copiator runs rsync with `-X`; the source file had no such attribute, the copy in the previous snapshot had it, so rsync treated the two as different and copied instead of linking (itemized as `cf........x`).
- **Evidence:** raw `rsync -rltDh8X --link-dest` reproduced it outside the tests. A byte-identical copy of the binary did not stamp and linked. The rsync inside `/Applications/Copiator.app` (1.2.3) linked and did not stamp. With `--filter='-x com.apple.provenance'` the tracked binary linked too and other attributes were still copied.
- **First attempt failed:** `xattr -d com.apple.provenance Vendor/rsync/rsync` removed the attribute, but the file kept stamping what it wrote and the three tests still failed. The tracking follows the file itself, not the attribute. A child of a tracked process (rsync started from Homebrew's python) wrote that parent's value instead.
- **Solution:** the binary was replaced by a fresh copy of itself (`cp` to a new file, then `mv` over the old one): same SHA-256 as `Vendor/rsync/SOURCE.txt`, valid ad-hoc signature, nothing for git to record. The three tests passed and the full suite passed (374 and 150 tests).
- **Decision:** the user found the `-x com.apple.provenance` filter too much for a problem seen only in the test environment, so the engine's arguments are unchanged (deferred, not rejected). Reconsider it if the stamp returns or a user reports snapshots that take the space of full copies.
- **Not known:** why this file became tracked while the installed app's rsync, which carries the same attribute, does not stamp; and how a copy installed from a downloaded disk image behaves.

## Episode 67: Measure Before Optimizing the Rule Scan
- **Context:** after Episode 65 three more scan costs were read from the code (folding the whole text for every content condition, walking subfolders a depth rule excludes, hashing the source once per route for "copy at the destination") and the user asked for them to be handled (2026-11-23).
- **Evidence:** a probe built from the core sources ran the 16-route bill routine (252 content conditions) over 75 archived PDFs: 4.58 s; with the text folded once per file 3.18 s; the matched files were identical in both runs and identical to the engine before Episode 65. SHA-256 of all 75 PDFs (37 MB) took 63 ms.
- **Solution & Guardrail:** `RuleItem.foldedTextContent` and `ContentReader.containsFolded`; `RuleEvaluator.maxDepth` with pruning in `RuleScanner` only when every rule set has a limit (`depthLimitPrunesDeeperFolders`). The source hash was left alone because it does not matter at that size.
- **Left as designed:** `ArchiveSearch` asks Spotlight once per search before walking the archive; on an indexed volume that replaces reading every file, so it is not made lazy. A search text with many dotted or dotless I letters still pays for the expanded query (Episode 21).
- **Not measured:** the depth pruning was tested for correctness, not timed on a large Downloads tree.

## Episode 68: The Routine Editor Built Every Row and Redrew All of Them
- **Context:** on 2026-11-24 the user reported that "edit" on a long routine showed the busy cursor for a long time and that the sheet then stuttered. Their routines have 16 routes with 300 conditions and 4 routes with 107.
- **Root Cause:** a grouped `Form` on macOS is not lazy, so `RoutineEditorSheet` built every condition row of every route at once (about 6,000 views for 16 routes), and every route with an active placement opened its `PlacementEditor`. The whole routine is one `@State`, and rows take a `Binding` and closures, which SwiftUI cannot compare, so one keystroke re-ran every row. Each redraw also read folder icons and volume state, and every `PlacementEditor` probed the local models.
- **Evidence:** an off-screen probe in a debug build with a synthetic routine of the same shape (16 routes, 304 conditions, placement on every route): opening 8.5 s (3.7 s with placements closed), a keystroke about 1.3 s; a 1-route routine took 0.2 s and 15 ms. After the change: opening 0.5 s, a keystroke in the name 15 ms and in a condition 70 ms.
- **Solution & Guardrail:** `RoutineRouteSection` shows a summary row and builds its rows only while open (the first route opens with the sheet) and is `Equatable` on its values, index included because `ForEach` bindings are index-based. Path state is read when a path changes; local models are probed once per sheet. `editorBuildsOnlyTheOpenRoute` counts the editable fields.
- **First attempt failed:** wrapping the section in `.equatable()` made the `Form` lose its sections (headers drawn as rows, all routes in one box, labels stacked), and putting the rows inside a `DisclosureGroup` did the same to the rows. The conformance alone is enough for a view that holds closures, and the rows stay direct children of the `Section` under an empty `DisclosureGroup` used as the toggle row. Check the PNG (`COPIATOR_SNAPSHOT_DIR`) after structural changes to a `Form`.
- **Accepted trade-off:** the "disk not connected" note is refreshed when a path changes or a save is tried, not on every redraw; a closed route forgets its unsaved trial text and pending suggestion in `PlacementEditor`.
- **Not measured:** the release build, the real app window and the user's own routine; a keystroke still redraws the whole open route, so its cost grows with that route's conditions (the user's largest route has 29). The lag the user mentioned in "some settings" was not located outside this sheet.

## Episode 69: Saving All Jobs on the Main Thread for Every Event
- **Context:** on 2026-11-24 the user asked for a general interface performance test and then for the two weak points it found to be fixed. Their own `jobs.json` holds 2 jobs (30 KB), so neither affected them yet.
- **Evidence (off-screen, debug build, synthetic jobs with 500 log lines and 100 runs each):** `JobStore.save` took 17 ms for 5 jobs, 256 ms for 100 (16 MB) and 2.6 s for 1,000 (164 MB). During a 600 MB copy with 300 such jobs in the list the main thread was late by 654 ms on average and the window refreshed 8 times in 5.4 s. `diagnosticReport()` took 63 ms for 5 jobs, 5.0 s for 100 and 47.8 s for 1,000, although it prints only the last 50.
- **Root Cause:** `AppModel.apply` called `save()` for every phase and log event, and `save()` encoded and wrote every job synchronously. The report passed the paths of all jobs to `DiagnosticMasker.text` for each log line, which built a set, sorted it and computed the mask of every path (a SHA-256 per component) whether or not the line contained it, and it created an `ISO8601DateFormatter` per line.
- **First attempt was not enough:** deferring only the event saves and keeping a synchronous save for actions left stalls of 0.8 to 1.6 s at the start and end of a run, because a synchronous save waits for the background write in flight and then writes again. Deferring one more mid-run save made it worse (2.7 s) for the same reason.
- **Solution & Guardrail:** every `save()` goes through `JobSaveQueue.saveSoon` (one serial queue, a ticket so only the newest queued save is written); `flushSaves()` waits for the last write in `prepareForTermination` and at the end of `waitUntilIdle`. After: 20 ms average lateness and about 120 refreshes in the same copy. The masker prepares the paths once (`prepare`, `text(_:known:)`); after: 0.2 s for 100 jobs and 1.0 s for 1,000 (1.8 s when every job has its own source). `JobSaveQueueTests` and `preparedKnownPathsMaskLikeTheList` cover both.
- **Accepted trade-off:** a change is on disk a moment after the action instead of before it returns, so a crash in that moment loses the last change; the file is still written atomically. A save error is shown after the write fails, not inside the action. Tests that read `jobs.json` directly call `flushSaves()` first (three tests and `Fixture.relaunch` / `cleanUp` were changed).
- **Probe pitfalls:** a nested `RunLoop.main.run(until:)` inside a `@MainActor` test does not run the model's main-actor tasks, so a job stayed in "scanning" for 60 s; use `await Task.sleep` in the measuring loop. Clicking the first `NSSwitch` of the Advanced settings tab opened a modal `NSOpenPanel` and hung the test for 10 minutes; do not send clicks to controls that open panels.
- **Not located:** with 5 jobs a run still shows three stalls of 250 to 600 ms that are neither saving nor the sleep guard; with 300 jobs about ten refreshes are still later than 50 ms (longest 0.6 s). Selecting a job takes 75 ms with 5 jobs and 410 ms with 1,000. The release build and a real window were not measured.

## Episode 70: Every Row's Context Menu Filtered the Whole Job List
- **Context:** the stalls Episode 69 left unlocated (2026-11-24): with 300 jobs about ten refreshes later than 50 ms during a copy (longest 0.6 s), three short stalls per run with 5 jobs, and slow selection and filter changes with 1,000 jobs.
- **Evidence:** `sample` on the test process during the copies (1 ms interval, main thread). With 300 jobs, 1,093 of about 2,000 busy milliseconds were in `JobListView.contextMenu(for:)` → `AppModel.removableJobs` → `filter`, called once per row. With 5 jobs the app's own time was in `JobDetailView.body` → `AppModel.commandPreview` → `SandboxProfile.forTransfer` / `resolved` and in `DiskSpace.availableCapacity`.
- **Root Cause:** `.disabled(model.removableJobs.isEmpty)` in the row menu copied every removable job for every row on every redraw. `CommandPreview(command: model.commandPreview(for: job))` rebuilt the command, with `realpath` and the sandbox profile, on each progress update of the selected running job.
- **Solution & Guardrail:** `hasRemovableJobs` (`contains`, no copy) and both list-wide menu states computed once in `JobListView.body`; `JobCommandPreview` is `Equatable` on the job's id, kind, paths, options and run count. After (off-screen, debug build): 1,000 jobs open in 0.6 s instead of 1.2 s, selection 110 ms instead of 410 ms, filter 9 ms instead of 250 to 300 ms; with 300 jobs the longest stall during a copy is about 110 ms and four or five refreshes are later than 50 ms; with 5 jobs one to three.
- **Left as designed:** `DiskSpace.availableCapacity` takes about 17 ms and runs once when a run finishes (the fill forecast needs the value in that run's history entry) and once in the forecast view. The remaining time in the samples is drawing; the off-screen harness draws in software, so it overstates that part.
- **Probe pitfall:** output redirected to a file is buffered, so waiting for a marker line before sampling starts too late; start sampling after a fixed delay. `pgrep` needed the shell sandbox off to see the test helper.

## Episode 71: Three Small Costs the User Asked to Clear
- **Context:** on 2026-11-24 the user asked for the three items Episode 70 had left as designed: 75 to 110 ms to select a job whose log is full, about 17 ms for the free-space query when a run finishes, and the system language being read for every text.
- **Solution:** `JobHistoryList` puts its rows in a `LazyVStack` (the log below it already was one). `AppModel.start` reads the free space with `freeSpaceOffMain` after the engine returns and passes it to `finishRun(_:result:destinationFreeBytes:)`; `FillForecastView` uses the same call and drops the value if another job was selected meanwhile. `AppSettings.languageCode` keeps the resolved "System" code and clears it in `language.didSet` and on `NSLocale.currentLocaleDidChangeNotification`.
- **Why the order was kept:** `finishRun` uses the value at once (`warnIfFillingSoon`) and may eject the disk right after, so the query runs before `finishRun`, not after it. The suspension it adds sits next to the existing `await consumer.value`.
- **Guardrail:** the cached code is read only after `language`, because views observe the language through that access; `languageCodeFollowsTheChoice` switches between "System" and the three languages. `freeSpace` became `@Sendable`, so `runsRecordFreeSpaceAndWarnOnceWhenTheDiskFillsSoon` keeps its day counter in an `OSAllocatedUnfairLock`.
- **Evidence (off-screen, debug build):** selection about 5 ms with 5 jobs and about 58 ms with 1,000 (before: 75 and 110 ms); the stall at the end of a run 56 to 73 ms (before: 80 to 100 ms); every run still records its free space.
- **Not checked:** whether macOS posts the locale notification when only the preferred language order changes; if it does not, a system language change shows after the next launch or the next change of the language setting.

## Episode 72: Closing the Last Small Points
- **Context:** on 2026-11-24 the user asked to close three points left open: a load-sensitive test, the remaining short stalls, and the Markdown files in the code graph.
- **Flaky test:** `failuresAndTimeoutsMakeTheEngineUnavailable` asserted a fixed 5 s although it proves "the engine did not wait for the stubborn model's 20 s reply"; under load it took 6.6 s once and 0.6 s alone. The bound is now the stubborn model's own delay (`Stubborn.delay`), which is what the claim needs. A fixed short bound on wall-clock time tests the machine's load, not the code.
- **Selection in a long list:** `sample` showed `JobListView.body` re-running on every selection change (the `List` reads its selection binding inside `body`) and the row closure building each row's whole context menu. Moving the menu into `JobContextMenu` makes the closure create one value per row; its body runs only for rows that are built. 1,000 jobs: 73 ms per selection before, 35 ms after.
- **First reading was wrong:** making the menu read the selection only on click was expected to stop the list from redrawing; the measurement (73 → 50 ms) and a second sample showed `body` still re-ran. The comment written with that claim was corrected. Measure after each change instead of trusting the reasoning.
- **Start and finish stalls:** in a sample of 14 short runs the app's own frames added up to about 25 ms; the busy time was CoreGraphics drawing from the off-screen harness. Nothing was changed; a real window is needed to judge them.
- **Not located:** what else makes a selection cost 22 ms with 5 jobs in the harness (mostly drawing in the samples).
- **Markdown files in the graph (not closed):** `/graphify . --update` re-extracted the 15 changed documents and one screenshot with four subagents (532,502 tokens; every file read to its last line; 647 nodes). `to_json` then refused to overwrite `graph.json` because saved semantic nodes were missing, and the refusal was right: a model names entities differently on each run, so only 165 of the 398 existing nodes of those files kept their ids, and a forced write would have dropped 487 edges between these documents and the rest of the graph; an exact-label match could re-attach 264, leaving 223 lost, 178 of them document-to-code links. Two mistakes in the brief made it worse: the id example for `.agents/…` started with an underscore (the existing ids start with `agents_`), and "every edge endpoint must be a node you emit" kept the subagents from linking documents to code symbols. The graph was left as it was, the manifest stamps of the 16 files were cleared so they are queued again, the extraction stays in the cache with corrected ids, and the cost is in `graphify-out/cost.json`.
- **Guardrail:** do not force a semantic `--update` past the lost-node guard. Document nodes get refreshed by a full `/graphify .` build that the user asks for (the earlier full build cost 808,009 tokens), with a brief that gives the existing id prefix and lets document nodes link to code ids. `graphify update .` keeps the code part current at no cost.

## Episode 73: The Full Graph Build That Kept the Document Nodes
- **Context:** after Episode 72 the user asked for the full `/graphify .` build (2026-11-24).
- **What was different from the failed update:** each subagent got a brief with three additions to the stock prompt: the id prefix of the existing graph (a hidden folder's leading dot is dropped), the list of existing node ids per file with the instruction to reuse them, and a code symbol index to look ids up in, so documents link to the code they name instead of guessing ids. Seven subagents read 62 Markdown files and the screenshot, each to its last line.
- **Evidence:** 861 of the 862 existing document nodes kept their ids (the one dropped, `claude_graph_json_rewrite_rule`, is a rule `CLAUDE.md` no longer has), 111 are new (Episodes 65 to 72, the 2026-11-24 sections); edges between documents and code went from 874 to 1,164; no dangling or missing endpoints. `to_json` was forced once, after that single dropped node was checked. Result: 6,300 nodes, 16,922 edges, 202 communities. Cost: 985,081 tokens (the subagents' totals).
- **Gap closed by hand:** the code index left out `Tests/`, so no document was linked to a test. 161 `references` edges from a document's own node to a test it names in backticks (unique label match) were added afterwards. Put tests in the index next time so the link starts at the section that names the test.
- **Shifted, not checked further:** `cites` edges went from 27 to 1 and `semantically_similar_to` from 74 to 43; the new extraction used `references` and `conceptually_related_to` more. The health check reports 88 self-loops and about 1,050 collapsed parallel edges, all on the code side and present before.
- **Guardrail:** for a semantic rebuild, give the subagents the existing ids and a symbol index, compare kept ids and document-to-code edges with the old graph before writing, and force the write only for drops that were checked one by one.

---

## Episode 74: A Finder Service That Opened Copiator Behind Finder, and an Update Check That Never Verified Anything
- **Context:** 2026-11-28, Copiator 1.2.6 (16), ported from Verificator 1.3.2 (the same change as Arhivar 1.7.1). A Finder service could leave the Copiator window behind Finder, and the update check only opened the release page in the browser, so the Ed25519 and SHA-256 code in `AppUpdate.swift` was never run by the app. `AppUpdateChecker.parse` also accepted any page or download address from the API answer.
- **Root Cause:** (1) Services start the provider in the background while Finder stays frontmost, and macOS 14+ treats `NSApp.activate()` as a request it may decline; `presentMainWindow` called `orderFrontRegardless()` once, too early on a cold launch. (2) The verification primitives existed and were tested, but no code path downloaded a release.
- **Solution & Guardrail:** `FinderServices.requestActivationFromBackground()` re-opens `Bundle.main.bundleURL` through `NSWorkspace.openApplication(at:configuration:)` with `activates = true` (only when the bundle is an `.app`), the existing `activate()` stays as a fallback, and `AppModel.orderMainWindowFront(attempt:)` retries every 120 ms for about 2 s. `AppUpdateChecker.downloadAndVerify(release:)` downloads with `URLSession`, verifies in a staging directory and moves the file to Downloads only when every published verification file passes; `parse(_:repository:)` now restricts addresses to this repository's GitHub releases. `AppModel.downloadAndVerifyAppUpdate` takes the downloader as a parameter so tests need neither the network nor Finder.
- **Verified:** on the installed `/Applications/Copiator.app` 1.2.6, "Back Up with Copiator" invoked through `NSPerformService` with Finder frontmost made Copiator the front app (`lsappinfo front`) on a cold launch and when already running. The update tests pass.
- **Pre-existing failure, not caused by this change:** `DiskAvailabilityAppTests.moveWaitsForEveryRoute` fails at line 106 (`logRoutineSourcesTrashed` missing from a route job's log) on an unmodified export of the 1.2.5 commit as well; it was left untouched and reported to the user.
- **Known limit:** the app downloads the file itself and does not set `LSFileQuarantineEnabled`, so the disk image has no quarantine attribute; the signature check is the only gate. As in Verificator, a release that publishes `SHA256SUMS.txt` but no `.sig` is accepted on the checksum alone; requiring the signature unconditionally is a decision for all sibling apps together.
- **Not verified here:** a real in-app download of a newer release, which needs the next release to exist.


## Episode 75: A Silent Check Whose Result Only Settings Showed
- **Context:** 2026-12-10, Copiator 1.3.1 (19). The user reported from Descarcator that an engine update was found and never announced, and asked that every app with an engine (Arhivar, Copiator, Curatare, Descarcator) handle updates the same way from start to finish.
- **Root Cause:** the launch check ran with `interactive: false` and changed only `updateState` and `appUpdateState`; outside Settings › Advanced nothing read them. Arhivar and Curatare had a band in the main window, Copiator did not.
- **Solution & Guardrail:** `UpdateBanners` in the detail column shows a row for a newer Copiator and a row for a newer rsync, each with its own button and a per-version, session-only "Later". When a behaviour is described as "like the sibling apps", compare what the user sees in each of them, not only the model code.
- **Verified:** model test, render test in every language at three widths (constant height), PNG snapshots read at 900 and 420 points.
- **Not verified here:** the band in the running app with a real newer release (rsync 3.5.2 is the latest upstream today).
- **Pre-existing failure, not caused by this change:** `snapshotsLinkUnchangedFilesAndPrune`, `linkDestSnapshots` and `browseVersionsAndRestore` failed in the full suite and also at HEAD with this change stashed (Episode 66 again: files written by rsync carry `com.apple.provenance`, so `-X` with `--link-dest` copies instead of linking). This time a fresh copy of `Vendor/rsync/rsync` stamped too, and so did the rsync inside `/Applications/Copiator.app` 1.3.0 when started from the same shell, so here the stamp follows the process that starts rsync (the agent session's shell), not the binary; the Episode 66 cure does not apply. `--filter='-x com.apple.provenance'` made all three pass again (tried and reverted: the user deferred that filter in Episode 66; the question was put to the user again). Whether Copiator opened from Finder stamps is still not known.

## Episode 76: The Provenance Filter, Decided After the Stamp Returned
- **Context:** 2026-12-10, Copiator 1.3.2 (20). Episode 66 deferred `--filter='-x com.apple.provenance'` because the stamp had been seen only on this Mac's `Vendor/rsync/rsync`. On 2026-12-10 the three snapshot tests failed again, a fresh copy of the binary stamped too, and the rsync inside `/Applications/Copiator.app` 1.3.0 stamped when started from the agent's shell (Episode 75).
- **Decision:** the question was put to the user again and the user chose the filter. `RsyncCommand.baseFlags` returns `-rltDh8X` followed by `RsyncCommand.provenanceFilter` whenever extended attributes are sent; without `X` (attributes off, openrsync) the rule is not sent.
- **Evidence:** outside the tests, with `-X` alone the second snapshot's unchanged file had its own inode and a repeated run itemized `.f........x` for every file; with the rule both snapshots shared one inode, a repeated run itemized nothing, and a `user.test` attribute was still copied.
- **Verified:** full suite, 392 and 161 tests, including the three snapshot tests that failed without the rule.
- **Not known:** whether Copiator opened from Finder was affected before this change (it depends on whether macOS tracks the app's process), so whether users' existing snapshots took full space.
- **Guardrail:** the `x` filter modifier applies to attribute names only; never use it to exclude files, and keep the rule next to `X` so the two are dropped together.

## Episode 77: An Empty Array Stopped the rsync Build and the Script Still Exited 0
- **Context:** 2026-12-28, Copiator 1.3.3 (21). The first real rsync release after 1.3.0 (3.5.3) could not be installed from the app: "Derlenen rsync bulunamadı".
- **Cause:** commit `c4e2f9f` (arm64 only) called `build_arch arm64` without host flags, so `host_flags` was empty; `/bin/bash` 3.2 with `set -u` treats `${array[*]}` of an empty array as unbound. In bash 3.2 that error enters the EXIT trap with status 0, so the script exited 0 and `update-rsync.sh` reported the missing file instead of a failed build.
- **Solution & Guardrail:** the unused parameter was removed and `cleanup` turns an exit before the last line (`COMPLETED=1`) into status 1. `rsyncBuildScriptReachesConfigureAndReportsFailures` runs the script offline with a stub source package. Run changed scripts with `/bin/bash`, and after changing `build-rsync.sh` run a real build into a temporary `--dest`.
