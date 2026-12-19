# Close Skydive When Idle

Idle Review is a macOS menu bar app that asks Skydive to quit after a stretch of silence. You choose how long to wait.

> [!TIP]
> **Where’s the timer?** Look for **IR** near the clock at the top right of your Mac’s screen. The label stays **IR**. While Idle Review is listening, **hover over IR** to see the seconds left, or **click IR** to see the countdown ring.
>
> To watch all the way to zero, choose **IR → Idle Review Settings…** and leave that window open. Keeping the drop-down menu open delays the quit. If IR is hidden, run `make settings` from the project folder with the installed helper running.

[Try without installing](TESTING.md) · [Review permissions and behavior](SECURITY.md) · [Agent workflow](#agent-workflow) · [Status contract](STATUS.md) · [Install](#quick-start)

## Why I built it

We didn't get into AI to click stop buttons.

It’s easy to ask Skydive a question, get an answer, and go back to typing without remembering to quit. I want to spend my usage allowance talking to Skydive and getting work done. I don’t want to spend it because I forgot to close the app.

On Mac, clicking **X** minimizes Skydive. It can keep listening in the background. [OpenAI’s guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) explains that on Pro and Business Premium, that listening time counts against the allowance shared with ChatGPT Work and Codex, even during silence.

That’s why the timer follows speech. I can spend the next hour typing or moving the mouse and still be done with Skydive.

## What it does

Once enabled, Idle Review watches for Skydive each time it opens. The default silence interval is **30 seconds**. Change it in the **IR** menu or run `make interval INTERVAL=30` with your preferred number of seconds. When the timer runs out, Idle Review asks only Skydive to quit, checks whether it exited, and waits for the next launch. ChatGPT and separate agents receive no quit request.

**Choose IR → Stop Monitoring when Skydive still has work to do.** Silence can also mean you’re waiting for Skydive to finish. Idle Review can’t tell the difference. With monitoring on, it can interrupt a running task or a pending approval.

## How it works

1. **Watch for Skydive.** A login job starts Idle Review. The helper checks once a second for a matching Skydive process.
2. **Listen locally.** With your permission, Apple’s on-device sound classifier checks the microphone for speech and whispers. Idle Review never saves or sends audio.
3. **Count quiet seconds.** Hover over **IR** for the countdown. Speech resets the clock. Typing and mouse movement leave it running, even inside Skydive. Choose **Restart Countdown** for another full interval.
4. **Request a normal quit.** At the deadline, the helper checks the target again. If the process changed, the audio became unreliable, or you stopped monitoring, it holds off. It never force-quits an app.

For example, speaking again after 25 seconds resets the default countdown. Once you finish speaking, you get another 30 seconds before Idle Review asks Skydive to quit.

## How well does it work?

An earlier build completed two live runs on one Mac with the interval set to 30 seconds. Idle Review requested a normal quit and observed Skydive exit one second later each time. For the second run, we reopened Skydive and stayed silent. The same watcher picked it up automatically, and Skydive exited about 34 seconds after launch.

Those runs verified the quit and restart behavior. We haven’t measured how much usage or battery power it saves. The classifier can miss quiet speech or pick up a voice from a video, so the timing can vary.

## Agent workflow

1. **Audit first.** Read [permissions](SECURITY.md), [build targets](Makefile), [installation](install.sh) and [controls](control.sh), then trace [audio](Sources/Microphone.swift) → [timer](Sources/Idle.swift) → [identity](Sources/Identity.swift) → [quit checks](Sources/Quit.swift) → [dispatch](Sources/main.swift).
2. **With the user's approval**, use an expendable Skydive session. Run `make probe` → `make try` → quit the preview helper → `make install` → `make verify`. Leave microphone consent to the user. [Preview instructions](TESTING.md) cover the stopped-by-default trial.
3. **Demand evidence.** Watch the [status line](STATUS.md) for a new `requestSent` and `observedExit` from the same helper, both naming the Skydive PID you tracked. A countdown or a successful probe alone leaves the exit unverified.

## Quick start

The build targets **macOS 26 or later**. Use the Xcode Command Line Tools with a macOS 26 or newer SDK, Swift 6 and the ChatGPT desktop app with Skydive. No third-party packages or API key.

On macOS 26 the helper uses the standard AVAudioEngine tap. Builds made with a macOS 27 or newer SDK use the read-only tap when running on macOS 27 or later. Both paths use the same local speech classifier and quit checks. Both buffer paths passed synthetic tests on Apple silicon with macOS 27.2.1. A live macOS 26 check is pending.

Fresh installs start monitoring with a **30-second** interval. **A quiet Skydive session can close automatically during setup.** Monitoring starts enabled so the first session gets the same protection against forgotten background listening as every later session, without another switch to remember. Finish any work first. To preview with monitoring stopped, follow [the local walkthrough](TESTING.md).

From the repository root, run the [installer](install.sh) as your normal login user.

```sh
make install
```

For an existing installation with its login job still registered, run **`make update INTERVAL=30`** instead. It backs up the helper and settings, restarts Idle Review and preserves your monitoring preference. Plain `make update` migrates 60 seconds to 30 once for builds 1–5. Those builds cannot distinguish an intentional 60 from the original default. Use `make update INTERVAL=60` to keep it. Other intervals are preserved.

Setup prints the current step and total elapsed time every second during waits. Keep the Mac unlocked. When monitoring is enabled, Idle Review requests microphone access automatically if macOS has no decision yet. Choose **Allow** to proceed. The helper retries once after 15 seconds if access is still undecided. It cannot tell whether the prompt is visible or force macOS to show another one.

With permission, setup briefly checks for a fresh local audio classification even if Skydive is closed. Audio stays in memory on this Mac. Setup checks the login job, helper process, active interval and IR button visibility reported by AppKit. AppKit can report window position and occlusion, but cannot prove you can see or click the button. Open IR once, close it and run `make status` for confirmation that the menu opened.

Setup also drives 30 simulated quiet seconds against a disposable app and checks its real exit. When Skydive is already being monitored, setup watches for a normal quit request and observed exit for that same PID. It waits up to the interval plus 20 seconds, capped at two minutes. Speech resets the countdown and an open IR menu defers quitting. If Skydive is absent, setup reports standby with the microphone off. **A live quit remains unverified in standby.** Run `make verify` and open an expendable session to observe a real countdown and exit. The observer never sends a quit request itself.

### Reading the setup report

Installation, menu visibility, monitoring and live exit are separate results. A missing IR button triggers a warning and opens a settings window during setup. You can also run **`make settings`** while Idle Review is running. The window shows the countdown and lets you start or stop monitoring and change the interval. The countdown continues while the window is open.

If the observation period ends without matching exit evidence, setup reports an unverified exit. Use `make verify` to keep watching. Control-C stops the observer only. A matching request and exit for the same Skydive process is the evidence to look for.

For a demo, run `make verify` directly in Terminal with at least 62 columns and 18 rows. The ASCII parachute follows the live countdown, climbs on a speech reset and shows **LANDED!** only after the helper has requested a quit and observed the matching process exit. Smaller terminals and redirected output use plain progress lines. Set `NO_COLOR=1` for monochrome.

- **Access denied** — To change your decision, open System Settings → Privacy & Security → Microphone and enable Idle Review. A managed restriction may require your administrator. Setup never resets permissions.
- **Monitoring stopped** — The replacement app keeps the saved stop setting. Setup skips microphone access. Choose **Start Monitoring** in settings only when you want to resume.
- **Waiting for first audio classification** — Speech detection is starting. The countdown begins only after a valid sample. Losing reliable audio during the countdown resets the timer.
- **No usable classification** — Check the default input device and its input level. Setup allows about 10 seconds for usable input.
- **No prompt or readiness timeout** — Check `make status` and System Settings → Privacy & Security → Microphone. Setup waits roughly 20 seconds for launch and up to two minutes overall for readiness after starting the app. It leaves the installed files and login job in place. A later permission grant can still enable monitoring. Run `make update` to repeat setup with your saved preferences.

## Control Idle Review

| Action | Effect |
| --- | --- |
| **Hover over IR** | Check the time left. For example, `IR 12s • Listening locally • seconds left` means 12 seconds remain. |
| **IR → Idle Review Settings…** | Watch the live timer. **Speech detected • timer reset** means the full interval has restarted. |
| **IR → Stop Monitoring** | Releases the microphone, clears the countdown and stops checking for Skydive. **IR** stays available. |
| **IR → Start Monitoring** | Resumes with a fresh countdown once Skydive and the microphone are ready. The setting survives login. |
| **IR → Set Silence Interval…** | Saves any positive whole number of seconds. |
| **IR → Quit Idle Review** or `make stop` | Quits the helper itself until you reopen it or log in again. Leaves Skydive running. |
| `make start` | Reopens the installed helper with its saved settings. |
| `make settings` | Opens a separate settings window without needing IR. The helper must be running. |
| `make status` | Checks the installed process and shows its latest report, even if the menu bar is crowded. |
| `make interval INTERVAL=30` | Saves the interval without the menu and waits for the helper to report it. |
| `make verify` | Watches the current or next session until a matching quit and exit. Control-C stops observation. |

The menu bar label stays compact at **IR**. If it is missing, reveal the menu bar and free space near the clock. Use the Terminal commands above even if IR is hidden. To test speech separately, stop monitoring and choose **Check Microphone (10s)**. Speak a sentence, then reopen the menu for the result. This optional check can use the mic with Skydive closed and never requests a quit.

## What happens at the deadline

The helper checks the running app's Developer ID signature against the OpenAI team and the Skydive identifier on discovery and again before dispatch. If the signature changes or verification fails, automatic quit is blocked. Use `make probe` to inspect compatibility without enabling the microphone.

The watcher polls running apps once a second. It requires exactly one fully launched `com.openai.sky.dive` at `~/.codex/skydive/Skydive.app`. It rechecks the process ID, launch time, bundle and executable paths, microphone permission and settings before asking that instance to [quit normally](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate%28%29). A different install path or ambiguous identity prevents dispatch.

The quit request applies to the whole Skydive process. Skydive can refuse it. The helper does not target ChatGPT or other agent processes. Work that depends on Skydive can still be interrupted. There is no force quit or repeated quit loop. The helper stays resident for the next launch and starts a fresh timer for a new process. Sessions sharing a process can share its timer.

### Probe from a real Mac

Recorded on macOS 27.2.1 on December 18, 2026, with Skydive running and the helper already built. The [signature check](Sources/Identity.swift) requires OpenAI team `2DC432GLL2`.

```console
$ make probe
build/IdleReview.app/Contents/MacOS/IdleReview --probe
Audio path: read-only tap (macOS 27+)
Installed Skydive signature: verified
Skydive instances: 1 supported target: true
$ codesign -dv --verbose=4 "$HOME/.codex/skydive/Skydive.app" 2>&1 | grep -E '^(Identifier|TeamIdentifier)='
Identifier=com.openai.sky.dive
TeamIdentifier=2DC432GLL2
```

The probe matched the installed bundle and one running process on that Mac. The audio line identifies the code path. The probe neither opens the microphone nor requests a quit. Run it locally to check your copy.

### Check the latest result

```sh
cat "$HOME/Library/Application Support/IdleReview/status"
```

Look for `requestSent` and `observedExit` with the same PID. Each includes a Unix timestamp. See the [status-line contract](STATUS.md) for parsing, readiness values and stale results.

## Privacy and limitations

- Apple's on-device [Sound Analysis](https://developer.apple.com/documentation/soundanalysis) classifier processes transient microphone buffers. The helper saves and transmits no audio, produces no transcript and uses no Accessibility, Screen Recording or Input Monitoring permissions.
- While enabled, the default microphone can remain active whenever Skydive is running, even if Skydive is hidden or muted. The local status file includes process IDs, current detector state and the latest quit result. It is overwritten in place.
- One-second analysis windows overlap by half. Speech or whispering confidence of at least 0.20 resets the timer. This heuristic can miss soft speech or count another person or media playback. It cannot identify the speaker.
- The helper waits for classification to cover at least half a second beyond the deadline and checks for newly detected speech immediately before requesting quit. Expect a short delay. Speech beginning during dispatch can still arrive too late.
- Invalid, missing or stale audio and long scheduling gaps restart the timer. Timing is approximate. The helper cannot infer work completion from silence. It is independent of Skydive custom instructions.

## Installation and removal

The installer builds and ad hoc signs `~/Applications/IdleReview.app`. A per-user LaunchAgent at `~/Library/LaunchAgents/local.skydive.idlereview.plist` opens it now and at GUI login. The watcher never launches Skydive. If you quit the watcher, reopen the installed app or log in again. Rebuilding may require renewed microphone consent.

For upgrades, use `make update`. The previous bundle is retained at the path printed during the update. For removal, choose **Quit Idle Review** in its menu, then unload its job.

```sh
launchctl bootout "gui/$(id -u)/local.skydive.idlereview"
```

Move the app, its LaunchAgent plist and `~/Library/Application Support/IdleReview` to Trash or a backup location. Remove any saved update backups you no longer need. Fresh installation refuses to overwrite existing destinations.

## Verification

Run `make check` to build with Swift 6 strict concurrency and warnings as errors, run the tests below and check installer rollback. It launches only a disposable fixture as a GUI app. No live microphone is used.

- `make test` checks synthetic audio, simulated time, activity resets, adjustable intervals, stopped monitoring and target identity.
- `make test-identity` verifies rejection of an unrelated process, an invalid PID and an ad hoc signed app.
- `make test-menu` renders the four menu states to `build/menu.png` without accessing the microphone.
- `make test-speech` uses macOS speech synthesis to create a short fixture under `build/`, runs the real classifier and deletes the fixture.
- `make check-compat` checks the app's macOS 26 deployment target and builds the fallback without macOS 27 tap references.
- `make test-install` deliberately fails a staged install, checks cleanup and verifies safe settings on a second staged install.
- `make test-quit` starts a disposable windowless app in a logged-in Mac desktop session. It verifies blocked cases, then sends one real normal quit to that child alone and checks its termination callback and exit code. No microphone input is used.
- `make stage` checks the installer in a temporary home directory. Login environments and future Skydive builds may differ.

Independent community project. No affiliation with OpenAI.

## License

Released under the [MIT License](LICENSE).
