#!/usr/bin/env bash
# itests/sdk-up-to-date.sh — c, cpp and zig builders skip a step whose
# command, inputs and outputs are as the last successful run left them
# (bldr._uptodate_*, the check sh.task uses).
#
#   c (a c.compile node, and a c.program that links its objects):
#   1. A second run says both are up to date, and the binary still runs.
#   2. Editing a header under the program's dir relinks the program only.
#   3. Changing a cflag in the build file reruns the program.
#   4. Editing the dependency's source recompiles it, and the program relinks
#      (the dep's stamp is in the program's key), printing the new value.
#   5. A deleted binary is rebuilt.
#   cpp: 6. up to date on a second run; 7. a header edit rebuilds.
#   zig (SKIP without zig): 8. up to date on a second run; 9. a .zig edit
#   rebuilds.
#   dart (SKIP without dart): 10. up to date on a second run; 11. a .dart
#   edit rebuilds.
#
# Usage: ./itests/sdk-up-to-date.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_sdkutd)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/clib" "$W/capp/inc" "$W/cxx" "$W/zg/src" "$W/dt/bin"
( cd "$W" && git init -q . 2>/dev/null )

value() { printf 'int lib_value(void) { return %s; }\n' "$1" > "$W/clib/lib.c"; }
value 1
cat > "$W/clib/.build.ae" <<'AE'
import c
aeb(cap) {
    bldr.build() {
        c.compile() {
            sources("lib.c")
        }
    }
}
AE
printf '#define GREETING "v"\n' > "$W/capp/inc/greet.h"
cat > "$W/capp/main.c" <<'EOF'
#include <stdio.h>
#include "inc/greet.h"
int lib_value(void);
int main(void) { printf("%s%d\n", GREETING, lib_value()); return 0; }
EOF
capp_node() {
cat > "$W/capp/.build.ae" <<AE
import c
aeb(cap) {
    bldr.build() {
        dep("clib")
        c.program() {
            sources("main.c")
            output_file("app")
            cflag("$1")
        }
    }
}
AE
}
capp_node "-O0"

run() { ( cd "$W" && "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
said() { grep -q "$1" "$TMP/out" || cat "$W"/target/.aeb/logs/*.log 2>/dev/null | grep -q "$1"; }
show() { tail -10 "$TMP/out" | sed 's/^/        /'; }
APP="$W/target/build/capp/bin/app"

echo "c"
run capp/.build.ae
if [ "$(rc)" = 0 ] && [ "$("$APP")" = "v1" ]; then pass "cold build runs: v1"; else fail "cold build: exit $(rc)"; show; fi
run capp/.build.ae
if said "c.compile up to date" && said "c.program-app up to date" && [ "$("$APP")" = "v1" ]; then pass "1. second run: both up to date"
else fail "1. second run did not skip"; show; fi

printf '#define GREETING "w"\n' > "$W/capp/inc/greet.h"
run capp/.build.ae
if said "c.compile up to date" && ! said "c.program-app up to date" && [ "$("$APP")" = "w1" ]; then pass "2. header edit relinks the program only"
else fail "2. header edit: $("$APP" 2>&1)"; show; fi

capp_node "-O1"
run capp/.build.ae
if ! said "c.program-app up to date" && [ "$(rc)" = 0 ]; then pass "3. a changed cflag reruns"; else fail "3. cflag change skipped"; show; fi

value 2
run capp/.build.ae
if ! said "c.compile up to date" && ! said "c.program-app up to date" && [ "$("$APP")" = "w2" ]; then pass "4. dep source edit: dep recompiles, program relinks"
else fail "4. dep edit: $("$APP" 2>&1)"; show; fi

rm -f "$APP"
run capp/.build.ae
if [ -x "$APP" ] && [ "$("$APP")" = "w2" ]; then pass "5. a deleted binary is rebuilt"; else fail "5. binary not rebuilt"; show; fi

echo "cpp"
printf '#pragma once\n#define N 3\n' > "$W/cxx/n.hpp"
printf '#include <cstdio>\n#include "n.hpp"\nint main() { std::printf("%%d\\n", N); return 0; }\n' > "$W/cxx/main.cpp"
cat > "$W/cxx/.build.ae" <<'AE'
import cpp
aeb(cap) {
    bldr.build() {
        cpp.program() {
            source("main.cpp")
            output("nn")
        }
    }
}
AE
run cxx/.build.ae
run cxx/.build.ae
if said "cpp.program up to date" && [ "$("$W/target/build/cxx/nn")" = "3" ]; then pass "6. second run up to date"; else fail "6. cpp did not skip"; show; fi
printf '#pragma once\n#define N 4\n' > "$W/cxx/n.hpp"
run cxx/.build.ae
if ! said "cpp.program up to date" && [ "$("$W/target/build/cxx/nn")" = "4" ]; then pass "7. header edit rebuilds"; else fail "7. cpp header edit"; show; fi

echo "zig"
if ! command -v zig >/dev/null 2>&1; then echo "SKIP 8-9: no zig on PATH"; else
cat > "$W/zg/build.zig" <<'EOF'
const std = @import("std");
pub fn build(b: *std.Build) void {
    const exe = b.addExecutable(.{
        .name = "zz",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = b.graph.host,
        }),
    });
    b.installArtifact(exe);
}
EOF
zmain() { printf 'const std = @import("std");\npub fn main() void {\n    std.debug.print("%s\\n", .{});\n}\n' "$1" > "$W/zg/src/main.zig"; }
zmain z1
cat > "$W/zg/.build.ae" <<'AE'
import zig
aeb(cap) {
    bldr.build() {
        zig.build_pkg() {
            output("zz")
        }
    }
}
AE
run zg/.build.ae
if [ "$(rc)" != 0 ]; then echo "SKIP 8-9: this zig cannot build the fixture"; show; else
run zg/.build.ae
if said "zig.build_pkg up to date"; then pass "8. second run up to date"; else fail "8. zig did not skip"; show; fi
zmain z2
run zg/.build.ae
if ! said "zig.build_pkg up to date" && [ "$("$W/zg/zig-out/bin/zz" 2>&1)" = "z2" ]; then pass "9. a .zig edit rebuilds"; else fail "9. zig edit"; show; fi
fi
fi

echo "dart"
if ! command -v dart >/dev/null 2>&1; then echo "SKIP 10-11: no dart on PATH"; else
printf 'name: dt\nenvironment:\n  sdk: ">=3.0.0 <4.0.0"\n' > "$W/dt/pubspec.yaml"
dmain() { printf 'void main() { print("%s"); }\n' "$1" > "$W/dt/bin/main.dart"; }
dmain d1
cat > "$W/dt/.build.ae" <<'AE'
import dart
aeb(cap) {
    bldr.build() {
        dart.compile() {
        }
    }
}
AE
run dt/.build.ae
if [ "$(rc)" != 0 ]; then echo "SKIP 10-11: this dart cannot build the fixture"; show; else
run dt/.build.ae
if said "dart.compile up to date" && [ "$("$W/target/build/dt/main")" = "d1" ]; then pass "10. second run up to date"; else fail "10. dart did not skip"; show; fi
dmain d2
run dt/.build.ae
if ! said "dart.compile up to date" && [ "$("$W/target/build/dt/main")" = "d2" ]; then pass "11. a .dart edit rebuilds"; else fail "11. dart edit"; show; fi
fi
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "sdk-up-to-date: all passed"; exit 0; fi
echo "sdk-up-to-date: $FAILURES failure(s)"; exit 1
