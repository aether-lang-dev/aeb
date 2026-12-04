#!/usr/bin/env bash
# itests/pwsh-task.sh — pwsh.task: steps in PowerShell, with sh.task's
# up-to-date skip.
#
#   1. Without pwsh on PATH the node fails, naming pwsh (every box).
#   With pwsh (GitHub's Ubuntu runners ship it; SKIP otherwise):
#   2. A first run executes the steps in order, with env() set; a second skips.
#   3. A native program's non-zero exit fails the task, and later steps do
#      not run (PowerShell's default would carry on).
#   4. A failing cmdlet fails the task.
#   5. A failed task leaves no stamp.
#
# Usage: ./itests/pwsh-task.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_pwsh)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/p"
( cd "$W" && git init -q . 2>/dev/null )
echo one > "$W/p/in.txt"

node() {  # $1 the steps, one pwsh.step(...) line each
cat > "$W/p/.build.ae" <<AE
import pwsh
aeb(cap) {
    bldr.build() {
        pwsh.task("t") {
            inputs("in.txt")
            outputs("{target_dir}/out.txt")
            env("GREETING", "hi")
$1
        }
    }
}
AE
}
run() { ( cd "$W" && if [ -n "${1:-}" ]; then PATH="$1"; fi; "$AEB" p/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
logs() { cat "$W"/target/.aeb/logs/*.log 2>/dev/null; }
show() { tail -12 "$TMP/out" | sed 's/^/        /'; logs | tail -8 | sed 's/^/        /'; }
STAMP="$W/target/build/p/.task-t.stamp"

node '            step("Set-Content -Path '"'"'{target_dir}/out.txt'"'"' -Value ((Get-Content in.txt) + $env:GREETING)")'

echo "1. no pwsh on PATH"
CLEAN=""; n=0
IFS=: ; for d in $PATH; do
    if [ -x "$d/pwsh" ]; then
        n=$((n + 1)); c="$TMP/nopwsh$n"; mkdir -p "$c"
        for f in "$d"/*; do [ "$(basename "$f")" = pwsh ] || ln -s "$f" "$c/" 2>/dev/null; done
        d="$c"
    fi
    CLEAN="${CLEAN:+$CLEAN:}$d"
done; unset IFS
run "$CLEAN"
if [ "$(rc)" != 0 ] && { grep -q 'needs pwsh' "$TMP/out" || logs | grep -q 'needs pwsh'; }; then pass "fails, naming pwsh"
else fail "no pwsh: exit $(rc)"; show; fi

if ! command -v pwsh >/dev/null 2>&1; then
    echo "SKIP 2-5: no pwsh on PATH"
else
    echo "2. runs, then skips"
    run
    if [ "$(rc)" = 0 ] && grep -qx one "$W/target/build/p/out.txt" 2>/dev/null && grep -qx hi "$W/target/build/p/out.txt"; then pass "ran with env"
    else fail "first run: exit $(rc), out: $(cat "$W/target/build/p/out.txt" 2>&1)"; show; fi
    run
    if [ "$(rc)" = 0 ] && { grep -q 'task t up to date' "$TMP/out" || logs | grep -q 'task t up to date'; }; then pass "second run up to date"
    else fail "second run did not skip"; show; fi

    echo "3. a native program's non-zero exit"
    node '            step("sh -c '"'"'exit 7'"'"'")
            step("Set-Content -Path '"'"'{target_dir}/out.txt'"'"' -Value after")'
    run
    if [ "$(rc)" != 0 ] && ! grep -q after "$W/target/build/p/out.txt" 2>/dev/null; then pass "fails, and the next step did not run"
    else fail "native failure: exit $(rc)"; show; fi
    [ ! -e "$STAMP" ] && pass "5. no stamp after a failure" || fail "a failed task left its stamp"

    echo "4. a failing cmdlet"
    node '            step("Get-Item '"'"'no-such-file'"'"'")
            step("Set-Content -Path '"'"'{target_dir}/out.txt'"'"' -Value after")'
    run
    if [ "$(rc)" != 0 ]; then pass "fails"; else fail "a failing cmdlet passed"; show; fi
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "pwsh-task: all passed"; exit 0; fi
echo "pwsh-task: $FAILURES failure(s)"; exit 1
