#!/usr/bin/env bash
# itests/strict-skips.sh — bldr.skip("why") records a skip aeb can see, and
# --strict-skips / AEB_STRICT_SKIPS=1 turns any skip into a red run.
#
# The gap (2026-12-08 lab sweep): test nodes hand-rolled "toolchain absent"
# skips as `println("php: SKIPPED — ...")` then `return 0`. aeb saw a plain
# pass, so a presubmit went green having tested nothing, and nothing could
# make it red.
#
# Fixture: skipper/.tests.ae calls bldr.skip unless RUN_IT=1; plain/.tests.ae
# just passes; all/.build.ae deps both.
#
# Assertions, per run mode (per-node default, AEB_SCHED=make, --in-process):
#   1. DEFAULT  — a skip is green (exit 0); the node prints "SKIPPED — <why>",
#                 its telemetry row says SKIPPED, the block names it, and the
#                 telemetry JSON carries skip_reason.
#   2. STRICT   — --strict-skips exits non-zero and names the skipped node and
#                 its reason; AEB_STRICT_SKIPS=1 does the same.
#   3. UNAFFECTED — strict on a node that does not skip exits 0, and once the
#                 skipper runs for real (RUN_IT=1) a strict run is green: last
#                 run's skip record does not linger.
#
# Usage: AEB=/path/to/aeb ./itests/strict-skips.sh
# Exit: 0 if all pass; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"
if [ ! -x "$AEB" ]; then echo "error: aeb not found at '$AEB' (set \$AEB)" >&2; exit 1; fi

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/skipper" "$WORK/plain" "$WORK/all"
( cd "$WORK" && git init -q . 2>/dev/null )

cat > "$WORK/skipper/.tests.ae" <<'EOF'
import bldr
import std.os
import std.string

aeb(cap, os) {
    bldr.build() {
        if string.equals(os.getenv("RUN_IT"), "1") == 0 {
            bldr.skip("no frobnicator on this box")
            return 0
        }
        println("skipper: ran the real tests")
        return 0
    }
}
EOF

cat > "$WORK/plain/.tests.ae" <<'EOF'
import bldr

aeb(cap) {
    bldr.build() {
        println("plain: ran")
        return 0
    }
}
EOF

cat > "$WORK/all/.build.ae" <<'EOF'
import bldr

aeb(cap) {
    bldr.build() {
        dep("skipper/.tests.ae")
        dep("plain/.tests.ae")
    }
}
EOF

OUT="$WORK/out.log"
# run <mode-env> <extra env> <args...> — returns aeb's exit code, output in $OUT
run() {
    _mode="$1"; _env="$2"; shift 2
    (cd "$WORK" && env $_mode $_env "$AEB" "$@" >"$OUT" 2>&1)
}
# all of a run's output, including the per-node logs the driver keeps
seen() { cat "$OUT" "$WORK"/target/.aeb/logs/* 2>/dev/null; }

for mode in "" "AEB_SCHED=make" "AEB_IN_PROCESS=1"; do
    name="${mode:-per-node (the default)}"
    echo "strict-skips: $name"
    rm -rf "$WORK/target"

    # 1. DEFAULT — green, but the skip is visible
    run "$mode" "" --telemetry-json "$WORK/t.json" all/.build.ae; rc=$?
    if [ "$rc" = 0 ]; then pass "$name: a skip is green by default"; else fail "$name: default run exited $rc"; sed 's/^/    /' "$OUT" | tail -15; fi
    if seen | grep -q "^skipper: SKIPPED — no frobnicator on this box"; then pass "$name: the node printed its SKIPPED line"; else fail "$name: no 'SKIPPED — <reason>' line"; fi
    if grep -E "tests: +skipper .* SKIPPED$" "$OUT" >/dev/null; then pass "$name: the telemetry row says SKIPPED"; else fail "$name: the telemetry row does not say SKIPPED"; grep -n "skipper" "$OUT" | sed 's/^/    /'; fi
    if grep -q "^SKIPPED: 1 target" "$OUT" && grep -q "^  tests: skipper — no frobnicator on this box" "$OUT"; then pass "$name: the block names the skipped node and why"; else fail "$name: no SKIPPED roll-up naming the node"; tail -8 "$OUT" | sed 's/^/    /'; fi
    if grep -q '"skip_reason":"no frobnicator on this box"' "$WORK/t.json" 2>/dev/null; then pass "$name: telemetry JSON carries skip_reason"; else fail "$name: telemetry JSON has no skip_reason"; fi
    if grep -E "tests: +plain " "$OUT" | grep -q SKIPPED; then fail "$name: the plain node reads SKIPPED"; else pass "$name: the plain node is not marked skipped"; fi

    # 2. STRICT — red, naming the node and the reason
    run "$mode" "" --strict-skips all/.build.ae; rc=$?
    if [ "$rc" != 0 ]; then pass "$name: --strict-skips fails the run (exit $rc)"; else fail "$name: --strict-skips exited 0"; fi
    if grep -q "^aeb: --strict-skips" "$OUT" && grep -q "^  tests: skipper — no frobnicator on this box" "$OUT"; then pass "$name: strict lists the skipped node and its reason"; else fail "$name: strict did not list the skipped node"; tail -8 "$OUT" | sed 's/^/    /'; fi
    run "$mode" "AEB_STRICT_SKIPS=1" all/.build.ae; rc=$?
    if [ "$rc" != 0 ]; then pass "$name: AEB_STRICT_SKIPS=1 fails the run"; else fail "$name: AEB_STRICT_SKIPS=1 exited 0"; fi
    run "$mode" "AEB_STRICT_SKIPS=0" all/.build.ae; rc=$?
    if [ "$rc" = 0 ]; then pass "$name: AEB_STRICT_SKIPS=0 leaves a skip green"; else fail "$name: AEB_STRICT_SKIPS=0 exited $rc"; fi

    # 3. UNAFFECTED — no skip, no strict failure; no lingering skip record
    run "$mode" "" --strict-skips plain/.tests.ae; rc=$?
    if [ "$rc" = 0 ]; then pass "$name: strict on a node that does not skip is green"; else fail "$name: strict on the plain node exited $rc"; tail -8 "$OUT" | sed 's/^/    /'; fi
    run "$mode" "RUN_IT=1" --strict-skips all/.build.ae; rc=$?
    if [ "$rc" = 0 ] && ! grep -q "SKIPPED" "$OUT"; then pass "$name: once the skipper runs for real, strict is green"; else fail "$name: the old skip lingered (exit $rc)"; tail -8 "$OUT" | sed 's/^/    /'; fi
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "strict-skips: all passed"; exit 0; fi
echo "strict-skips: $FAILURES assertion(s) failed"; exit 1
