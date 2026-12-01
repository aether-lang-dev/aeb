#!/usr/bin/env bash
# itests/frontend-cache-invalidates.sh — aeb-link reuses the C it generated
# from a build file (and the orchestrator binary linked from it) only while
# nothing the compiler read has changed.
#
# aeb-link used to run transform-ae and aetherc on every build file on every
# run, ~0.2 s a file; a 26-node no-op spent ~6 s before a node ran. It now
# keeps a key per file over aetherc's own --emit-deps manifest (tools/aebfe):
# the content of every file the compiler read, and the absence of every path
# it looked in and found nothing. The danger is a stale reuse that reads
# green, so this test is about the invalidations:
#
#   1. First build: nothing to reuse; the node's output is "one".
#   2. Second build, nothing changed: all three build files and the linked
#      orchestrator are reused.
#   3. A module the node imports (shared/msg.ae, a repo-root import) is
#      edited: that node is compiled again and its output follows.
#   4. A file appears where aetherc looked first and found nothing
#      (shared/msg/module.ae, which outranks shared/msg.ae): it shadows the
#      module, so the node is compiled again and uses it.
#   5. An aeb SDK module (lib/bldr, on a COPY of aeb's tree) is edited:
#      no build file is reused.
#   6. A node edited into one that does not compile fails the build, and
#      fixed again builds with the fix (no last-good C is reused).
#   7. AEB_NO_FE_CACHE=1 reuses nothing and leaves no keys behind, so the
#      next run compiles everything and the one after reuses again.
#
# Usage: AETHER=/path/to/ae ./itests/frontend-cache-invalidates.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AETHER="${AETHER:-ae}"
export AETHER
if ! command -v "$AETHER" >/dev/null 2>&1; then echo "error: '$AETHER' not found (set \$AETHER)" >&2; exit 1; fi

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_fecache)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# A copy of aeb, so step 5 can edit an SDK module without touching the checkout.
HOME_COPY="$TMP/aeb"
mkdir -p "$HOME_COPY/tools"
cp "$REPO_ROOT/aeb" "$HOME_COPY/aeb"
cp -R "$REPO_ROOT/lib" "$HOME_COPY/lib"
( cd "$REPO_ROOT/tools" && for e in *; do
    if [ -d "$e" ]; then cp -R "$e" "$HOME_COPY/tools/$e"
    else case "$e" in *.ae|*.sh|*.py) cp "$e" "$HOME_COPY/tools/$e" ;; esac
    fi
  done )
for f in AETHER_PIN AETHER_FETCH ZIG_REF VERSION; do
    [ -f "$REPO_ROOT/$f" ] && cp "$REPO_ROOT/$f" "$HOME_COPY/$f"
done
unset AEB_HOME AEB_NO_FE_CACHE
AEB="$HOME_COPY/aeb"

# Three build files: app imports a repo-root module and writes what it says.
PROJ="$TMP/proj"
mkdir -p "$PROJ/.aeb" "$PROJ/shared" "$PROJ/app" "$PROJ/other"
( cd "$PROJ" && git init -q . 2>/dev/null )
msg() { printf 'text() {\n    return "%s"\n}\n' "$2" > "$PROJ/$1"; }
msg shared/msg.ae one
write_app() {
    cat > "$PROJ/app/.build.ae" <<EOF
import bldr
import std.io
import std.string
import shared.msg
aeb(cap, io) {
    bldr.build() {
        _w = io.write_file("out.txt", string.concat(msg.text(), "$1"))
    }
}
EOF
}
write_app ""
printf 'import bldr\nmain() { bldr.build() { } }\n' > "$PROJ/other/.build.ae"
printf 'import bldr\nimport bldr (dep)\nmain() { bldr.build() { dep("app/.build.ae") dep("other/.build.ae") } }\n' > "$PROJ/.all.ae"

RC=0
build() { ( cd "$PROJ" && "$AEB" .all.ae ) > "$TMP/build.log" 2>&1; RC=$?; }
out() { cat "$PROJ/out.txt" 2>/dev/null; }
reused() { grep -o 'reused the compiled form of [0-9]* of [0-9]* build files[a-z ]*' "$TMP/build.log" | sed 's/ *$//'; }
check() { # check <what> <expected out> <expected reuse ("" = no reuse line)>
    if [ "$RC" -ne 0 ]; then fail "$1: build exited $RC"; tail -20 "$TMP/build.log"; return; fi
    if [ "$(out)" = "$2" ]; then pass "$1: output is '$2'"; else fail "$1: output is '$(out)', expected '$2'"; fi
    got="$(reused)"
    if [ "$got" = "$3" ]; then pass "$1: ${3:-nothing reused}"
    else fail "$1: reuse was '${got:-none}', expected '${3:-none}'"; fi
}

echo "1. first build"
build; check "first build" one ""

echo "2. nothing changed"
build; check "no change" one "reused the compiled form of 3 of 3 build files and the linked orchestrator"

echo "3. an imported module is edited"
msg shared/msg.ae two
build; check "import edited" two "reused the compiled form of 2 of 3 build files"

echo "4. a file appears that shadows the import"
mkdir -p "$PROJ/shared/msg"; msg shared/msg/module.ae three
build; check "shadowed" three "reused the compiled form of 2 of 3 build files"
build; check "shadowed, again" three "reused the compiled form of 3 of 3 build files and the linked orchestrator"

echo "5. an aeb SDK module is edited (on the copy)"
printf '\n// frontend-cache-invalidates: an edit\n' >> "$HOME_COPY/lib/bldr/module.ae"
build
if [ "$RC" -ne 0 ]; then fail "SDK edited: build exited $RC"; tail -20 "$TMP/build.log"
elif reused | grep -q 'of [1-9][0-9]* of'; then fail "SDK edited: reused a compiled build file ($(reused))"
else pass "SDK edited: no build file reused"; fi

echo "6. a node that no longer compiles, then fixed"
sed -i.bak 's/msg.text()/msg.no_such_function()/' "$PROJ/app/.build.ae"
build
if [ "$RC" -ne 0 ]; then pass "broken node fails the build"; else fail "broken node built (exit 0): last good C reused?"; fi
write_app "!"
build; check "fixed node" "three!" "reused the compiled form of 2 of 3 build files"

echo "7. AEB_NO_FE_CACHE=1"
( cd "$PROJ" && AEB_NO_FE_CACHE=1 "$AEB" .all.ae ) > "$TMP/build.log" 2>&1; RC=$?
check "cache off" "three!" ""
build; check "after cache off" "three!" ""
build; check "and then" "three!" "reused the compiled form of 3 of 3 build files and the linked orchestrator"

echo
if [ "$FAILURES" -eq 0 ]; then echo "frontend-cache-invalidates: all passed"; exit 0; fi
echo "frontend-cache-invalidates: $FAILURES failure(s)"; exit 1
