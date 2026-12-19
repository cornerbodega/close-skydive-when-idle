# Status-line contract

Read `~/Library/Application Support/IdleReview/status` for the installed helper or `build/Trial/status` for `make try`. [Idle Review](Sources/main.swift) atomically replaces one UTF-8 line ending in LF when its contents change. Reopen the file on each poll. It survives quit and can be stale. [control.sh](control.sh) checks the monitor PID against the installed executable before using the report.

## Record

Fields appear in this order with one ASCII space between them. This synthetic example shows a completed quit.

```text
monitor=123 setup=none readiness=pending menu=onscreen window=false opened=true remaining=- skydive=0 seconds=30 keepOpen=false work=unknown state=Waiting for Skydive last=requestSent-456-1800000000 observedExit-456-1800000001
```

Anchor on `monitor=` at the start. Split once at ` state=` and at the final ` last=`. Only the prefix is a space-separated list of `key=value` tokens. Both trailing values can contain spaces. Numbers are decimal. Booleans are `true` or `false`.

| Field | Values and meaning |
| --- | --- |
| `monitor`, `setup` | Positive helper PID and setup UUID or `none`. The UUID identifies the launch associated with an install or update. |
| `readiness` | One of the states below. |
| `menu`, `window`, `opened` | `onscreen` or `unconfirmed` from AppKit, settings window currently visible (boolean), IR menu opened at least once since launch (boolean). |
| `remaining` | Whole seconds left in the countdown or microphone check, or `-` when absent. Only interpret as a quit countdown during `monitoring`. |
| `skydive`, `seconds` | Tracked PID or `0` for none, configured interval or `0` if unavailable. A PID alone does not establish a verified target. |
| `keepOpen`, `work` | `true` stops automatic monitoring and also serves as the settings fallback. `work=unknown` allows automatic quit when other checks pass. |
| `state` | Human-readable text. Wording may change. |
| `last` | Latest decision and optional exit evidence, retained across target changes until another decision or helper restart. |

## Readiness

| Value | Meaning |
| --- | --- |
| `pending` | No more specific result. Includes ordinary waiting, warm-up, audio gaps, target uncertainty and quit dispatch. |
| `permissionN` | Microphone decision pending. Replace N with the decimal request count since launch, including 0. Installed automatic requests stop after 2. |
| `denied`, `restricted` | Microphone access denied or restricted. |
| `invalid`, `stopped` | Settings unavailable or invalid, or monitoring deliberately stopped, respectively. |
| `checking`, `audioFailed` | Setup is waiting for a usable classification or the audio check failed. |
| `standby` | Setup audio check passed and no Skydive instance is present. |
| `monitoring` | A verified target has a running silence timer. Speech can reset it. |

## Exit evidence

```text
last     = started | decision-PID-ts | requestSent-PID-ts observedExit-PID-ts
decision = waiting | targetMismatch | held | busy | changed | requestSent | refused
```

`PID` is a positive Skydive process ID. Each `ts` is a Unix timestamp in whole seconds. The two timestamps may be equal. [Decision definitions](Sources/Quit.swift) include reserved outcomes that normal runs may never emit.

Save the initial `last` and track a nonzero `skydive` PID. Require a **new** paired result with both PIDs equal to that target and the same running helper throughout. The final snapshot can already have `skydive=0`. A request alone, a vanished process, a stale pair or a different PID is inconclusive.

**Compatibility rule.** Preserve field names, order, delimiters and token meanings. Coordinate incompatible changes with a versioned format, [the shell reader](control.sh), [parser fixtures](Tests/installer.sh) and this document. Consumers should treat missing or unfamiliar evidence as unverified.
