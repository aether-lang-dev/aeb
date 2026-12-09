#!/usr/bin/env bash
# itests/c-uptodate-key-inputs.sh — c.program's up-to-date key holds every
# input it names, so a change to any of them relinks.
#
# Found building sae on cachyos (2026-12-09): sae-driver was reported up to
# date after its imported Aether modules changed. The key's input list went
# through bldr._sort_unique_lines, whose insertion sort moved lines with
# strarr.get/set and read freed strings after its second move: the list came
# back with lines lost and others repeated, so the key hashed a few of the
# step's inputs. On Linux the freed memory still read as other paths, and an
# edit to a dropped file was skipped as up to date; on macOS a lost line read
# as "" (the node's dir), the key could not be formed, and the step ran every
# time, so no stamp was ever written. Same list, every builder on the
# up-to-date skip (sh.task, c, cpp, zig, dart, moonbit).
#
# The program here has more inputs than that sort survived, in reverse
# order: C sources z..v, an Aether source importing four project modules,
# and a C source reached through a symlinked sibling directory (sae's
# aether-ui -> ../aether-ui) that includes a header beside it.
#
#   1. Cold build prints the values.
#   2. A second run is up to date (on macOS the key was never formed).
#   3. Editing one imported module relinks, printing its new value.
#   4. Editing one C source relinks.
#   5. Editing a header beside a source in the symlinked directory relinks
#      (`**/*.h` walks the node's dir and does not follow the symlink).
#   6. Then it is up to date again.
#
# Usage: AEB=/path/to/aeb ./itests/c-uptodate-key-inputs.sh
# Needs `ae` on PATH (libaether + headers). Exit: 0 if every assertion passed.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_cutd)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM
export AETHER_CACHE_DIR="$TMP/aecache"; mkdir -p "$AETHER_CACHE_DIR"

W="$TMP/w"
APP="$W/app"
SIB="$W/sibling"
mkdir -p "$APP/src" "$APP/m1" "$APP/m2" "$APP/m3" "$APP/m4" "$SIB/backend"
ln -s ../sibling "$APP/sib"

for f in z y x w v; do
    printf 'int c_%s(void) { return 1; }\n' "$f" > "$APP/$f.c"
done
cat > "$APP/main.c" <<'EOF'
#include <stdio.h>
int lib_value(void);
int sib_value(void);
int c_z(void); int c_y(void); int c_x(void); int c_w(void); int c_v(void);
int main(void) {
    printf("%d %d %d\n", lib_value(), sib_value(), c_z() + c_y() + c_x() + c_w() + c_v());
    return 0;
}
EOF
cat > "$APP/src/app.ae" <<'EOF'
import m4
import m3
import m2
import m1
@c_callback
lib_value() -> int { return m1.v() + m2.v() + m3.v() + m4.v() }
EOF
module() { printf 'exports (v)\nv() -> int { return %s }\n' "$2" > "$APP/$1/module.ae"; }
module m1 1; module m2 10; module m3 100; module m4 1000
printf '#define SIB_VALUE 7\n' > "$SIB/backend/sib.h"
cat > "$SIB/backend/sib.c" <<'EOF'
#include "sib.h"
int sib_value(void) { return SIB_VALUE; }
EOF
cat > "$APP/.build.ae" <<'AE'
import c
aeb(cap) {
    bldr.build() {
        c.program() {
            sources("z.c y.c x.c w.c v.c main.c")
            sources("sib/backend/sib.c")
            aether_source("src/app.ae")
            output_file("prog")
        }
    }
}
AE

run() { ( cd "$APP" && "$AEB" .build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
uptodate() { grep -q '\[up-to-date\]' "$TMP/out"; }
show() { tail -12 "$TMP/out" | sed 's/^/        /'; }
prog() { "$APP/target/build/bin/prog" 2>/dev/null; }

echo "c.program up-to-date key inputs"

run
if [ "$(cat "$TMP/rc")" = 0 ] && [ "$(prog)" = "1111 7 5" ]; then pass "cold build prints 1111 7 5"
else fail "cold build (rc $(cat "$TMP/rc"), got '$(prog)')"; show; fi

run
if uptodate && [ "$(prog)" = "1111 7 5" ]; then pass "a second run is up to date"
else fail "a second run with nothing changed was not up to date"; show; fi

sleep 1
module m3 300
run
if ! uptodate && [ "$(prog)" = "1311 7 5" ]; then pass "editing an imported module relinks"
else fail "an imported module edit kept a stale binary (got '$(prog)', want '1311 7 5')"; show; fi

printf 'int c_x(void) { return 2; }\n' > "$APP/x.c"
run
if ! uptodate && [ "$(prog)" = "1311 7 6" ]; then pass "editing a C source relinks"
else fail "a C source edit kept a stale binary (got '$(prog)', want '1311 7 6')"; show; fi

printf '#define SIB_VALUE 9\n' > "$SIB/backend/sib.h"
run
if ! uptodate && [ "$(prog)" = "1311 9 6" ]; then pass "editing a header beside a source in a symlinked dir relinks"
else fail "a header edit through a symlinked dir kept a stale binary (got '$(prog)', want '1311 9 6')"; show; fi

run
if uptodate; then pass "then up to date again"
else fail "not up to date after the rebuild"; show; fi

if [ "$FAILURES" -eq 0 ]; then echo "c-uptodate-key-inputs: all passed"; exit 0; fi
echo "c-uptodate-key-inputs: $FAILURES failed"
exit 1
