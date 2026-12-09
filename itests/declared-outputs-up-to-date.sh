#!/usr/bin/env bash
# itests/declared-outputs-up-to-date.sh — inputs(...) / outputs(...) make a
# project-command builder skip when up to date, and bldr.up_to_date(name)
# does the same for a step written in Aether in the build file.
#
#   Project builder (javascript.build with a step(...), so no npm is needed;
#   the same path as nim.build, elixir.compile, haskell.build, ...):
#   1. Runs, then a second run skips.
#   2. Editing an input reruns it.
#   3. A directory output counts by its files: deleting one reruns it.
#   4. outputs(...) without inputs(...) fails the node, naming both.
#   Inline (bldr.up_to_date + bldr.mark_built):
#   5. Runs, then a second run skips.
#   6. Editing an input reruns it; editing the build file reruns it.
#   7. A step that does not call mark_built is not remembered: it reruns.
#   8. mark_built without up_to_date fails the node.
#   Many inputs (the 2026-12-09 sort lost lines from long lists):
#   9. 30 inputs written in reverse order: an edit to each of three, early,
#      middle and late, reruns the step.
#
# Usage: ./itests/declared-outputs-up-to-date.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_declout)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/js" "$W/inl"
( cd "$W" && git init -q . 2>/dev/null )

run() { ( cd "$W" && "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
said() { grep -q "$1" "$TMP/out" || cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -q "$1"; }
show() { tail -10 "$TMP/out" | sed 's/^/        /'; cat "$W"/target/.aeb/logs/*.log 2>/dev/null | tail -6 | sed 's/^/        /'; }

echo one > "$W/js/in.txt"
js_node() {
cat > "$W/js/.build.ae" <<AE
import javascript
import bldr (step, inputs, outputs)
aeb(cap) {
    bldr.build() {
        javascript.build() {
            step("mkdir -p dist && cp in.txt dist/a.txt && cp in.txt dist/b.txt && echo ran >> ../runs.txt")
            $1
        }
    }
}
AE
}
js_node 'inputs("in.txt") outputs("dist")'
runs() { wc -l < "$W/runs.txt" 2>/dev/null | tr -d ' ' || echo 0; }

echo "project builder"
run js/.build.ae
run js/.build.ae
if [ "$(rc)" = 0 ] && said "npm-install up to date" && [ "$(runs)" = 1 ]; then pass "1. ran once, then up to date"
else fail "1. runs=$(runs) rc=$(rc)"; show; fi
echo two > "$W/js/in.txt"
run js/.build.ae
if [ "$(runs)" = 2 ] && grep -qx two "$W/js/dist/a.txt"; then pass "2. an input edit reruns"; else fail "2. runs=$(runs)"; show; fi
rm "$W/js/dist/b.txt"
run js/.build.ae
if [ "$(runs)" = 3 ] && [ -f "$W/js/dist/b.txt" ]; then pass "3. a file gone from a directory output reruns"; else fail "3. runs=$(runs)"; show; fi
js_node 'outputs("dist")'
run js/.build.ae
if [ "$(rc)" != 0 ] && said "needs inputs"; then pass "4. outputs without inputs fails, naming both"; else fail "4. rc=$(rc)"; show; fi

echo "inline"
echo alpha > "$W/inl/src.txt"
inl_node() {
cat > "$W/inl/.build.ae" <<AE
import bldr (inputs, outputs)
import std.io
import std.string
aeb(cap, io) {
    bldr.build() {
        fresh = bldr.up_to_date("upper") {
            inputs("src.txt")
            outputs("{target_dir}/up.txt")
        }
        if fresh == 0 {
            t, _ = io.read_file("${W}/inl/src.txt")
            _w = io.write_file("${W}/target/build/inl/up.txt", string.to_upper(t))
            _r = io.append_file("${W}/inl-runs.txt", "ran\n")
            $1
        }
    }
}
AE
}
inl_node 'bldr.mark_built("upper")'
iruns() { wc -l < "$W/inl-runs.txt" 2>/dev/null | tr -d ' ' || echo 0; }
run inl/.build.ae
run inl/.build.ae
if [ "$(rc)" = 0 ] && said "upper up to date" && [ "$(iruns)" = 1 ] && grep -qx ALPHA "$W/target/build/inl/up.txt"; then pass "5. ran once, then up to date"
else fail "5. iruns=$(iruns) rc=$(rc)"; show; fi
echo beta > "$W/inl/src.txt"
run inl/.build.ae
a=$(iruns)
inl_node 'bldr.mark_built("upper") // edited'
run inl/.build.ae
if [ "$a" = 2 ] && [ "$(iruns)" = 3 ]; then pass "6. input edit and build-file edit each rerun"; else fail "6. iruns=$a then $(iruns)"; show; fi
inl_node '// no mark_built'
run inl/.build.ae
run inl/.build.ae
if [ "$(iruns)" = 5 ]; then pass "7. without mark_built it reruns every time"; else fail "7. iruns=$(iruns)"; show; fi
cat > "$W/inl/.build.ae" <<'AE'
import bldr
aeb(cap) {
    bldr.build() {
        bldr.mark_built("nope")
    }
}
AE
run inl/.build.ae
if [ "$(rc)" != 0 ] && said "without bldr.up_to_date"; then pass "8. mark_built without up_to_date fails"; else fail "8. rc=$(rc)"; show; fi

echo "many inputs"
mkdir -p "$W/many/in"
for i in $(seq 29 -1 0); do echo "v$i" > "$W/many/in/f$(printf %02d "$i").txt"; done
cat > "$W/many/.build.ae" <<'AE'
import javascript
import bldr (step, inputs, outputs)
aeb(cap) {
    bldr.build() {
        javascript.build() {
            step("mkdir -p dist && cat in/*.txt > dist/all.txt && echo ran >> ../many-runs.txt")
            inputs("in/*.txt")
            outputs("dist")
        }
    }
}
AE
mruns() { wc -l < "$W/many-runs.txt" 2>/dev/null | tr -d ' ' || echo 0; }
run many/.build.ae
run many/.build.ae
missed=""
[ "$(mruns)" = 1 ] || missed="second run ran"
want=1
for f in 00 14 29; do
    echo edited >> "$W/many/in/f$f.txt"
    run many/.build.ae
    want=$((want + 1))
    [ "$(mruns)" = "$want" ] || { missed="$missed f$f"; want=$(mruns); }
done
if [ -z "$missed" ]; then pass "9. an edit to any of 30 inputs reruns"; else fail "9. not rerun:$missed"; show; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "declared-outputs-up-to-date: all passed"; exit 0; fi
echo "declared-outputs-up-to-date: $FAILURES failure(s)"; exit 1
