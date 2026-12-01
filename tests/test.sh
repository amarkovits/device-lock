#!/bin/bash
# Self-test for device-lock. Uses a throwaway lock store; never touches real locks.
set -u
DL="$(cd "$(dirname "$0")/.." && pwd)/bin/device-lock"
export DEVICE_LOCK_DIR="$(mktemp -d)"
export DEVICE_LOCK_HOOK_WAIT=1
trap 'rm -rf "$DEVICE_LOCK_DIR"' EXIT
unset CLAUDE_CODE_SESSION_ID
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2] want [$3]"; fail=1; fi; }
# Each fake session runs under its own live "Claude" pid: A = this shell, B = launchd, C = our parent.
pid_of() { case "$1" in *sess-A*) echo $$ ;; *sess-C*) echo $PPID ;; *) echo 1 ;; esac; }
pre() { printf '%s' "$1" | CLAUDE_PID=$(pid_of "$1") /usr/bin/python3 "$DL" hook-pre; }
decision() { local out; out=$(pre "$1"); [ -z "$out" ] && echo allow || jq -r '.hookSpecificOutput.permissionDecision // "allow"' <<<"$out"; }
dl_as() { local sid=$1 pid=$2; shift 2; CLAUDE_CODE_SESSION_ID=$sid CLAUDE_PID=$pid /usr/bin/python3 "$DL" "$@"; }
UDID=00008101-000A1B2C3D4E5F60
udid_lower=$(tr 'A-F' 'a-f' <<<"$UDID")

# Which devices a call names
check "mobile tool"      "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"mcp__mobile-mcp__mobile_take_screenshot","tool_input":{"device":"'$UDID'"}}')" '["'$UDID'"]'
check "list devices"     "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"mcp__mobile-mcp__mobile_list_available_devices","tool_input":{}}')" '[]'
check "batch step"       "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"mcp__mobile-mcp__mobile_batch_commands","tool_input":{"device":"A","steps":[{"name":"x","arguments":{"device":"B"}}]}}')" '["A", "B"]'
check "adb -s"           "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"cd app && adb -s emulator-5554 install x.apk"}}')" '["emulator-5554"]'
check "ANDROID_SERIAL"   "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"ANDROID_SERIAL=R58M adb install x.apk"}}')" '["R58M"]'
check "xcodebuild id"    "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"xcodebuild test -scheme X -destination \"platform=iOS,id='$udid_lower'\""}}')" '["'$UDID'"]'
check "generic dest"     "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"xcodebuild build -destination \"generic/platform=iOS\""}}')" '[]'
check "devicectl"        "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"xcrun devicectl device install app --device '$UDID' X.app"}}')" '["'$UDID'"]'
check "mobilecli"        "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"mobilecli screenshot --device='$UDID'"}}')" '["'$UDID'"]'
check "flutter -d"       "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"flutter run -d '$UDID'"}}')" '["'$UDID'"]'
check "device-lock lock" "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"~/.device-lock/device-lock lock '$UDID' --hold 30"}}')" '["'$UDID'"]'
check "unrelated bash"   "$(/usr/bin/python3 "$DL" devices-in '{"tool_name":"Bash","tool_input":{"command":"git status"}}')" '[]'

# Two sessions contend for one device
A='{"session_id":"sess-A","cwd":"/a","tool_name":"mcp__mobile-mcp__mobile_take_screenshot","tool_input":{"device":"'$UDID'"}}'
B='{"session_id":"sess-B","cwd":"/b","tool_name":"mcp__mobile-mcp__mobile_take_screenshot","tool_input":{"device":"'$UDID'"}}'
B2='{"session_id":"sess-B","cwd":"/b","tool_name":"mcp__mobile-mcp__mobile_take_screenshot","tool_input":{"device":"OTHER-DEVICE"}}'
A_CLEARED='{"session_id":"sess-A-after-clear","cwd":"/a","tool_name":"mcp__mobile-mcp__mobile_take_screenshot","tool_input":{"device":"'$UDID'"}}'
pre "$A" | jq -r .hookSpecificOutput.additionalContext | grep -q "device-lock done" && echo "ok   first claim tells the session to run done" || { echo "FAIL claim context"; fail=1; }
check "A again, quiet"   "$(pre "$A")" ""
check "B blocked"        "$(decision "$B")" deny
check "B other device"   "$(decision "$B2")" allow
check "same Claude process, new session id" "$(decision "$A_CLEARED")" allow
pre "$B" | jq -r .hookSpecificOutput.permissionDecisionReason | grep -q "sess-A" && echo "ok   reason names holder" || { echo "FAIL reason"; fail=1; }

