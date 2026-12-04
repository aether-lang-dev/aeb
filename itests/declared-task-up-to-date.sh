#!/usr/bin/env bash
# itests/declared-task-up-to-date.sh — bldr.task: a command with declared
# inputs and outputs is skipped when nothing it declared has changed
# (asks/declared-inputs-outputs-up-to-date-skip.md).
#
#   gen/  task "cat": inputs("src/*.txt"), outputs("{target_dir}/all.txt")
#   use/  dep(gen) task "copy": outputs("{target_dir}/use.txt"), reads gen's
#         output (not declared as an input: gen's stamp carries the change)
#
#    1. A first run executes both tasks and writes stamps.
#    2. A second run skips both; telemetry says up-to-date.
#    3. A touch with no content change still skips.
#    4. A content change to an input reruns gen, and use after it (7).
#    5. Editing the node's build file reruns its task.
#    6. Deleting or editing an output reruns the task.
#    8. A failing task leaves no stamp; the next run executes it again.
#    9. A task with no outputs always runs.
#   10. AEB_NO_UPTODATE=1 runs everything.
#   11. An input that is not declared does not rerun the task (the known
#       risk, pinned rather than discovered).
#   12. 1-2 again under AEB_SCHED=make and AEB_JOBS=1: the schedulers agree.
#
# Usage: ./itests/declared-task-up-to-date.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_task)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
RAN="$TMP/ran"           # each task appends its name here when it runs
mkdir -p "$W/.aeb" "$W/gen/src" "$W/use" "$W/bad" "$W/always"
( cd "$W" && git init -q . 2>/dev/null )
echo one > "$W/gen/src/a.txt"
echo two > "$W/gen/src/b.txt"
echo undeclared > "$W/gen/notes.md"

gen_node() {
cat > "$W/gen/.build.ae" <<AE
import bldr
aeb(cap) {
    bldr.build() {
        bldr.task("cat") {
            inputs("src/*.txt")
            outputs("{target_dir}/all.txt")
            step("cat src/*.txt notes.md > '{target_dir}/all.txt' && echo gen >> '$RAN'")
        }
    }
}
AE
}
gen_node
cat > "$W/use/.build.ae" <<AE
import bldr
aeb(cap) {
    bldr.build() {
        dep("gen/.build.ae")
        bldr.task("copy") {
            outputs("{target_dir}/use.txt")
            step("cp '{source_dir}/../target/build/gen/all.txt' '{target_dir}/use.txt' && echo use >> '$RAN'")
        }
    }
}
AE
cat > "$W/bad/.build.ae" <<AE
import bldr
aeb(cap) {
    bldr.build() {
        bldr.task("boom") {
            outputs("{target_dir}/never.txt")
            step("echo bad >> '$RAN' && exit 3")
        }
    }
}
AE
cat > "$W/always/.build.ae" <<AE
import bldr
aeb(cap) {
    bldr.build() {
        bldr.task("ping") {
            inputs("../gen/src/a.txt")
            step("echo always >> '$RAN'")
        }
    }
}
AE

build() { : > "$RAN"; ( cd "$W" && env "$@" "$AEB" use/.build.ae always/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
ran() { grep -cx "$1" "$RAN" 2>/dev/null || true; }
rc() { cat "$TMP/rc"; }
show() { grep -v 'W100\|^ *[0-9]* |\|^ *|' "$TMP/out" | tail -12 | sed 's/^/        /'; }
expect() {  # $1 label  $2 gen-runs  $3 use-runs
    g="$(ran gen)"; u="$(ran use)"
    if [ "$(rc)" = 0 ] && [ "$g" = "$2" ] && [ "$u" = "$3" ]; then pass "$1"
    else fail "$1 (exit $(rc), gen ran $g, use ran $u; wanted $2, $3)"; show; fi
}

echo "1. first run"
build
expect "both tasks ran" 1 1
[ -f "$W/target/build/gen/.task-cat.stamp" ] && pass "gen wrote its stamp" || fail "no stamp for gen"

echo "2. second run"
build
expect "both skipped" 0 0
if { grep -q 'task cat up to date' "$TMP/out" || cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -q 'task cat up to date'; } && grep -qE 'gen +[0-9.]+s \[up-to-date\]' "$TMP/out"; then pass "says up to date, and telemetry shows [up-to-date]"
else fail "no up-to-date in the output or telemetry"; show; fi

echo "3. touch, no content change"
sleep 1; touch "$W/gen/src/a.txt"
build
expect "still skipped" 0 0

echo "4/7. an input's content changes"
echo ONE > "$W/gen/src/a.txt"
build
expect "gen reran, and use after it" 1 1
grep -q ONE "$W/target/build/use/use.txt" && pass "use has the new content" || fail "use is stale"

echo "5. the build file is edited"
build >/dev/null
sed -i.bak 's/^aeb(cap) {$/aeb(cap) {  \/\/ edited/' "$W/gen/.build.ae"; rm -f "$W/gen/.build.ae.bak"
build
expect "gen reran (and use)" 1 1
gen_node

echo "6. an output is deleted, then edited"
build >/dev/null
rm -f "$W/target/build/use/use.txt"
build
expect "use reran after its output was deleted" 0 1
echo tampered > "$W/target/build/use/use.txt"
build
expect "use reran after its output was edited" 0 1

echo "8. a failing task"
( cd "$W" && : > "$RAN" && "$AEB" bad/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"
if [ "$(rc)" != 0 ] && [ ! -e "$W/target/build/bad/.task-boom.stamp" ]; then pass "exit $(rc), no stamp"; else fail "failing task: exit $(rc)"; fi
( cd "$W" && : > "$RAN" && "$AEB" bad/.build.ae ) > "$TMP/out" 2>&1
[ "$(ran bad)" = 1 ] && pass "the next run executes it again" || fail "it was not run again"

echo "9. no outputs"
build
[ "$(ran always)" = 1 ] && pass "a task with no outputs ran again" || fail "no-output task skipped"

echo "10. AEB_NO_UPTODATE=1"
build AEB_NO_UPTODATE=1
expect "everything ran" 1 1

echo "11. an undeclared input"
build >/dev/null
echo changed > "$W/gen/notes.md"
build
expect "an undeclared input does not rerun the task (declare it)" 0 0

echo "12. the schedulers agree"
for s in AEB_SCHED=make AEB_JOBS=1 AEB_SCHED=native; do
    build AEB_NO_UPTODATE=1 >/dev/null
    echo "$s" > "$W/gen/src/b.txt"
    build "$s"
    expect "$s: input changed, both ran" 1 1
    build "$s"
    expect "$s: then both skipped" 0 0
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "declared-task-up-to-date: all passed"; exit 0; fi
echo "declared-task-up-to-date: $FAILURES failure(s)"; exit 1
