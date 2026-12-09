#!/usr/bin/env bash
# itests/test-up-to-date.sh — a test step whose build file declares
# inputs(...) is skipped while those inputs (and the step's own scripts,
# binary and command) are as they were when every test last passed. The
# skipped run records the counts the passing run recorded.
#
#   bash.test (scripts test_a.sh, test_b.sh; inputs("lib.sh")):
#   1. Runs, then a second run skips and still records 2 passed.
#   2. Editing the declared input reruns.
#   3. Editing a script reruns (the scripts are inputs without declaring).
#   4. A failing run is not remembered: reverting the failure reruns.
#   5. With no inputs(...) the tests run every time.
#   _run_project (javascript.test with a step):
#   6. Runs, then skips; an input edit reruns.
#   aether.program_test (inputs("data.txt")):
#   7. Runs, then skips; a data edit reruns; a test-source edit (a new
#      binary) reruns.
#   8. AEB_NO_UPTODATE=1 runs them all.
#   java.java_main (inputs("Main.java") only; skipped without javac):
#   9. Runs, then skips; editing Data.java, which is not declared, reruns it
#      anyway: the recompiled class is on the classpath the key covers.
#
# Usage: ./itests/test-up-to-date.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_testutd)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM
export AETHER_CACHE_DIR="$TMP/aecache"; mkdir -p "$AETHER_CACHE_DIR"

W="$TMP/w"
RUNS="$TMP/runs"
mkdir -p "$W/sh" "$W/js" "$W/ae"
( cd "$W" && git init -q . 2>/dev/null )

