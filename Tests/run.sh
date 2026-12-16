#!/bin/bash
# Mock all providers unless a developer explicitly requests a local smoke test.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--live" ) ]]; then
    echo "Usage: bash Tests/run.sh [--live]" >&2
    exit 2
fi
if [[ $# -gt 0 && -n "${CI:-}" ]]; then
    echo 'Live account checks are disabled in CI.' >&2
    exit 2
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/TideQuota-tests.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/home/Library/Application Support"
/usr/bin/install -m 700 Tests/Fixtures/claude.sh "$work/fake-cli"
common=(Sources/Data.swift Sources/Tools.swift Sources/Gravity.swift)
run() {
    local suite=$1; shift
    local binary="$work/$suite"
    echo "== $suite =="
    xcrun swiftc -swift-version 5 -parse-as-library "${common[@]}" "$@" "Tests/$suite.swift" -o "$binary"
    env -i HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/" \
        PATH=/usr/bin:/bin:/usr/sbin:/sbin TZ=UTC LANG=en_US.UTF-8 TIDE_PREVIEW_LANGUAGE="${TIDE_PREVIEW_LANGUAGE:-en}" "$binary"
}
run Codex Sources/CodexSource.swift
run Antigravity Sources/GravitySource.swift
run Claude Sources/ClaudeSource.swift
run Readings Sources/{CodexSource,ClaudeSource,GravitySource}.swift
run InsightsTests Sources/Insights.swift
run RefreshTests Sources/RefreshPolicy.swift
run UpdateTests Sources/UpdateKit.swift
echo "Offline checks passed."
if [[ $# -eq 1 ]]; then
    echo "Optional live diagnostics use your existing provider logins."
    for suite in Codex Antigravity Claude; do "$work/$suite" --live; done
fi
