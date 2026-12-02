#!/usr/bin/env bash
# itests/sealed-build-files.sh — a build file reaches only what it declares.
#
# transform-ae puts `seal except <names>` (Aether's scope directive) at the top
# of every function body of a node: the entrypoint and any helper beside it.
# The names admitted are the modules and names the file imports, except a
# std module with ambient authority (os, fs, io, net, ...), which the node
# must declare in its entrypoint: aeb(cap, os) { ... }. So a build file that
# shells out says so on its first line, and one that does not cannot.
#
#   1. os.system with os undeclared: the build fails (E0304), and aeb-link
#      names the fix, aeb(cap, os).
#   2. The same node declaring aeb(cap, os): builds and runs the command.
#   3. A helper function beside the entrypoint is sealed too.
#   4. `import std.os (system)` (a bare name from a sealed module) stays sealed.
#   5. A declared name no import supplies (a typo) is refused by name.
#   6. Pure std modules (string, path) need no declaration; the file's own
#      constants are admitted.
#   7. A legacy main() node cannot declare, so it is sealed too.
#   8. aeb explain shows what a node declares.
#   9. A one-line node (`aeb(cap) { bldr.build() { ... } }`) is sealed too.
#  10. When the toolchain takes `#line` (aether 0.962.0 or later), the error in
#      case 1 names the user's file and line, app/.build.ae:5, not a line of
#      the generated copy under target/_aeb/. SKIPs on an older toolchain.
#
# Usage: AETHER=/path/to/ae ./itests/sealed-build-files.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_sealed)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/.aeb" "$W/app"
( cd "$W" && git init -q . 2>/dev/null )
MARK="$TMP/ran"

write() { cat > "$W/app/.build.ae"; }
run() { rm -f "$MARK"; ( cd "$W" && "$AEB" app/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
has() { grep -qF -- "$1" "$TMP/out"; }
show() { grep -v 'W1001\|^ *[0-9]* |\|^ *|\|Type checking' "$TMP/out" | sed 's/^/        /' | tail -12; }

echo "1. os undeclared"
write <<AE
import bldr
import std.os
aeb(cap) {
    bldr.build() {
        _r = os.system("touch $MARK")
    }
}
AE
run
if [ "$(rc)" != 0 ] && has "E0304" && has "aeb(cap, os)"; then pass "refused, E0304, the fix named"
else fail "undeclared os: exit $(rc)"; show; fi
if [ ! -f "$MARK" ]; then pass "the command did not run"; else fail "the command ran"; fi

echo "2. os declared"
write <<AE
import bldr
import std.os
aeb(cap, os) {
    bldr.build() {
        _r = os.system("touch $MARK")
    }
}
AE
run
if [ "$(rc)" = 0 ] && [ -f "$MARK" ]; then pass "builds, and the command ran"
else fail "declared os: exit $(rc)"; show; fi

echo "3. a helper beside the entrypoint"
write <<AE
import bldr
import std.os
run_it(c: string) {
    _r = os.system(c)
}
aeb(cap) {
    bldr.build() {
        run_it("touch $MARK")
    }
}
AE
run
if [ "$(rc)" != 0 ] && has "E0304" && [ ! -f "$MARK" ]; then pass "the helper is sealed"
else fail "helper: exit $(rc)"; show; fi

echo "4. a bare name from a sealed module"
write <<AE
import bldr
import std.os (system)
aeb(cap) {
    bldr.build() {
        _r = system("touch $MARK")
    }
}
AE
run
if [ "$(rc)" != 0 ] && [ ! -f "$MARK" ]; then pass "system() stays sealed"
else fail "bare system: exit $(rc)"; show; fi

echo "5. a declared name nothing supplies"
write <<'AE'
import bldr
import std.os
aeb(cap, sos) {
    bldr.build() { }
}
AE
run
if [ "$(rc)" != 0 ] && has "declares sos"; then pass "the typo is named"
else fail "typo: exit $(rc)"; show; fi

echo "6. pure std modules need no declaration"
write <<'AE'
import bldr
import std.string
import std.path
aeb(cap) {
    bldr.build() {
        p = path.join("a", string.concat("b", "c"))
        println("joined ${p}")
    }
}
AE
run
if [ "$(rc)" = 0 ]; then pass "string and path admitted"; else fail "pure std: exit $(rc)"; show; fi

echo "6b. the file's own constants are admitted"
write <<'AE'
import bldr
const GREETING = "hello"
aeb(cap) {
    bldr.build() {
        println("${GREETING}")
    }
}
AE
run
if [ "$(rc)" = 0 ]; then pass "a const is the file's own name"; else fail "const: exit $(rc)"; show; fi

echo "7. a legacy main() node is sealed too"
write <<AE
import bldr
import std.os
main() {
    bldr.build() {
        _r = os.system("touch $MARK")
    }
}
AE
run
if [ "$(rc)" != 0 ] && has "aeb(cap, os)" && [ ! -f "$MARK" ]; then pass "refused, pointing at aeb(cap, os)"
else fail "legacy main: exit $(rc)"; show; fi

echo "8. explain shows the declaration"
write <<'AE'
import bldr
import std.os
import std.io
aeb(cap, os, io) {
    bldr.build() { }
}
AE
( cd "$W" && "$AEB" explain app ) > "$TMP/out" 2>&1
if has "declares    os, io"; then pass "explain: declares os, io"; else fail "explain"; show; fi

echo "9. a one-line node"
echo "import bldr
import std.os
aeb(cap) { bldr.build() { _r = os.system(\"touch $MARK\") } }" > "$W/app/.build.ae"
run
if [ "$(rc)" != 0 ] && has "E0304" && [ ! -f "$MARK" ]; then pass "the one-liner is sealed"
else fail "one-liner: exit $(rc)"; show; fi

echo "10. errors name the user's line"
AE_BIN="${AETHER:-ae}"
AETHERC="$("$AE_BIN" --version 2>/dev/null | sed -n 's/^aetherc:[[:space:]]*//p' | sed -n 1p)"; AETHERC="${AETHERC% (*}"
printf '#line 7 "p.ae"\nmain() {\n}\n' > "$TMP/probe.ae"
if [ -x "$AETHERC" ] && "$AETHERC" "$TMP/probe.ae" "$TMP/probe.c" >/dev/null 2>&1; then
    write <<AE
import bldr
import std.os
aeb(cap) {
    bldr.build() {
        _r = os.system("touch $MARK")
    }
}
AE
    run
    if has "--> app/.build.ae:5:" && ! grep -q -- "--> .*target/_aeb" "$TMP/out"; then pass "E0304 at app/.build.ae:5"
    else fail "the error does not name app/.build.ae:5"; show; fi
else
    echo "  SKIP: this aetherc does not take #line"
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "sealed-build-files: all passed"; exit 0; fi
echo "sealed-build-files: $FAILURES failure(s)"; exit 1
