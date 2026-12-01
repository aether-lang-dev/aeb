#!/usr/bin/env bash
# itests/graph-views.sh — `aeb explain`, `aeb deps`, `aeb rdeps`, and the
# refusal of an option aeb does not know.
#
# For someone new to a repo the first questions about a build file are "what
# does this do" and "what breaks if I change it". `aeb query 'rdeps(x)'`
# answered the second but was hard to find; `explain` answers the first from
# the file's text and the graph: type, what it says it is for (meta.desc),
# the builders it runs, whether it runs commands of its own, its deps and
# dependents, and the package coordinates it resolves at build time.
#
# Before this, an option aeb-main did not know fell through to the whole-tree
# scan that its modal options use, so a mistyped `aeb --rdep x` BUILT THE
# WHOLE TREE. It is now exit 2, naming the option, with nothing built.
#
# Usage: AETHER=/path/to/ae ./itests/graph-views.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_views)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# c -> b -> a. a declares os and runs a command of its own; b says what it
# is for and names a Maven coordinate (a package, not a node).
W="$TMP/w"
mkdir -p "$W/.aeb" "$W/a" "$W/b" "$W/c"
( cd "$W" && git init -q . 2>/dev/null )
cat > "$W/a/.build.ae" <<'AE'
import bldr
import std.os
aeb(cap, os) {
    bldr.build() {
        rc = os.system("true")
    }
}
AE
cat > "$W/b/.build.ae" <<'AE'
import bldr
import bldr (dep)
import meta
import meta (desc)
aeb(cap) {
    bldr.build() {
        desc("the b library")
        dep("a/.build.ae")
        dep("maven:org.example:thing:1.0")
    }
}
AE
cat > "$W/c/.tests.ae" <<'AE'
import bldr
import bldr (dep)
aeb(cap) { bldr.build() { dep("b/.build.ae") } }
AE

run() { ( cd "$W" && "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
has() { grep -qF -- "$1" "$TMP/out"; }
show() { sed 's/^/        /' "$TMP/out" | grep -v 'W1001\|-->\|^ *[0-9]* |\|^ *|' | tail -20; }

echo "explain"
run explain b/.build.ae
if [ "$(cat "$TMP/rc")" = 0 ] && has "type        build" && has "says        the b library" \
   && has "deps        1 direct, 1 in all" && has "dependents  1 direct, 1 in all" \
   && has "maven  org.example:thing:1.0" && has "c/.tests.ae"; then
    pass "explain b: type, desc, deps, dependents, package"
else fail "explain b"; show; fi

run explain a
if has "a/.build.ae" && has "declares    os" && has "runs its own" && has "line 5" && has "dependents  1 direct, 2 in all"; then
    pass "explain a (a directory): declares os, runs its own command, two dependents in all"
else fail "explain a"; show; fi

echo "deps / rdeps"
run rdeps a/.build.ae
if [ "$(cat "$TMP/rc")" = 0 ] && has "b/.build.ae" && has "c/.tests.ae"; then
    pass "rdeps a: b and c"
else fail "rdeps a"; show; fi

run deps c/.tests.ae
if has "a/.build.ae" && has "b/.build.ae"; then pass "deps c: a and b"; else fail "deps c"; show; fi

run --rdeps a/.build.ae
if has "c/.tests.ae"; then pass "--rdeps spelling"; else fail "--rdeps spelling"; show; fi

echo "an unknown option"
rm -rf "$W/target"
run --rdep a/.build.ae
if [ "$(cat "$TMP/rc")" = 2 ] && has "unknown option --rdep"; then
    pass "--rdep: exit 2, named"
else fail "--rdep: exit $(cat "$TMP/rc")"; show; fi
if [ ! -d "$W/target/.aeb/logs" ]; then pass "nothing was built"; else fail "--rdep built nodes"; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "graph-views: all passed"; exit 0; fi
echo "graph-views: $FAILURES failure(s)"; exit 1
