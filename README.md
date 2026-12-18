# Idle Review

A macOS menu bar helper that quits Skydive after a configurable stretch of silence. Speech detection runs on your Mac. Typing and mouse movement leave the timer running.

**Before you enable it** — Idle Review cannot tell whether Skydive is still working. When **Keep Open** is unchecked, silence can end a task, interrupt an approval or close a session while you're typing. Check **Keep Open** before starting work you want to protect.

## Quick start

Tested on Apple silicon with macOS 27.2.1 and Swift 6.4.2. Requires a macOS 27 SDK with the read-only AVAudioEngine tap API, Xcode command line tools and the ChatGPT desktop app with Skydive. No third-party packages or API key.

Run these commands from the repository root as your normal login user.

```sh
make test
make probe
make stage
```

The probe reports running instances by bundle identifier. Start Skydive first if you want to check discovery. Staging writes a preview to a temporary directory under `build/`. These commands do not register a login job, start microphone capture or quit Skydive.

Review [install.sh](install.sh) before running the installer.

```sh
make install
```

1. Look for **IR** in the menu bar. New installs start with **Keep Open** checked and the interval set to **60 seconds**.
2. Choose **Enable Microphone…** and respond to the macOS prompt. If previously denied, check System Settings → Privacy & Security → Microphone.
3. Choose **Set Silence Interval…** to enter any positive whole number of seconds.
4. When it is safe for Skydive to quit, uncheck **Keep Open**. The menu bar shows elapsed seconds and the limit. Check it again to stop detection and prevent automatic quit. Both settings survive restarts.

## What happens at the deadline

The watcher polls running apps once a second. It requires exactly one fully launched `com.openai.sky.dive` at `~/.codex/skydive/Skydive.app`. It rechecks the process ID, launch time, bundle and executable paths, microphone permission and settings before asking that instance to [quit normally](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate%28%29). A different install path or ambiguous identity prevents dispatch.

The request closes the whole Skydive process. It does not target ChatGPT or other agent processes. Work that depends on Skydive can still be interrupted. There is no force quit or repeated quit loop. The helper stays resident for the next launch and starts a fresh timer for a new process. Sessions sharing a process can share its timer.

Use this command to check the latest result.

```sh
cat "$HOME/Library/Application Support/IdleReview/status"
```

Look for `requestSent` and `observedExit` with the same PID. Each includes a Unix timestamp. A request alone does not prove the app exited.

## Privacy and limitations

- Apple's on-device [Sound Analysis](https://developer.apple.com/documentation/soundanalysis) classifier processes transient microphone buffers. The helper saves and transmits no audio, produces no transcript and uses no Accessibility, Screen Recording or Input Monitoring permissions.
- While enabled, the default microphone can remain active whenever Skydive is running, even if Skydive is hidden or muted. The local status file includes process IDs, current detector state and the latest quit result. It is overwritten in place.
- One-second analysis windows overlap by half. Speech or whispering confidence of at least 0.20 resets the timer. This heuristic can miss soft speech or count another person or media playback. It cannot identify the speaker.
- Invalid, missing or stale audio and long scheduling gaps restart the timer. Timing is approximate. The helper cannot infer work completion from silence. It is independent of Skydive custom instructions.

## Installation and removal

The installer builds and ad hoc signs `~/Applications/IdleReview.app`. A per-user LaunchAgent at `~/Library/LaunchAgents/local.skydive.idlereview.plist` opens it now and at GUI login. The watcher never launches Skydive. If you quit the watcher, reopen the installed app or log in again. Rebuilding may require renewed microphone consent.

For removal or an upgrade, choose **Quit Idle Review** in its menu, then unload its job.

```sh
launchctl bootout "gui/$(id -u)/local.skydive.idlereview"
```

Move the app, its LaunchAgent plist and `~/Library/Application Support/IdleReview` to Trash or a backup location. The installer refuses to overwrite any of them. For an upgrade, run `make install` again and reselect your preferences.

## Verification

- `make test` checks synthetic audio, simulated time, activity resets, adjustable intervals, Keep Open and target identity.
- `make test-quit` starts a disposable windowless app in a logged-in Mac desktop session. It verifies blocked cases, then sends one real normal quit to that child alone and checks its termination callback and exit code. No microphone input is used.
- The core watcher was observed requesting and confirming two Skydive exits, including a manual restart, at a 30-second setting on one Mac. The portable installer was tested with `make stage`. Other systems, login environments and future Skydive builds may differ.

Independent community project. No affiliation with OpenAI.

## License

Released under the [MIT License](LICENSE).
