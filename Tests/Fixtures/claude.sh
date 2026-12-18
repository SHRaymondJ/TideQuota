#!/bin/bash
set -eu
state="$(dirname "$0")"
test "$1" = --safe-mode
[[ . -ef "$HOME/Library/Application Support/TideQuota/Claude" ]] || { touch "$state/wrong-directory"; exit 1; }
mode="$(cat "$state/mode")"
if test "${2:-}" = auth; then
    test "$3 $4" = 'status --json'
    if test "$mode" = expired || { test "$mode" = expiresDuring && test -f "$state/wasSignedIn"; }; then
        echo '{"loggedIn":false,"authMethod":"none","loginExpiresAt":null}'
        exit 1
    fi
    if test "$mode" = brokenStatus; then echo 'not json'; exit 1; fi
    if test "$mode" = failedIdentity; then echo '{"loggedIn":true,"authMethod":"claude.ai","email":"fake@example.invalid"}'; exit 1; fi
    if test "$mode" = loggedout; then echo '{"loggedIn":false}'; exit; fi
    if test "$mode" = apikey; then echo '{"loggedIn":true,"authMethod":"api_key","email":"fake@example.invalid"}'; exit; fi
    org=team-a
    if test "$mode" = changed && test -f "$state/switched"; then org=team-b; fi
    printf '{"loggedIn":true,"authMethod":"claude.ai","email":"test@example.invalid","orgId":"%s","configDirectory":"%s"}\n' "$org" "$state"
    exit 0
fi
if test "$mode" = blocked; then
    stty -icanon -echo
    printf 'Claude Code Safe mode ❯ Quick safety check: I trust this project'
    if read -r -n1 -t 2; then touch "$state/unsafe"; fi
    exit 0
fi
if test "$mode" = partial; then
    stty -icanon -echo
    printf 'Claude Code Safe mode ❯'
    test "$(dd bs=1 count=6 2>/dev/null)" = /usage
    printf '❯ /u    /usage'
    if read -r -n1 -t 1; then touch "$state/unsafe"; fi
    exit 0
fi
if test "$mode" = stalled; then exec sleep 15; fi
stty -icanon -echo
printf 'Claude Code Safe mode ❯'
test "$(dd bs=1 count=6 2>/dev/null)" = /usage
printf '\033[31m❯\033[0m / usage'
read -r
test -z "$REPLY"
if test "$mode" = slow; then sleep 8; fi
if test "$mode" = changed; then touch "$state/switched";fi
if test "$mode" = expiresDuring; then touch "$state/wasSignedIn";fi
printf 'Current session 75%% used Resets 2am (America/New_York) Current week (all models) 19%% used Resets Dec 19 at 4am (America/New_York)'
