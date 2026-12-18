# Test on a Mac with Skydive

This walkthrough uses the actual speech detector and normal quit path. It does not install a login job. **Use an expendable Skydive session.** When Keep Open is off, a quiet interval can close Skydive during a task. Only proceed on a computer where local builds and microphone use are allowed.

## 1. Check the environment

Unzip the candidate into a writable local folder. From that folder in Terminal, check the OS, Swift toolchain and SDK. The reference build uses Apple silicon, macOS 27.2.1, Swift 6.4.2 and the macOS 27 SDK.

```sh
sw_vers -productVersion
swiftc --version
xcrun --show-sdk-version
make check
```

The installer test deliberately prints a setup failure. Look for the subsequent rollback PASS. The disposable app test sends a normal quit to its own child. The suite should exit with status 0.

## 2. Try the candidate

Quit other copies of **Idle Review** first. Open Skydive, then run these commands.

```sh
make probe
make try
```

Expect one instance and `supported target: true`. If it says false, check the app path in the [README](README.md#what-happens-at-the-deadline). The menu bar should show **IR Held**. Check for **Local build • No login job** in its menu. The local build uses `build/Trial/` for its settings and current status. Every time you launch this build with `make try`, Keep Open starts checked.

Choose **Enable Microphone…** if shown. Authorize only if you want the live test. Choose **Set Silence Interval…** and enter 30 seconds. Close the menu after each action. An open menu defers quit. To follow the current status in another Terminal window, run this from the same project folder and stop it with Control-C.

```sh
while true; do date; cat build/Trial/status; sleep 2; done
```

## 3. Observe the behavior

| Check | What to do | Expected result |
| --- | --- | --- |
| Hold | Stay quiet for 35 seconds with Keep Open checked. | Skydive stays open and Idle Review leaves the mic off. |
| Speech | Uncheck Keep Open. Speak a full sentence when the counter is near 27 seconds. | The counter resets. No quit at the original deadline. |
| First exit | Stay quiet while typing in another app. | After a full quiet interval plus analysis time, the status shows requestSent and observedExit for the same PID. |
| Restart | Open Skydive again without relaunching Idle Review. Stay quiet. | A different Skydive PID appears under the same monitor PID, followed by its own request and exit. |

If an app disappears without a matching request and exit, count the result as inconclusive. Note any permission failures, missed speech or unrelated sound that reset the timer. Do not share recordings, usernames or private session data in bug reports.

## 4. Finish

Check **Keep Open**, then choose **Quit Idle Review**. No login item was added. You can delete the extracted directory. macOS manages microphone permission separately in System Settings → Privacy & Security → Microphone. Only use `make install` if you want an ongoing login job.
