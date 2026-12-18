# Close Skydive When Idle

Idle Review is a macOS menu bar app that asks Skydive to quit after a stretch of silence. You choose how long to wait.

[Try without installing](TESTING.md) · [Review permissions and behavior](SECURITY.md) · [Install](#quick-start)

## Why I built it

We didn't get into AI to click stop buttons.

It’s easy to ask Skydive a question, get an answer, and go back to typing without remembering to quit. I want to spend my usage allowance talking to Skydive and getting work done. I don’t want to spend it because I forgot to close the app.

On Mac, clicking **X** minimizes Skydive. It can keep listening in the background. [OpenAI’s guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) explains that on Pro and Business Premium, that listening time counts against the allowance shared with ChatGPT Work and Codex, even during silence.

That’s why the timer follows speech. I can spend the next hour typing or moving the mouse and still be done with Skydive.

## What it does

Once enabled, Idle Review watches for Skydive each time it opens. The default silence interval is **60 seconds**. You can change it in the **IR** menu. When the timer runs out, Idle Review asks only Skydive to quit, checks whether it exited, and waits for the next launch. ChatGPT and separate agents receive no quit request.

**Choose IR → Stop Monitoring when Skydive still has work to do.** Silence can also mean you’re waiting for Skydive to finish. Idle Review can’t tell the difference. With monitoring on, it can interrupt a running task or a pending approval.

## How it works

1. **Watch for Skydive.** A login job starts Idle Review. The helper checks once a second for a matching Skydive process.
2. **Listen locally.** With your permission, Apple’s on-device sound classifier checks the microphone for speech and whispers. Idle Review never saves or sends audio.
3. **Count quiet seconds.** The menu bar counts down to quit. Speech resets the clock. Typing and mouse movement leave it running, even inside Skydive. Choose **Restart Countdown** for another full interval.
4. **Request a normal quit.** At the deadline, the helper checks the target again. If the process changed, the audio became unreliable, or you stopped monitoring, it holds off. It never force-quits an app.

For example, with a 60-second interval, speaking again after 45 seconds resets the clock. Once you finish speaking, you get another full minute before Idle Review asks Skydive to quit.

## How well does it work?

An earlier build completed two live runs on one Mac with the interval set to 30 seconds. Idle Review requested a normal quit and observed Skydive exit one second later each time. For the second run, we reopened Skydive and stayed silent. The same watcher picked it up automatically, and Skydive exited about 34 seconds after launch.

Those runs verified the quit and restart behavior. We haven’t measured how much usage or battery power it saves. The classifier can miss quiet speech or pick up a voice from a video, so the timing can vary.

## Quick start

The build targets **macOS 26 or later**. Use the Xcode Command Line Tools with a macOS 26 or newer SDK, Swift 6 and the ChatGPT desktop app with Skydive. No third-party packages or API key.

On macOS 26 the helper uses the standard AVAudioEngine tap. Builds made with a macOS 27 or newer SDK use the read-only tap when running on macOS 27 or later. Both paths use the same local speech classifier and quit checks. Both buffer paths passed synthetic tests on Apple silicon with macOS 27.2.1. A live macOS 26 check is pending.

Fresh installs start monitoring with a **60-second** interval. If microphone access was already granted, a quiet Skydive session can close automatically. Finish any work first and quit any running copy of Idle Review. To preview with monitoring stopped, follow [the local walkthrough](TESTING.md).

From the repository root, run the [installer](install.sh) as your normal login user.

```sh
make install
```

For an existing installation with its login job still registered, run `make update` instead. This builds and stages the app, asks only Idle Review to quit, backs up its bundle, and opens the replacement with your saved settings. Finish any Skydive work first. Monitoring can resume automatically.

Setup prints the current step and total elapsed time every second during waits. Keep the Mac unlocked. When monitoring is enabled, Idle Review requests microphone access automatically if macOS has no decision yet. Choose **Allow** to proceed. The helper retries once after 15 seconds if access is still undecided. It cannot tell whether the prompt is visible or force macOS to show another one.

With permission, setup briefly uses the microphone even if Skydive is closed. It waits for a fresh result from the on-device classifier. Audio stays in memory on this Mac. You do not need to speak. **Setup complete** requires a matching report from the installed process for this run, a registered login job and either standby after that check or a working countdown for a verified Skydive instance. Standby means the helper is waiting with the microphone off. It does not prove that a future Skydive build will be recognized or quit.

### If setup stops short

- **Access denied** — To change your decision, open System Settings → Privacy & Security → Microphone and enable Idle Review. A managed restriction may require your administrator. Setup never resets permissions.
- **Monitoring stopped** — The replacement app keeps the saved stop setting. Setup skips microphone access and returns a nonzero status. Choose **IR → Start Monitoring** only when you want to resume.
- **No usable classification** — Check the default input device and its input level. Setup allows about 10 seconds for usable input.
- **No prompt or readiness timeout** — Check `make status` and System Settings → Privacy & Security → Microphone. Setup waits roughly 20 seconds for launch and up to two minutes overall for readiness after starting the app. It leaves the installed files and login job in place. A later permission grant can still enable monitoring. Run `make update` to repeat setup with your saved preferences.

## Control Idle Review

| Action | Effect |
| --- | --- |
| **IR → Stop Monitoring** | Releases the microphone, clears the countdown and stops checking for Skydive. **IR Off** stays available. |
| **IR → Start Monitoring** | Resumes with a fresh countdown once Skydive and the microphone are ready. The setting survives login. |
| **IR → Set Silence Interval…** | Saves any positive whole number of seconds. |
| **IR → Quit Idle Review** or `make stop` | Quits the helper itself until you reopen it or log in again. Leaves Skydive running. |
| `make start` | Reopens the installed helper with its saved settings. |
| `make status` | Checks the installed process and shows its latest report, even if the menu bar is crowded. |

**IR –** can mean the helper is waiting for Skydive. **IR ?** indicates a problem or missing permission. Open the menu for details. A countdown means speech detection is running. To test speech separately, stop monitoring and choose **Check Microphone (10s)**. Speak a sentence, then reopen the menu for the result. This optional check can use the mic with Skydive closed and never requests a quit.

## What happens at the deadline

The helper checks the running app's Developer ID signature against the OpenAI team and the Skydive identifier on discovery and again before dispatch. If the signature changes or verification fails, automatic quit is blocked. Use `make probe` to inspect compatibility without enabling the microphone.

The watcher polls running apps once a second. It requires exactly one fully launched `com.openai.sky.dive` at `~/.codex/skydive/Skydive.app`. It rechecks the process ID, launch time, bundle and executable paths, microphone permission and settings before asking that instance to [quit normally](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate%28%29). A different install path or ambiguous identity prevents dispatch.

The quit request applies to the whole Skydive process. Skydive can refuse it. The helper does not target ChatGPT or other agent processes. Work that depends on Skydive can still be interrupted. There is no force quit or repeated quit loop. The helper stays resident for the next launch and starts a fresh timer for a new process. Sessions sharing a process can share its timer.

Use this command to check the latest result.

```sh
cat "$HOME/Library/Application Support/IdleReview/status"
```

Look for `requestSent` and `observedExit` with the same PID. Each includes a Unix timestamp. A request alone does not prove the app exited.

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
