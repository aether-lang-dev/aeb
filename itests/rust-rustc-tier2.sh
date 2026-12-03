#!/usr/bin/env bash
# itests/rust-rustc-tier2.sh — crates.io crates and build scripts, rustc
# directly: `aeb cargo add` asks Cargo to resolve once and writes one build
# file per crate unit; builds then run rustc with no cargo on PATH.
#
# The closure: serde (derive: serde_derive, a proc-macro, over syn, quote and
# proc-macro2), libc, itoa, and proc-macro2 used directly as well, so it and
# unicode-ident are needed both for the host and for the target. Five of the
# packages have build scripts. In-tree: `greet`, a lib with its own build
# script (OUT_DIR, rustc-cfg, rustc-env, rerun-if-changed) over itoa, its
# rustc_test, and an `app` bin over greet and the crates.
#
#   1. aeb cargo add writes the units, each pinned by sha256; proc-macro2 is
#      two units (host and target); running it again writes nothing.
#   2. app builds with no cargo on PATH and runs: every crate reached it, and
#      greet's build script's file, cfg and env reached greet.
#   3. A second build compiles nothing and runs no build script.
#   4. An edit to greet's source recompiles greet and app only; greet's build
#      script is not run again (it named only build.rs).
#   5. An edit to greet's build.rs runs it again.
#   6. greet's tests run under rustc --test, build script and all: 1/1 PASS.
#   7. A node whose sha256 is not the .crate's is refused, naming both.
#
# Usage: ./itests/rust-rustc-tier2.sh   (needs rustc and cargo; SKIPs without
# them, or when crates.io cannot be reached to resolve)
# Exit: 0 if every assertion passed (or skipped); 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

RUSTC="$(command -v rustc 2>/dev/null || true)"
if [ -z "$RUSTC" ]; then echo "SKIP: no rustc on PATH"; exit 0; fi
if ! command -v cargo >/dev/null 2>&1; then echo "SKIP: no cargo on PATH (aeb cargo add resolves with it)"; exit 0; fi

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_rustc2)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# A PATH with rustc but no cargo, for the builds.
NOCARGO="$TMP/bin"; mkdir -p "$NOCARGO"
ln -s "$RUSTC" "$NOCARGO/rustc"
CLEAN_PATH="$NOCARGO"
IFS=: ; for d in $PATH; do [ -x "$d/cargo" ] || CLEAN_PATH="$CLEAN_PATH:$d"; done; unset IFS
export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"

W="$TMP/w"
mkdir -p "$W/.aeb" "$W/greet/src" "$W/app/src"
( cd "$W" && git init -q . 2>/dev/null )

echo "1. aeb cargo add"
( cd "$W" && "$AEB" cargo add serde@1+derive libc@0.2 itoa@1 proc-macro2@1 ) > "$TMP/add" 2>&1
ADD_RC=$?
if [ "$ADD_RC" != 0 ] && grep -q "cargo metadata failed" "$TMP/add"; then
    echo "SKIP: cargo could not resolve (offline?):"; tail -5 "$TMP/add" | sed 's/^/    /'; exit 0
fi
dep_of() { grep -o "dep(\"third_party/rust/$1/[^\"]*\")" "$TMP/add" | head -1; }
SERDE="$(dep_of serde)"; LIBC="$(dep_of libc)"; ITOA="$(dep_of itoa)"; PM2="$(dep_of proc-macro2)"
units=$(find "$W/third_party/rust" -name .crate.ae | wc -l)
if [ "$ADD_RC" = 0 ] && [ -n "$SERDE" ] && [ -n "$LIBC" ] && [ -n "$ITOA" ] && [ -n "$PM2" ] && [ "$units" -ge 10 ]; then
    pass "$units crate units written; the roots named"
else fail "aeb cargo add: exit $ADD_RC, $units units"; tail -8 "$TMP/add" | sed 's/^/        /'; fi
if ls "$W"/third_party/rust/proc-macro2/*/host/.crate.ae >/dev/null 2>&1 && ls "$W"/third_party/rust/proc-macro2/*/.crate.ae >/dev/null 2>&1; then
    pass "proc-macro2 is two units, host and target"
