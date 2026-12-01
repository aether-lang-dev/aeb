#!/usr/bin/env bash
# itests/rust-rustc-tier1.sh — rust.rustc / rust.rustc_test build in-tree
# crates with rustc directly, no Cargo: one node per crate, the --extern and
# -L dependency= arguments coming from dep() edges.
#
# Four crates: util (lib, with unit tests), shout (proc-macro), app (bin,
# uses both), ffi (cdylib). Run with no `cargo` on PATH at all.
#
#   1. app builds and runs: util's function and shout's macro both reached it.
#   2. util's tests run under rustc --test: 2/2 PASS.
#   3. A second build compiles nothing ("up to date" for every crate).
#   4. An edit to util recompiles util and app, not shout; app shows the edit.
#   5. A failing test reddens the node: 2 passed, 1 failed.
#   6. The cdylib is published as a shared library (the JNI/ctypes handoff).
#   7. A crate_type rustc does not take is refused, naming the ones it does.
#
# Usage: ./itests/rust-rustc-tier1.sh   (needs rustc; SKIPs without it)
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

RUSTC="$(command -v rustc 2>/dev/null || true)"
if [ -z "$RUSTC" ]; then echo "SKIP: no rustc on PATH"; exit 0; fi

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_rustc)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# A PATH with rustc but no cargo: rustc first, then the system dirs, minus
# any directory that holds a cargo.
NOCARGO="$TMP/bin"; mkdir -p "$NOCARGO"
ln -s "$RUSTC" "$NOCARGO/rustc"
CLEAN_PATH="$NOCARGO"
IFS=: ; for d in $PATH; do [ -x "$d/cargo" ] || CLEAN_PATH="$CLEAN_PATH:$d"; done; unset IFS
# rustup's proxy finds its toolchain through these, not through cargo.
export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"

W="$TMP/w"
mkdir -p "$W/.aeb" "$W/util/src" "$W/shout/src" "$W/app/src" "$W/ffi/src"
( cd "$W" && git init -q . 2>/dev/null )

cat > "$W/util/src/lib.rs" <<'RS'
pub fn greet(name: &str) -> String {
    format!("Hello, {}!", name)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn greets() { assert_eq!(greet("x"), "Hello, x!"); }
    #[test]
    fn greets_empty() { assert_eq!(greet(""), "Hello, !"); }
}
RS
cat > "$W/util/.build.ae" <<'AE'
import bldr
import rust
aeb(cap) { bldr.build() { rust.rustc() { crate_type("lib") } } }
AE
cat > "$W/util/.tests.ae" <<'AE'
import bldr
import rust
aeb(cap) { bldr.build() { rust.rustc_test() { crate_name("util") } } }
AE

cat > "$W/shout/src/lib.rs" <<'RS'
use proc_macro::TokenStream;

#[proc_macro]
pub fn answer(_input: TokenStream) -> TokenStream {
    "42".parse().unwrap()
}
RS
cat > "$W/shout/.build.ae" <<'AE'
import bldr
import rust
aeb(cap) { bldr.build() { rust.rustc() { crate_type("proc-macro") } } }
AE

cat > "$W/app/src/main.rs" <<'RS'
fn main() {
    println!("{} {}", util::greet("Rustc"), shout::answer!());
}
RS
cat > "$W/app/.build.ae" <<'AE'
import bldr
import rust
aeb(cap) {
    bldr.build() {
        dep("util/.build.ae")
        dep("shout/.build.ae")
        rust.rustc() { crate_type("bin") }
    }
}
AE

cat > "$W/ffi/src/lib.rs" <<'RS'
#[no_mangle]
pub extern "C" fn add(a: i32, b: i32) -> i32 { a + b }
RS
cat > "$W/ffi/.build.ae" <<'AE'
import bldr
import rust
aeb(cap) { bldr.build() { rust.rustc() { crate_type("cdylib") } } }
AE

