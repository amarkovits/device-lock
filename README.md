# device-lock

A Claude Code plugin that stops parallel sessions from fighting over the same phone or simulator.

When you run several Claude Code sessions at once, two of them sometimes test on the same device at the same moment. One installs a build while the other is tapping through the app, and both runs break. With this plugin, the first session that uses a device claims it. A device call from any other session waits until the device is free.

The lock covers every Claude Code session on the machine: the CLI, the desktop app, and every config directory or profile that has the plugin enabled.

## Install

The repository is its own plugin marketplace. In Claude Code:

```
/plugin marketplace add amarkovits/device-lock
/plugin install device-lock@device-lock
```

From a terminal, the same thing is:

```bash
claude plugin marketplace add amarkovits/device-lock
claude plugin install device-lock@device-lock
```

If you use several config directories (`CLAUDE_CONFIG_DIR`), install it in each one. They all share the same lock store, so sessions from different profiles wait for each other too.

The plugin needs `python3` 3.6 or later. It works on macOS and Linux. [`mobilecli`](https://github.com/mobile-next/mobilecli) is optional: when it's installed, device names like "Test iPhone 15" resolve to their UDID, so a name and its UDID count as the same device.

## How it works

The plugin adds two hooks.

- **PreToolUse** runs on `Bash` and on `mcp__*mobile*` tools. It reads the device id from the call and claims that device for the session. If another session holds the device, the call waits for up to 10 minutes and goes ahead as soon as the device is free. If the device is still busy after that, the call is denied with a message naming the holder.
- **SessionEnd** releases everything the session held.

A lock also frees itself:

- when the Claude process holding it exits, which is checked by its process id and start time, so a crashed session doesn't leave the device stuck
- after 15 minutes without a device call from the holder

The plugin recognises a device in these calls:

| Tool | Device taken from |
|---|---|
| mobile-mcp | the `device` argument, including each step of `mobile_batch_commands` |
| `mobilecli` | `--device` |
| `adb` | `-s`, or `ANDROID_SERIAL=` |
| `xcodebuild` | `-destination id=…` or `name=…` |
| `xcrun devicectl` | `--device`, `-d` |
| `ios-deploy` | `--id`, `-i` |
| `flutter` | `-d`, `--device-id` |

mobile-mcp calls that don't touch a device are never locked: listing devices, remote-device allocation, login, and `get_more_tools`.

The plugin also ships a skill. It tells the agent to run `done` when it finishes with a device, and never to work around the lock.

## Commands

The hook messages give the script's full path, which lies inside the plugin's install folder. To find it, run:

```bash
find ~/.claude*/plugins -path '*device-lock*/bin/device-lock' | head -1
```

| Command | What it does |
|---|---|
| `device-lock status` | Lists every held device: who holds it, from which folder and profile, and for how long. |
| `device-lock done [DEVICE]` | Releases what this session holds, or just DEVICE. It never releases another session's device. |
| `device-lock lock DEVICE [--hold MIN]` | Claims DEVICE now, waiting if it's busy. `--hold` keeps it through MIN minutes without use, for example during a long build. |
| `device-lock wait DEVICE` | Blocks until DEVICE is free. |
| `device-lock release DEVICE` / `--all` | Frees DEVICE, or every device, whoever holds it. |

`lock` and `done` also work from your own terminal. Lock a phone while you use it in Xcode or Android Studio, and Claude sessions keep off it until you run `done` or close that terminal.

## Settings

Set these environment variables, for example in the `env` block of `settings.json`:

| Variable | Default | Meaning |
|---|---|---|
| `DEVICE_LOCK_HOOK_WAIT` | `600` | Seconds a call waits for a busy device before it's denied. Keep this below the hook timeout, which is 660 s. |
| `DEVICE_LOCK_IDLE_MINUTES` | `15` | Minutes without device use after which a lock frees itself. |
| `DEVICE_LOCK_DIR` | `~/.device-lock` | Where the locks and the device name cache are kept. |

## Limits

- **Claude Code sessions only.** It coordinates Claude Code sessions, plus anyone who uses `lock` and `done`. Clicking Run in Xcode doesn't take the lock.
- **Commands must name the device.** `adb` without `-s`, and `xcodebuild` without an `id=` or `name=` destination, aren't detected.
- **One machine only.** The lock coordinates the sessions on the machine the device is plugged into. It doesn't coordinate across machines.
- **Waiting blocks the session.** A session waiting for a device is blocked for up to 10 minutes. Press Esc to stop waiting.

## Tests

```bash
tests/test.sh
```

The self-test uses a throwaway lock store and never touches your real locks.

## License

MIT. See [LICENSE](LICENSE).
