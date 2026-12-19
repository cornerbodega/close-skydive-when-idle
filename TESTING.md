# Test on a Mac with Skydive

This walkthrough uses the actual speech detector and normal quit path. It does not install a login job. **Use an expendable Skydive session.** When monitoring is on, a quiet interval can close Skydive during a task. Only proceed on a computer where local builds and microphone use are allowed.

## 1. Check the environment

Unzip the candidate into a writable local folder. From that folder in Terminal, check the OS, Swift toolchain and SDK. Look for macOS 26 or newer, Swift 6 and a macOS SDK of 26 or newer. A Mac running 26 can build the standard audio tap with its own tools.

```sh
sw_vers -productVersion
swiftc --version
xcrun --show-sdk-version
make check
```

The installer test deliberately prints a setup failure. Look for the subsequent rollback PASS. The disposable app test sends a normal quit to its own child. The suite should exit with status 0. On macOS 26 expect a synthetic speech result for the standard PCM path and `minos 26.0`. With both macOS 27 and its SDK, expect a second speech result for the read-only path.

## 2. Try the candidate

Quit other copies of **Idle Review** first. Open Skydive, then run these commands.

```sh
make probe
make try
```

Expect one instance and `supported target: true`. If it says false, check the app path in the [README](README.md#what-happens-at-the-deadline). The menu bar should show **IR**. Check for **Monitoring stopped** and **Local build • No login job** in its menu. The local build uses `build/Trial/` for its settings and current status. Every time you launch this build with `make try`, monitoring starts stopped.

Choose **Enable Microphone…** if shown. Authorize only if you want the live test. Choose **Set Silence Interval…** and enter 30 seconds. Close the menu after each action. An open menu defers quit. To follow the current status in another Terminal window, run this from the same project folder and stop it with Control-C.

```sh
while true; do date; cat build/Trial/status; sleep 2; done
```

## 3. Observe the behavior

**Watch the timer near the clock.** Once you start monitoring, hover over **IR** in the macOS menu bar for the seconds left. Click **IR** to see the countdown ring. For the exit test, choose **IR → Idle Review Settings…** so you can watch the timer without holding the menu open. The window can stay open through the quit.

| Check | What to do | Expected result |
| --- | --- | --- |
| Stop Monitoring | Stay quiet for 35 seconds with monitoring stopped. | Skydive stays open and Idle Review leaves the mic off. |
| Microphone | With monitoring stopped, choose **Check Microphone (10s)**, speak, then reopen the menu. | The check reports speech and stops. Skydive stays open. |
| Restart Countdown | Choose **Start Monitoring**. Choose **Restart Countdown** partway through the interval. | The clock returns to the full interval. |
| Speech | Speak a full sentence with about 3 seconds left. | **Speech detected • timer reset** appears and the timer returns to 30 seconds. Skydive stays open past the original deadline. |
| First exit | Stay quiet while typing in another app. | After a full quiet interval plus analysis time, the status shows requestSent and observedExit for the same PID. |
| Restart | Open Skydive again without relaunching Idle Review. Stay quiet. | A different Skydive PID appears under the same monitor PID, followed by its own request and exit. |

If an app disappears without a matching request and exit, count the result as inconclusive. Note any permission failures, missed speech or unrelated sound that reset the timer. Do not share recordings, usernames or private session data in bug reports.

## 4. Finish

Choose **Stop Monitoring**, then choose **Quit Idle Review**. No login item was added. You can delete the extracted directory. macOS manages microphone permission separately in System Settings → Privacy & Security → Microphone. Only use `make install` if you want an ongoing login job.