run() { ( cd "$W" && PATH="$CLEAN_PATH" "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
logs() { cat "$W"/target/.aeb/logs/*.log 2>/dev/null; }
show() { { tail -15 "$TMP/out"; logs | tail -15; } | grep -v 'W1001\|^ *[0-9]* |\|^ *|' | sed 's/^/        /'; }
APP="$W/target/build/app/app"

if ( PATH="$CLEAN_PATH" command -v cargo >/dev/null 2>&1 ); then echo "error: cargo still on the test PATH"; exit 1; fi

echo "1. app: a bin over a lib and a proc-macro"
run app/.build.ae
out="$("$APP" 2>/dev/null)"
if [ "$(rc)" = 0 ] && [ "$out" = "Hello, Rustc! 42" ]; then pass "built without cargo; prints '$out'"
else fail "app: exit $(rc), prints '$out'"; show; fi
if [ ! -e "$W/app/Cargo.toml" ] && [ ! -e "$W/util/Cargo.toml" ]; then pass "no Cargo.toml written"; else fail "a Cargo.toml appeared"; fi

echo "2. util's unit tests under rustc --test"
run util/.tests.ae
if [ "$(rc)" = 0 ] && grep -q "2/2 PASS" "$TMP/out"; then pass "2/2 PASS"; else fail "tests: exit $(rc)"; show; fi

echo "3. nothing changed"
run app/.build.ae
n_up=$(logs | grep -c 'up to date')
if [ "$(rc)" = 0 ] && [ "$n_up" -ge 3 ] && ! logs | grep -qE ': rustc (lib|bin|proc-macro) '; then pass "every crate up to date ($n_up)"
else fail "second build recompiled something ($n_up up to date)"; show; fi

echo "4. an edit to util"
sed -i.bak 's/Hello, {}!/Howdy, {}!/' "$W/util/src/lib.rs"
run app/.build.ae
out="$("$APP" 2>/dev/null)"
if [ "$out" = "Howdy, Rustc! 42" ]; then pass "app shows the edit"; else fail "app prints '$out'"; show; fi
if logs | grep -q 'rustc lib util' && logs | grep -q 'rustc bin app' && logs | grep -q 'shout up to date'; then
    pass "util and app recompiled, shout not"
else fail "the wrong crates recompiled"; logs | grep 'rustc' | sed 's/^/        /'; fi

echo "5. a failing test"
sed -i.bak 's/^mod tests {/mod tests {\n    #[test]\n    fn fails() { assert_eq!(1, 2); }/' "$W/util/src/lib.rs"
sed -i.bak 's/assert_eq!(greet("x"), "Hello, x!")/assert_eq!(greet("x"), "Howdy, x!")/; s/assert_eq!(greet(""), "Hello, !")/assert_eq!(greet(""), "Howdy, !")/' "$W/util/src/lib.rs"
run util/.tests.ae
if [ "$(rc)" != 0 ] && grep -q "2/3 FAIL" "$TMP/out"; then pass "reddens: 2/3 FAIL"; else fail "failing test: exit $(rc)"; show; fi

echo "6. the cdylib"
run ffi/.build.ae
so="$W/target/build/ffi/libffi.so"
art="$(grep -rl "$so" "$W/target" 2>/dev/null | grep -v '\.so$' | head -1)"
if [ "$(rc)" = 0 ] && [ -f "$so" ] && [ -n "$art" ]; then pass "libffi.so built and published"; else fail "cdylib: exit $(rc)"; show; fi

echo "7. a crate_type rustc does not take"
sed -i.bak 's/crate_type("lib")/crate_type("library")/' "$W/util/.build.ae"
run util/.build.ae
if [ "$(rc)" != 0 ] && grep -q 'rust.crate_type("library")' "$TMP/out"; then pass "refused, naming the types"; else fail "bad crate_type: exit $(rc)"; show; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "rust-rustc-tier1: all passed"; exit 0; fi
echo "rust-rustc-tier1: $FAILURES failure(s)"; exit 1
