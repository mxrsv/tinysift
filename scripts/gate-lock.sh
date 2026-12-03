#!/bin/bash
# Sourced by test-native.sh: one gate at a time on this Mac, the others queue. Gates in several worktrees plus the CI runner
# (the same Mac, the same user) share its cores and per-user state such as fixed UserDefaults suites; on 2026-11-24 five at
# once took 16 minutes instead of 6 and failed a check that passed alone.
# The directory is fixed per user: every worktree, an agent's shell and the CI runner must name the same lock, and $TMPDIR
# differs between them. It is this user's own, mode 700: a name in /tmp itself could be planted by another account as a link
# and written through. The lock is a file holding the holder's PID and checkout; `ln` creates it complete or not at all.
GATE_LOCK_DIR="/tmp/tinysift-gate-$(id -u)"
GATE_LOCK="$GATE_LOCK_DIR/lock"
GATE_LOCK_TAKEOVER="$GATE_LOCK_DIR/takeover"
GATE_LOCK_REPORT_SECONDS=30
GATE_LOCK_POLL_SECONDS=2
GATE_LOCK_RETRY_SECONDS=0.2
GATE_LOCK_FAULT_TRIES=20

# A holder is a running test-native.sh with that PID; a PID alone is reused by other programs. Read without a pipe, which
# under pipefail could report a live holder as gone, and without ps, which is setuid and refused in a sandboxed shell.
gate_lock_is_gate() {
  local gates
  [ -n "$1" ] || return 1
  gates="$(pgrep -a -f 'test-native\.sh' || true)"
  case $'\n'"$gates"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac
  return 1
}

gate_lock_release() {
  rm -f "$GATE_LOCK.$$"
  # Only its own: a gate interrupted while it queues must leave the holder's lock, and another waiter's takeover, alone.
  [ "$(head -1 "$GATE_LOCK_TAKEOVER" 2>/dev/null)" != "$$" ] || rm -f "$GATE_LOCK_TAKEOVER"
  [ "$(head -1 "$GATE_LOCK" 2>/dev/null)" != "$$" ] || rm -f "$GATE_LOCK"
}

gate_lock_acquire() {
  local mine="$GATE_LOCK.$$" began=$SECONDS told="" misses=0 waited problem holder pid where
  mkdir -m 700 "$GATE_LOCK_DIR" 2>/dev/null || true
  { [ -d "$GATE_LOCK_DIR" ] && [ ! -L "$GATE_LOCK_DIR" ] && [ -O "$GATE_LOCK_DIR" ]; } ||
    { echo "FAIL: the gate lock directory $GATE_LOCK_DIR is not a directory of this user's own" >&2; exit 1; }
  gate_lock_is_gate "$$" ||
    { echo "FAIL: pgrep does not list this gate as a test-native.sh process, so the gate lock cannot tell a live holder from a dead one" >&2; exit 1; }
  # A later `trap … EXIT` must keep calling gate_lock_release. A signal releases before it exits: its `exit` can land while
  # the EXIT trap of a failing command is halfway through, and would cut that short. A signal sent to this shell alone
  # waits for the running step to end, so the lock covers that step's work too.
  trap gate_lock_release EXIT
  trap 'gate_lock_release; exit 129' HUP
  trap 'gate_lock_release; exit 130' INT
  trap 'gate_lock_release; exit 143' TERM
  printf '%s\n%s\n' "$$" "$ROOT" >"$mine"
  until problem="$(ln "$mine" "$GATE_LOCK" 2>&1)"; do
    holder="$(cat "$GATE_LOCK" 2>/dev/null || true)"; pid="${holder%%$'\n'*}"; where="${holder#*$'\n'}"
    # A lock naming this gate's own PID is a dead gate's, whose PID this one was given.
    if [ "$pid" != "$$" ] && gate_lock_is_gate "$pid"; then
      misses=0
      waited=$((SECONDS - began))
      if [ -z "$told" ] || [ $((waited - told)) -ge "$GATE_LOCK_REPORT_SECONDS" ]; then
        echo "gate lock: queued behind PID $pid ($where), waited ${waited}s; one gate runs at a time on this Mac"
        told=$waited
      fi
      sleep "$GATE_LOCK_POLL_SECONDS"
      continue
    fi
    # No live holder. Several waiters can see that at once, so one of them at a time holds the takeover file, and it removes
    # only the lock it reads while holding it: a lock a gate took in between is read as live and stays.
    if ln "$mine" "$GATE_LOCK_TAKEOVER" 2>/dev/null; then
      holder="$(cat "$GATE_LOCK" 2>/dev/null || true)"; pid="${holder%%$'\n'*}"; where="${holder#*$'\n'}"
      if [ -e "$GATE_LOCK" ] && { [ "$pid" = "$$" ] || ! gate_lock_is_gate "$pid"; }; then
        rm -f "$GATE_LOCK"
        echo "gate lock: taken over from PID ${pid:-unknown} (${where:-unknown checkout}), which is no longer running"
      fi
      rm -f "$GATE_LOCK_TAKEOVER"
    fi
    # The lock can also have been released between `ln` and `cat`, so try again. A lock that stays in the way with no
    # holder to wait for is a fault, not a queue.
    [ $((misses += 1)) -lt "$GATE_LOCK_FAULT_TRIES" ] ||
      { echo "FAIL: cannot take the gate lock $GATE_LOCK ($problem); if no test-native.sh is running, remove $GATE_LOCK_DIR" >&2; exit 1; }
    sleep "$GATE_LOCK_RETRY_SECONDS"
  done
  rm -f "$mine"
  [ -z "$told" ] || echo "gate lock: taken after $((SECONDS - began))s in the queue"
}