# B's call waits in the hook while A holds the device, then goes ahead once A ends
( sleep 3; printf '{"session_id":"sess-A-after-clear"}' | /usr/bin/python3 "$DL" hook-end ) &
start=$(date +%s); out=$(printf '%s' "$B" | CLAUDE_PID=1 DEVICE_LOCK_HOOK_WAIT=20 /usr/bin/python3 "$DL" hook-pre); waited=$(( $(date +%s) - start ))
[ "$waited" -ge 2 ] && echo "ok   hook waited until release (${waited}s)" || { echo "FAIL hook returned after ${waited}s"; fail=1; }
check "B allowed after wait" "$(jq -r '.hookSpecificOutput.permissionDecision // "allow"' <<<"$out")" allow
jq -r .systemMessage <<<"$out" | grep -q "^Waited" && echo "ok   user told about the wait" || { echo "FAIL wait message: $out"; fail=1; }

# `done` frees only the caller's own devices
check "C cannot done B's device" "$(dl_as sess-C $PPID done "$UDID" | grep -c 'another session')" 1
check "B still holds it"   "$(decision "$A")" deny
check "B done"             "$(dl_as sess-B 1 done)" "Released $UDID, OTHER-DEVICE."
check "A claims after done" "$(decision "$A")" allow
check "nothing left for B" "$(dl_as sess-B 1 done)" "This session holds no device."

# `wait` returns when the holder lets go
( sleep 3; dl_as sess-A $$ done >/dev/null ) &
start=$(date +%s); /usr/bin/python3 "$DL" wait "$UDID" >/dev/null; waited=$(( $(date +%s) - start ))
[ "$waited" -ge 2 ] && echo "ok   wait blocked until release (${waited}s)" || { echo "FAIL wait returned after ${waited}s"; fail=1; }

# `lock --hold` keeps the device past the normal idle limit
check "lock with hold"   "$(dl_as sess-A $$ lock "$UDID" --hold 120 | tail -1)" "Locked $UDID for sess-A… (kept 120 min without use)."
python3 - "$DEVICE_LOCK_DIR" "$UDID" <<'EOF'
import json, os, sys, time
p = os.path.join(sys.argv[1], "locks", sys.argv[2], "owner.json")
d = json.load(open(p)); d.update(last_used=time.time() - 3600)
json.dump(d, open(p, "w"))
EOF
check "held 1h idle, hold 2h" "$(decision "$B")" deny

# Dead holder process frees the lock
python3 - "$DEVICE_LOCK_DIR" "$UDID" <<'EOF'
import json, os, sys
p = os.path.join(sys.argv[1], "locks", sys.argv[2], "owner.json")
d = json.load(open(p)); d.update(session_id="sess-dead", pid=999999, pid_start="Mon Jan  1 00:00:00 2024")
json.dump(d, open(p, "w"))
EOF
check "dead holder"      "$(decision "$A")" allow

# Idle holder frees the lock
python3 - "$DEVICE_LOCK_DIR" "$UDID" <<'EOF'
import json, os, sys, time
p = os.path.join(sys.argv[1], "locks", sys.argv[2], "owner.json")
d = json.load(open(p)); d.update(session_id="sess-idle", pid=None, hold_minutes=None, last_used=time.time() - 3600)
json.dump(d, open(p, "w"))
EOF
check "idle holder"      "$(decision "$B")" allow

# Manual release
check "C blocked"        "$(decision "${A/sess-A/sess-C}")" deny
/usr/bin/python3 "$DL" release "$UDID" >/dev/null
check "C after release"  "$(decision "${A/sess-A/sess-C}")" allow

# Hook never breaks on junk input
check "junk stdin"       "$(echo 'not json' | /usr/bin/python3 "$DL" hook-pre; echo rc=$?)" "rc=0"

exit $fail