else fail "proc-macro2 is not two units"; fi
if grep -q 'crates_io("serde", "[0-9.]*", "[0-9a-f]\{64\}")' "$W"/third_party/rust/serde/*/.crate.ae \
   && grep -q 'proc-macro' "$W"/third_party/rust/serde_derive/*/host/.crate.ae \
   && [ -f "$W/third_party/rust/roots.txt" ] && [ -f "$W/third_party/rust/_resolve/Cargo.lock" ]; then
    pass "pinned by sha256; roots.txt and the lock kept"
else fail "the nodes or the resolution are not as expected"; fi
( cd "$W" && "$AEB" cargo add itoa@1 ) > "$TMP/add2" 2>&1
if grep -q "(0 written," "$TMP/add2"; then pass "a second add of the same closure writes nothing"
else fail "second add: $(grep 'crate units' "$TMP/add2")"; fi

# A crate's own rust-toolchain.toml must not choose the toolchain mid-build
# (proc-macro2 and quote ship one): greet names a toolchain nobody has, and
# its build script asks $RUSTC for its version from greet's dir, as
# proc-macro2's does. Through rustup's proxy that fails (or, on a fresh CI
# runner, installs a component while other rustc calls run); aeb hands build
# scripts the toolchain's own rustc, as Cargo does.
printf '[toolchain]\nchannel = "aeb-no-such-toolchain"\n' > "$W/greet/rust-toolchain.toml"
cat > "$W/greet/build.rs" <<'RS'
use std::{env, fs, path::Path, process::Command};
fn main() {
    let rustc = env::var("RUSTC").unwrap();
    let v = Command::new(&rustc).arg("--version").output().unwrap();
    assert!(v.status.success(), "$RUSTC --version failed: {}", String::from_utf8_lossy(&v.stderr));
    let out = env::var("OUT_DIR").unwrap();
    fs::write(Path::new(&out).join("generated.rs"),
              "pub fn build_tag() -> &'static str { \"gen1\" }").unwrap();
    println!("cargo::rustc-check-cfg=cfg(greet_fast)");
    println!("cargo:rustc-cfg=greet_fast");
    println!("cargo:rustc-env=GREET_BUILT=yes");
    println!("cargo:rerun-if-changed=build.rs");
}
RS
cat > "$W/greet/src/lib.rs" <<'RS'
include!(concat!(env!("OUT_DIR"), "/generated.rs"));

pub fn hello(n: u64) -> String {
    let mut b = itoa::Buffer::new();
    let speed = if cfg!(greet_fast) { "fast" } else { "slow" };
    format!("Hello {} {} {} {}", b.format(n), speed, env!("GREET_BUILT"), build_tag())
}

#[cfg(test)]
mod tests {
    #[test]
    fn hello_one() { assert!(super::hello(1).contains(" 1 fast yes ")); }
}
RS
cat > "$W/greet/.build.ae" <<AE
import bldr
import rust
aeb(cap) {
    bldr.build() {
        $ITOA
        rust.rustc() { crate_type("lib") build_script("build.rs") }
    }
}
AE
cat > "$W/greet/.tests.ae" <<AE
import bldr
import rust
aeb(cap) {
    bldr.build() {
        $ITOA
        rust.rustc_test() { crate_name("greet") build_script("build.rs") }
    }
}
AE
cat > "$W/app/src/main.rs" <<'RS'
use serde::Serialize;

#[derive(Serialize)]
struct Point { x: i32 }

fn main() {
    let p = Point { x: 1 };
    let pid = unsafe { libc::getpid() };
    let ts: proc_macro2::TokenStream = "a + b".parse().unwrap();
    println!("{} | pid {} | {} | {}", greet::hello(42), pid > 0, ts, p.x);
}
RS
cat > "$W/app/.build.ae" <<AE
import bldr
import rust
aeb(cap) {
    bldr.build() {
        dep("greet/.build.ae")
        $SERDE
        $LIBC
        $PM2
        rust.rustc() { crate_type("bin") }
    }
}
AE

