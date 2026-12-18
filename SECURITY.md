# Security and privacy review

Idle Review is an unsandboxed local macOS app. Review the source before running it. A local ad hoc signature allows macOS to identify the build. It provides no third-party publisher verification or notarization.

## What the app can do

| Capability | Implementation and limits |
| --- | --- |
| Read the default microphone | [Microphone.swift](Sources/Microphone.swift) uses AVAudioEngine and Apple Sound Analysis in memory. No transcription, network client, telemetry or audio file writer. Skydive’s own mute control does not mute this separate input. |
| Detect speech | [Idle.swift](Sources/Idle.swift) checks continuity and classifier timestamps. Missing input, stale data and scheduling gaps invalidate the timer. It cannot tell who spoke. |
| Discover apps and request quit | [Identity.swift](Sources/Identity.swift) checks the running process against the Apple Developer ID requirement for OpenAI’s Skydive. [main.swift](Sources/main.swift) and [Quit.swift](Sources/Quit.swift) also verify bundle and executable paths, PID and launch date. A failed check blocks dispatch. |
| Decide when to quit | Stop Monitoring blocks dispatch. The app cannot observe Skydive work state and passes unknown, which permits a normal quit. A simulated busy veto is covered in tests. The helper does not press Stop, synthesize input, invoke a shell to quit apps or send process-group signals. |
| Store local state | Settings include an integer interval and the saved monitoring preference (`keepOpen=true` means stopped). Fresh installations enable monitoring. The latest status can reveal speech activity, PIDs and request or exit times. It is a single overwritten file. No speech content is stored. |
| Start at login | [install.sh](install.sh) installs a per-user LaunchAgent. No sudo, daemon, login credentials, remote downloads or changes to macOS security settings. |

With monitoring enabled, the installed app requests permission automatically while macOS reports an undecided state. It can retry once per launch after 15 seconds. Denied and restricted states block requests. During installation or update, a temporary setup-id links the installer to a fresh report. The helper briefly checks for usable local audio even without Skydive running. The check has no quit target. Normal monitoring can begin immediately afterward. The local preview uses the IR menu for permission.

No Accessibility, Screen Recording, Input Monitoring or Full Disk Access is needed. Stop Monitoring releases the microphone and clears the timer. The optional **Check Microphone** action briefly opens the mic while monitoring is stopped, including without Skydive running. It has no quit target. Stop it from the menu or quit Idle Review.

## Files and lifecycle

- A source build writes to `build/`. The optional speech test generates an artificial voice file with the macOS say utility and deletes it on exit. The live app never writes audio.
- `make try` launches the built app locally. Its state is in `build/Trial/`. No agent is registered. The same automatic quit logic is used.
- `make install` creates `~/Applications/IdleReview.app`, `~/Library/Application Support/IdleReview/` and `~/Library/LaunchAgents/local.skydive.idlereview.plist`. The app support folder holds settings.json and status. The job calls /usr/bin/open at login. The installer refuses existing destinations and attempts to remove newly created items if setup fails before registration. If launch verification fails after registration, it reports failure and leaves the installation in place. `make stop` targets only the installed helper by its bundle ID and paths.
- `make update` requires the existing login job, settings and expected app paths. It requests a normal quit of Idle Review, retains the old bundle and settings under `~/Applications/.IdleReview-update.*/`, and opens the replacement. It preserves the login job and monitoring preference. The interval changes when explicitly requested or when upgrading a 60-second configuration from builds 1–5 to the 30-second default. A readiness failure after replacement leaves the new app installed.
- Installation and update check the quit path against a disposable child app. Normal monitoring can quit Skydive during setup. The installer and `make verify` observe local status, including countdown and PID-matched exit events. Menu visibility uses the helper’s own AppKit window and screen geometry without capturing the display.
- [Removal instructions](README.md#installation-and-removal) cover the app, login job and state. Revoke microphone access separately in System Settings if desired.

## Review without live access

Inspect the [Makefile](Makefile) first. Run `make check` on a compatible Mac for synthetic audio, simulated targeting, a disposable child process quit and a staged installer failure. This does not establish that your Mac will detect every spoken word. [Live checks](TESTING.md) require an explicit microphone grant and can close a real Skydive session.

For safety reports, include the release or commit, macOS and Swift versions, expected behavior and a minimal reproduction. Redact personal filesystem paths, identifiers and sensitive task details. Avoid posting sensitive reports on a public issue tracker.
