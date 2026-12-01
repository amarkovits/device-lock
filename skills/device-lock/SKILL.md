---
name: device-lock
description: Use when testing on a phone, simulator or emulator (mobile-mcp, mobilecli, adb, xcodebuild, devicectl, ios-deploy, flutter), when a device call waits or is denied because another Claude session holds the device, or when finished with a device.
---

# Device lock

Several Claude Code sessions on this machine may share the same test devices. The device-lock hook gives one session at a time a device:

- **Claiming:** the first device call from a session claims that device. The hook then tells you the session holds it.
- **Waiting:** when another session holds the device, your call waits in the hook, for up to 10 minutes. It goes ahead as soon as the device is free. You don't need to do anything.
- **Denied:** if the device is still busy after the wait, the call is denied, and the message names the holder. Run the `wait` command it gives you with `run_in_background`, and retry the call when that command exits.

## Rules

- **Never get around the lock.** Don't pick a different device just to dodge it unless the user asked you to. Don't call the device's tools some other way. Don't edit or delete the lock files. Run `release` on another session's device only when the user says that session is done.
- **Release the device when you're done with it.** When you finish testing on it, run `device-lock done`, using the absolute path the hook gave you. Other sessions are waiting. Otherwise the lock only frees itself after 15 minutes without use, or when your session ends.
- **Reserve before a long build.** To keep a device through a build that runs longer than the idle limit, claim it first with `device-lock lock DEVICE --hold MINUTES`.

## Commands

All of these are subcommands of the `device-lock` script. The hook messages give its absolute path.

| Command | What it does |
|---|---|
| `device-lock status` | Lists every held device: who holds it, from which folder, and for how long. |
| `device-lock done [DEVICE]` | Releases what this session holds, or just DEVICE. |
| `device-lock lock DEVICE [--hold MIN]` | Claims DEVICE now, waiting if it's busy. |
| `device-lock wait DEVICE` | Blocks until DEVICE is free. |
| `device-lock release DEVICE` | Frees DEVICE whoever holds it. Use it only when the user says so. |