run() { ( cd "$W" && PATH="$CLEAN_PATH" "$AEB" "$@" ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
logs() { cat "$W"/target/.aeb/logs/*.log 2>/dev/null; }
show() { { tail -15 "$TMP/out"; logs | grep -v 'up to date' | tail -15; } | grep -v 'W1001\|^ *[0-9]* |\|^ *|' | sed 's/^/        /'; }
APP="$W/target/build/app/app"
WANT="Hello 42 fast yes gen1 | pid true | a + b | 1"

if ( PATH="$CLEAN_PATH" command -v cargo >/dev/null 2>&1 ); then echo "error: cargo still on the test PATH"; exit 1; fi

echo "2. app, with no cargo on PATH"
run app/.build.ae
out="$("$APP" 2>/dev/null)"
if [ "$(rc)" = 0 ] && [ "$out" = "$WANT" ]; then pass "built without cargo; prints '$out'"
else fail "app: exit $(rc), prints '$out'"; show; fi
n_bs=$(logs | grep -c 'running the build script of')
if [ "$n_bs" -ge 6 ]; then pass "$n_bs build scripts run by aeb (greet's and the crates')"
else fail "only $n_bs build scripts ran"; fi

echo "3. nothing changed"
run app/.build.ae
if [ "$(rc)" = 0 ] && ! logs | grep -qE ': rustc (lib|bin|proc-macro) |running the build script|rustc build-script'; then
    pass "every crate up to date ($(logs | grep -c 'up to date')), no build script run"
else fail "the second build did work"; logs | grep -E ': rustc (lib|bin|proc-macro) |running the build|build-script' | sed 's/^/        /'; fi

echo "4. an edit to greet's source"
sed -i.bak 's/Hello {}/Howdy {}/' "$W/greet/src/lib.rs"
run app/.build.ae
out="$("$APP" 2>/dev/null)"
recompiled="$(logs | grep -oE ': rustc (lib|bin|proc-macro) [a-z_0-9]+' | awk '{print $NF}' | sort | tr '\n' ' ')"
if [ "$out" = "${WANT/Hello/Howdy}" ] && [ "$recompiled" = "app greet " ] && ! logs | grep -q 'running the build script'; then
    pass "greet and app recompiled, nothing else; its build script not run again"
else fail "recompiled: '$recompiled'; prints '$out'"; logs | grep -E 'running the build' | sed 's/^/        /'; fi

echo "5. an edit to greet's build.rs"
sed -i.bak 's/gen1/gen2/' "$W/greet/build.rs"
run app/.build.ae
out="$("$APP" 2>/dev/null)"
if [ "$out" = "$(echo "${WANT/Hello/Howdy}" | sed 's/gen1/gen2/')" ] && logs | grep -q 'running the build script of greet'; then
    pass "the build script ran again; app shows gen2"
else fail "after the build.rs edit app prints '$out'"; show; fi

echo "6. greet's tests"
run greet/.tests.ae
if [ "$(rc)" = 0 ] && grep -q "1/1 PASS" "$TMP/out"; then pass "1/1 PASS under rustc --test"
else fail "tests: exit $(rc)"; show; fi

echo "7. a sha256 that is not the .crate's"
node="$(ls "$W"/third_party/rust/itoa/*/.crate.ae)"
real="$(grep -o '[0-9a-f]\{64\}' "$node")"
fake="${real%?}0"; [ "$fake" = "$real" ] && fake="${real%?}1"
sed -i.bak "s/$real/$fake/" "$node"
run app/.build.ae
if [ "$(rc)" != 0 ] && grep -q "does not match its sha256" "$TMP/out" "$W"/target/.aeb/logs/*.log 2>/dev/null; then
    pass "refused: the .crate does not match the pinned hash"
else fail "a wrong sha256 was not refused (exit $(rc))"; show; fi
mv "$node.bak" "$node"

echo
if [ "$FAILURES" -eq 0 ]; then echo "rust-rustc-tier2: all passed"; exit 0; fi
echo "rust-rustc-tier2: $FAILURES failure(s)"; exit 1
