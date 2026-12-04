#!/usr/bin/env bash
# itests/aether-package-deps.sh — a project's Aether packages (`ae add`, written
# into aether.toml's [dependencies]) are on the module path of every aetherc
# compile aeb makes for it, not only of `ae build`.
#
# aetherc does not read aether.toml, and its own installed-package probe takes
# the first import segment as the package's directory name. A package whose
# module root differs from its repo name (aether-extra-cryptography: `modules =
# "extra"`) is found only through the dependency chain `ae` resolves, so aeb
# asks `ae lib-path` and appends what it prints to AEB_PROGRAM_LIB.
#
# The package here is a fake, installed under a temporary HOME: repo "fakepkg",
# module root "fake". No network.
#
#   1. The manual aetherc + gcc path (link_flag) compiles `import fake.greet`.
#   2. regen() of a module that imports the package compiles it (--emit=lib).
#   3. Editing the package reaches the next build (the cache key hashes it).
#   4. A project without [dependencies] is untouched (no `ae lib-path`).
#   5. A declared package that is not installed stops the build, naming it
#      (fail closed: not a later "unresolved import").
#
# Usage: ./itests/aether-package-deps.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

if ! command -v ae >/dev/null 2>&1; then echo "SKIP: no ae on PATH"; exit 0; fi
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_pkgdeps)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# ae finds its toolchain from AETHER_HOME, else beside its own binary; keep
# that while HOME moves, so only the packages dir is the fake one.
AE_ROOT="${AETHER_HOME:-}"
if [ -z "$AE_ROOT" ]; then AE_ROOT="$(cd "$(dirname "$(command -v ae)")/.." && pwd)"; fi

FH="$TMP/home"
PKG="$FH/.aether/packages/example.com/me/fakepkg"
mkdir -p "$PKG/fake/greet"
printf '[package]\nname = "fakepkg"\nmodules = "fake"\n' > "$PKG/aether.toml"
greet() { printf 'exports(hello)\nhello() -> string {\n    return "%s"\n}\n' "$1" > "$PKG/fake/greet/module.ae"; }
greet "hello from fakepkg"

W="$TMP/w"
mkdir -p "$W/app" "$W/rg" "$W/plain"
( cd "$W" && git init -q . 2>/dev/null )
printf '[package]\nname = "w"\n\n[dependencies]\n"example.com/me/fakepkg" = "v0.0.1"\n' > "$W/aether.toml"

cat > "$W/app/main.ae" <<'AE'
import fake.greet
main() {
    println(greet.hello())
}
AE
cat > "$W/app/.build.ae" <<'AE'
import aether
aeb(cap) {
    bldr.build() {
        aether.program() {
            source("main.ae")
            output("app")
            link_flag("-lm")
        }
    }
}
AE
cat > "$W/rg/uses.ae" <<'AE'
import fake.greet
shout() -> string {
    return greet.hello()
}
AE
printf 'main() {\n    println("rg ok")\n}\n' > "$W/rg/main.ae"
cat > "$W/rg/.build.ae" <<'AE'
import aether
aeb(cap) {
    bldr.build() {
        aether.program() {
            source("main.ae")
            output("rg")
            regen("uses.ae")
        }
    }
}
AE

run() { ( cd "$W" && HOME="$FH" AETHER_HOME="$AE_ROOT" "$AEB" "$@" ) > "$TMP/out" 2>&1; }
show() { tail -8 "$TMP/out" | sed 's/^/        /'; for f in "$W"/target/.aeb/logs/*.log; do grep -h 'error\|Error' "$f" 2>/dev/null | head -3 | sed 's/^/        /'; done; }

echo "1. manual aetherc path"
if run app/.build.ae && [ "$("$W/target/build/app/bin/app")" = "hello from fakepkg" ]; then pass "import fake.greet compiled and ran"
else fail "manual path did not find the package"; show; fi

echo "2. regen of a module importing the package"
if run rg/.build.ae; then pass "regen compiled uses.ae"; else fail "regen did not find the package"; show; fi

echo "3. editing the package reaches the next build"
greet "hello again"
if run app/.build.ae && [ "$("$W/target/build/app/bin/app")" = "hello again" ]; then pass "rebuilt with the edited package"
else fail "stale: $("$W/target/build/app/bin/app" 2>&1)"; show; fi

echo "4. no [dependencies]: nothing appended"
P="$TMP/plain"
mkdir -p "$P/x"
( cd "$P" && git init -q . 2>/dev/null )
printf '[package]\nname = "plain"\n' > "$P/aether.toml"
cat > "$P/x/.build.ae" <<'AE'
import bldr
aeb(cap) {
    bldr.build() {
        bldr.task("env") {
            step("printf '%s' \"$AEB_PROGRAM_LIB\" > '{target_dir}/lib.txt'")
        }
    }
}
AE
( cd "$P" && HOME="$FH" AETHER_HOME="$AE_ROOT" "$AEB" x/.build.ae ) > "$TMP/out" 2>&1
if [ "$(cat "$P/target/build/x/lib.txt" 2>/dev/null)" = "$P" ]; then pass "AEB_PROGRAM_LIB is the root alone"
else fail "AEB_PROGRAM_LIB = '$(cat "$P/target/build/x/lib.txt" 2>/dev/null)'"; show; fi

echo "5. a declared package that is not installed"
printf '"example.com/me/absent" = "v0.0.1"\n' >> "$W/aether.toml"
run app/.build.ae; rc=$?
if [ "$rc" != 0 ] && grep -q "example.com/me/absent" "$TMP/out" && grep -q "declares \[dependencies\]" "$TMP/out"; then pass "exit $rc, names the missing package"
else fail "exit $rc"; show; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "aether-package-deps: all passed"; exit 0; fi
echo "aether-package-deps: $FAILURES failure(s)"; exit 1
