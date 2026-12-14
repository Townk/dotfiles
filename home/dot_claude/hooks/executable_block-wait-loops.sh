#!/bin/sh
# PreToolUse hook (Bash): refuse a background command that polls in an
# unbounded loop (`until ...; do sleep N; done`, `while ...; sleep`). Such a
# waiter never ends if the thing it waits for never shows up (a killed test run),
# keeps polling for hours and makes Rex report the session as changed.
# A loop is allowed when bounded by `timeout`. Foreground commands are left
# alone: the tool's own time limit ends them.
set -eu
PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
input="$(cat)"
bg="$(printf '%s' "$input" | jq -r '.tool_input.run_in_background // false')"
[ "$bg" = "true" ] || exit 0
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""')"
printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_])(until|while)[[:space:]]' || exit 0
printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_])sleep[[:space:]]' || exit 0
printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_])g?timeout[[:space:]]' && exit 0
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "Blocked: an unbounded background wait loop (until/while + sleep, no timeout). Run the long command itself with run_in_background and wait for its exit notification, or bound the loop with `timeout <seconds> sh -c ...`."}}'
