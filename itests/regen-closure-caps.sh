#!/usr/bin/env bash
# itests/regen-closure-caps.sh — regen() works out a module's --with caps
# from its whole import closure, as aetherc's --emit=lib gate does.
#
#   uses.ae imports shared.envy (a project module from the repo root), and
#   envy imports std.os. Neither regen("uses.ae") nor the envy module aeb
#   regenerates on its own (because uses.ae imports it) declares a cap.
#   1. The build passes: uses.ae gets --with=os through envy, and envy gets
#      it from its own import.
#   2. regen_with(...) still wins: declaring "fs" for uses.ae is passed as
#      is, and aetherc's refusal names the missing os.
#
# Usage: ./itests/regen-closure-caps.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

if ! command -v ae >/dev/null 2>&1; then echo "SKIP: no ae on PATH"; exit 0; fi
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_regencaps)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/rg" "$W/shared/envy"
( cd "$W" && git init -q . 2>/dev/null )
printf '[package]\nname = "w"\n' > "$W/aether.toml"

cat > "$W/shared/envy/module.ae" <<'AE'
import std.os
home() -> string {
    return os.getenv("HOME")
}
AE
cat > "$W/rg/uses.ae" <<'AE'
import shared.envy
where() -> string {
    return envy.home()
}
AE
printf 'main() {\n    println("rg ok")\n}\n' > "$W/rg/main.ae"
node() {
cat > "$W/rg/.build.ae" <<AE
import aether
aeb(cap) {
    bldr.build() {
        aether.program() {
            source("main.ae")
            output("rg")
            $1
        }
    }
}
AE
}

run() { ( cd "$W" && "$AEB" rg/.build.ae ) > "$TMP/out" 2>&1; }
show() { tail -8 "$TMP/out" | sed 's/^/        /'; cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -i 'error\|with' | head -6 | sed 's/^/        /'; }

echo "1. caps from the import closure"
node 'regen("uses.ae")'
if run; then pass "uses.ae and envy regenerated with os"; else fail "regen without declared caps failed"; show; fi

echo "2. regen_with is passed as declared"
rm -rf "$W/target"
node 'regen_with("uses.ae", "fs")'
if run; then fail "regen_with(\"fs\") should not have granted os"
elif grep -q 'std.os' "$TMP/out" || cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -q 'std.os'; then pass "aetherc refused, naming std.os"
else fail "failed, but not on the os gate"; show; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "regen-closure-caps: all passed"; exit 0; fi
echo "regen-closure-caps: $FAILURES failure(s)"; exit 1