run() { rm -f "$RUNS"; touch "$RUNS"; ( cd "$W" && "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
said() { grep -qF "$1" "$TMP/out" || cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -qF "$1"; }
ran() { grep -c "^$1\$" "$RUNS"; }
show() { tail -12 "$TMP/out" | sed 's/^/        /'; }
passed_count() { sed -n 's/^passed=//p' "$(find "$W/target" -path "*$1*/.aeb_test_result" | head -1)" 2>/dev/null; }

# --- bash.test --------------------------------------------------------------
echo one > "$W/sh/lib.sh"
for t in a b; do
    printf '#!/usr/bin/env bash\necho %s >> "%s"\nexit 0\n' "$t" "$RUNS" > "$W/sh/test_$t.sh"
done
sh_node() {
cat > "$W/sh/.tests.ae" <<AE
import bash
import bldr (inputs)
aeb(cap) {
    bldr.build() {
        bash.test() {
            script("test_a.sh")
            script("test_b.sh")
            $1
        }
    }
}
AE
}
sh_node 'inputs("lib.sh")'

echo "bash.test"
run sh/.tests.ae
run sh/.tests.ae
if [ "$(rc)" = 0 ] && said "bash.test up to date (2 passed" && [ "$(ran a)" = 0 ] && [ "$(passed_count sh)" = 2 ]; then
    pass "1. ran, then up to date, still 2 passed"
else fail "1. rc=$(rc) a=$(ran a) passed=$(passed_count sh)"; show; fi

echo two > "$W/sh/lib.sh"
run sh/.tests.ae
if [ "$(ran a)" = 1 ] && [ "$(ran b)" = 1 ]; then pass "2. a declared-input edit reruns"; else fail "2. a=$(ran a)"; show; fi

printf '#!/usr/bin/env bash\necho b >> "%s"\nexit 0 # edited\n' "$RUNS" > "$W/sh/test_b.sh"
run sh/.tests.ae
if [ "$(ran b)" = 1 ]; then pass "3. a script edit reruns"; else fail "3. b=$(ran b)"; show; fi

cp "$W/sh/test_a.sh" "$TMP/test_a.ok"
printf '#!/usr/bin/env bash\necho a >> "%s"\nexit 1\n' "$RUNS" > "$W/sh/test_a.sh"
run sh/.tests.ae
r1=$(rc)
cp "$TMP/test_a.ok" "$W/sh/test_a.sh"
run sh/.tests.ae
if [ "$r1" != 0 ] && [ "$(rc)" = 0 ] && [ "$(ran a)" = 1 ]; then pass "4. a failure is not remembered: the revert reruns"
else fail "4. fail rc=$r1, then rc=$(rc) a=$(ran a)"; show; fi

sh_node ''
run sh/.tests.ae
run sh/.tests.ae
if [ "$(ran a)" = 1 ] && ! said "bash.test up to date"; then pass "5. no inputs(...): runs every time"; else fail "5. a=$(ran a)"; show; fi

# --- _run_project (javascript.test with a step) ---------------------------
echo one > "$W/js/in.txt"
cat > "$W/js/.tests.ae" <<AE
import javascript
import bldr (step, inputs)
aeb(cap) {
    bldr.build() {
        javascript.test() {
            step("cat in.txt > /dev/null && echo js >> '$RUNS'")
            inputs("in.txt")
        }
    }
}
AE
echo "_run_project"
run js/.tests.ae
run js/.tests.ae
a=$(ran js)
echo two > "$W/js/in.txt"
run js/.tests.ae
if [ "$a" = 0 ] && [ "$(ran js)" = 1 ] && [ "$(rc)" = 0 ]; then pass "6. up to date, then an input edit reruns"
else fail "6. second=$a third=$(ran js) rc=$(rc)"; show; fi

# --- aether.program_test --------------------------------------------------
echo seven > "$W/ae/data.txt"
ae_src() {
cat > "$W/ae/t_test.ae" <<AE
import std.io
main() {
    _a = io.append_file("$RUNS", "ae\n")
    _b = io.append_file("$RUNS", "$1")
    return 0
}
AE
}
ae_src ''
cat > "$W/ae/.tests.ae" <<'AE'
import aether
import bldr (inputs)
aeb(cap) {
    bldr.build() {
        aether.program_test() {
            source("t_test.ae")
            inputs("data.txt")
        }
    }
}
AE
echo "aether.program_test"
run ae/.tests.ae
run ae/.tests.ae
a=$(ran ae)
echo eight > "$W/ae/data.txt"
run ae/.tests.ae
b=$(ran ae)
ae_src 'second line\n'
run ae/.tests.ae
if [ "$a" = 0 ] && [ "$b" = 1 ] && [ "$(ran ae)" = 1 ] && [ "$(rc)" = 0 ]; then pass "7. up to date; a data edit and a source edit (a new binary) each rerun"
else fail "7. second=$a data=$b source=$(ran ae) rc=$(rc)"; show; fi

echo "AEB_NO_UPTODATE"
sh_node 'inputs("lib.sh")'
run sh/.tests.ae
export AEB_NO_UPTODATE=1
run js/.tests.ae
j=$(ran js)
run ae/.tests.ae
e=$(ran ae)
run sh/.tests.ae
unset AEB_NO_UPTODATE
if [ "$j" = 1 ] && [ "$e" = 1 ] && [ "$(ran a)" = 1 ]; then pass "8. AEB_NO_UPTODATE=1 runs them all"; else fail "8. js=$j ae=$e a=$(ran a)"; show; fi

echo "java.java_main"
if command -v javac >/dev/null 2>&1; then
    mkdir -p "$W/jv"
    printf 'public class Main { public static void main(String[] a) throws Exception { java.nio.file.Files.write(java.nio.file.Paths.get("%s"), ("jv" + Data.V + "\\n").getBytes(), java.nio.file.StandardOpenOption.APPEND); } }\n' "$RUNS" > "$W/jv/Main.java"
    echo 'public class Data { static int V = 1; }' > "$W/jv/Data.java"
    cat > "$W/jv/.tests.ae" <<'AE'
import java
import bldr (inputs)
aeb(cap) {
    bldr.build() {
        java.javac_test() { }
        java.java_main("Main") { inputs("Main.java") }
    }
}
AE
    run jv/.tests.ae
    a=$(ran jv1)
    run jv/.tests.ae
    b=$(ran jv1)
    u=no; said "java.java_main-Main up to date" && u=yes
    sed -i.bak 's/V = 1/V = 2/' "$W/jv/Data.java"
    run jv/.tests.ae
    if [ "$a" = 1 ] && [ "$b" = 0 ] && [ "$u" = yes ] && [ "$(ran jv2)" = 1 ]; then
        pass "9. up to date; a classpath change reruns"
    else fail "9. first=$a second=$b ($u) after=$(ran jv2) rc=$(rc)"; show; fi
else
    echo "  SKIP: 9. no javac"
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "test-up-to-date: all passed"; exit 0; fi
echo "test-up-to-date: $FAILURES failure(s)"; exit 1
