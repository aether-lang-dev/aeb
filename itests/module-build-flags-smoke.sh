#!/usr/bin/env bash
# itests/module-build-flags-smoke.sh — aeb takes a module's @cflags and
# @pkg_config (Aether 0.1007.0) the way `ae build` does, and define() hands a
# build symbol to aetherc.
#
# aetherc writes them into the generated C's header (`// aether-cflags:`,
# `// aether-pkg-config:`, `// aether-pkg-config-optional:`); `ae build`
# resolves them, aeb's manual aether.program link and c.program bypass it and
# read them themselves. aether-ui's `import ui` declares its whole backend this
# way (-fobjc-arc, gtk4 and epoxy, libnotify with a define), so without this a
# program built through aeb compiled its AppKit backend without ARC.
#
# The fixture module's @source C refuses to compile unless every flag reached
# it: MOD_FLAG (from @cflags), PKG_REQ_CFLAG (from the required package's
# --cflags), HAVE_OPT (an optional package's define). A fake pkg-config
# (PKG_CONFIG) knows `req-pkg` and `opt-pkg` only.
#
# Assertions:
#   1. MANUAL       — aether.program (manual path): the @source C sees every
#                     flag, the program runs.
#   2. C.PROGRAM    — the same module under c.program's aether_source().
#   3. MISSING      — a required package pkg-config cannot find fails the build,
#                     naming the package.
#   4. DEFINE       — define("FAST") picks the `when defined(FAST)` arm, whose
#                     @cflags then reach the C; without it the other arm.
#   5. FRAMEWORKS   — (macOS) a build file importing a module that @links two
#                     frameworks links through aeb's orchestrator: the second
#                     `-framework` survives the dedup.
#   6. SCOPE        — (Aether >= 0.1010.0, `// aether-source-flags:`) one
#                     module's @cflags reach its own @source files and no
#                     other module's, on the manual path and under c.program;
#                     the program's own link_flag("-D...") still reaches every
#                     @source file (aether-ui's driver is switched on so).
#
# Usage: AEB=/path/to/aeb AETHER=/path/to/ae ./itests/module-build-flags-smoke.sh
# Exit code: 0 if every assertion passed (or skipped); 1 otherwise.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"
AETHER="${AETHER:-ae}"
export AETHER

if [ ! -x "$AEB" ]; then echo "error: aeb not found at '$AEB' (set \$AEB)" >&2; exit 1; fi
if ! command -v "$AETHER" >/dev/null 2>&1; then echo "error: '$AETHER' not found (set \$AETHER)" >&2; exit 1; fi

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
find_bin() { find "$1" -name "$2" -type f 2>/dev/null | head -1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export AETHER_CACHE_DIR="$WORK/aecache"; mkdir -p "$AETHER_CACHE_DIR"

# The fake pkg-config: req-pkg and opt-pkg exist, nothing else does.
cat > "$WORK/fake-pkg-config" <<'EOF'
#!/bin/sh
mode=$1; shift
for p in "$@"; do case $p in req-pkg|opt-pkg) ;; *) exit 1;; esac; done
case $mode in
--exists) exit 0 ;;
--cflags) for p in "$@"; do [ "$p" = req-pkg ] && printf ' -DPKG_REQ_CFLAG=1'; done; echo ;;
--libs) echo " -lm" ;;
esac
EOF
chmod +x "$WORK/fake-pkg-config"
export PKG_CONFIG="$WORK/fake-pkg-config"

APP="$WORK/app"; mkdir -p "$APP/flagmod"
cat > "$APP/flagmod/flag.c" <<'EOF'
#ifndef MOD_FLAG
#error "the module's @cflags did not reach its @source"
#endif
#ifndef PKG_REQ_CFLAG
#error "the required package's --cflags did not reach the @source"
#endif
#ifndef HAVE_OPT
#error "the optional package's define did not reach the @source"
#endif
#ifdef HAVE_ABSENT
#error "a missing optional package's define was added"
#endif
#ifdef FAST_ARM
int flag_answer(void) { return 7; }
#else
int flag_answer(void) { return 42; }
#endif
EOF
cat > "$APP/flagmod/module.ae" <<'EOF'
@source("flag.c")
@cflags("-DMOD_FLAG=1")
@pkg_config("req-pkg")
@pkg_config("opt-pkg", optional, define: "HAVE_OPT")
@pkg_config("absent-pkg", optional, define: "HAVE_ABSENT")
when defined(FAST) {
    @cflags("-DFAST_ARM=1")
}
extern flag_answer() -> int
answer() -> int { return flag_answer() }
EOF
cat > "$APP/main.ae" <<'EOF'
import flagmod
import std.string
main() { println(string.from_int(flagmod.answer())) }
EOF

# Skip on an ae that predates the module flag headers.
PROBE="$WORK/probe"; mkdir -p "$PROBE"
cp -R "$APP/flagmod" "$APP/main.ae" "$PROBE/"
AETHERC="${AETHERC:-$(dirname "$(command -v "$AETHER")")/aetherc}"
[ -x "$AETHERC" ] || AETHERC=aetherc
if ! ( cd "$PROBE" && "$AETHERC" main.ae out.c >/dev/null 2>&1 && grep -q '^// aether-cflags:' out.c ); then
  echo "  SKIP: this ae does not emit '// aether-cflags:' (needs Aether >= 0.1007.0)"
  echo
  echo "module-build-flags-smoke: SKIPPED (toolchain too old)"
  exit 0
fi

# --- 1. MANUAL: link_flag() forces the manual aetherc+gcc path.
cat > "$APP/.build.ae" <<'EOF'
import bldr
import aether
import aether (source, output, link_flag)
aeb(cap) { bldr.build() { aether.program() { source("main.ae") output("prog") link_flag("-lm") } } }
EOF
OUT="$( cd "$APP" && "$AEB" .build.ae 2>&1 )"
BIN="$(find_bin "$APP/target" prog)"
if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "42" ]; then
  pass "manual path: @cflags, required and optional @pkg_config reach the @source; prog runs"
else
  fail "manual path: prog did not build/run (expected 42)"
  echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
fi

# --- 2. C.PROGRAM: the same module under aether_source().
CP="$WORK/cprog"; mkdir -p "$CP"
cp -R "$APP/flagmod" "$CP/"
cat > "$CP/half.ae" <<'EOF'
import flagmod
import std.string
report() { println(string.from_int(flagmod.answer())) }
EOF
cat > "$CP/main.c" <<'EOF'
void report(void);
int main(void) { report(); return 0; }
EOF
cat > "$CP/.build.ae" <<'EOF'
import bldr
import c
import c (sources, aether_source, aether_caps, output_file)
aeb(cap) { bldr.build() { c.program() { aether_source("half.ae") aether_caps("extern") sources("main.c") output_file("prog") } } }
EOF
OUT="$( cd "$CP" && "$AEB" .build.ae 2>&1 )"
BIN="$(find_bin "$CP/target" prog)"
if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "42" ]; then
  pass "c.program: the module's flags reach its @source; prog runs"
else
  fail "c.program: prog did not build/run (expected 42)"
  echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
fi

# --- 3. MISSING: a required package that is not there fails by name.
MISS="$WORK/miss"; mkdir -p "$MISS"
cp -R "$APP/flagmod" "$APP/main.ae" "$APP/.build.ae" "$MISS/"
sed -i.bak 's/@pkg_config("req-pkg")/@pkg_config("req-pkg no-such-pkg")/' "$MISS/flagmod/module.ae"
OUT="$( cd "$MISS" && "$AEB" .build.ae 2>&1 )"
if echo "$OUT" | grep -q "no package 'no-such-pkg'"; then
  pass "a missing required package fails the build, naming it"
else
  fail "a missing required package was not reported by name"
  echo "$OUT" | grep -E 'error|FAIL|pkg' | head -4 | sed 's/^/    /'
fi

# --- 4. DEFINE: define("FAST") reaches aetherc, so the FAST arm's @cflags apply.
DEF="$WORK/def"; mkdir -p "$DEF"
cp -R "$APP/flagmod" "$APP/main.ae" "$DEF/"
cat > "$DEF/.build.ae" <<'EOF'
import bldr
import aether
import aether (source, output, link_flag, define)
aeb(cap) { bldr.build() { aether.program() { source("main.ae") output("prog") link_flag("-lm") define("FAST") } } }
EOF
OUT="$( cd "$DEF" && "$AEB" .build.ae 2>&1 )"
BIN="$(find_bin "$DEF/target" prog)"
if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "7" ]; then
  pass "define(\"FAST\") picks the when-defined arm (prog prints 7, not 42)"
else
  fail "define(\"FAST\") did not reach aetherc (expected 7)"
  echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
fi

# --- 5. FRAMEWORKS (macOS): two @link frameworks through the orchestrator.
if [ "$(uname -s)" = "Darwin" ]; then
  FW="$WORK/fw"; mkdir -p "$FW/fw"
  cat > "$FW/fw/module.ae" <<'EOF'
@link("-framework CoreFoundation -framework IOKit")
n() -> int { return 1 }
EOF
  cat > "$FW/.build.ae" <<'EOF'
import bldr
import fw
main() { bldr.build() { println("fw=${fw.n()}") return 0 } }
EOF
  OUT="$( cd "$FW" && "$AEB" .build.ae 2>&1 )"
  if echo "$OUT" | grep -qE "no such file or directory: 'IOKit'|FATAL"; then
    fail "orchestrator link lost the second -framework"
    echo "$OUT" | grep -E 'error|FATAL' | head -3 | sed 's/^/    /'
  else
    pass "orchestrator link keeps both -framework pairs"
  fi
else
  echo "  SKIP: -framework pairs (not macOS)"
fi

# --- 6. SCOPE: a module's flags stay on its own @source files (Aether
# 0.1010.0 names each file's own flags in `// aether-source-flags:`).
SC="$WORK/scope"; mkdir -p "$SC/othermod"
cp -R "$APP/flagmod" "$SC/"
cat > "$SC/othermod/other.c" <<'EOF'
#ifdef MOD_FLAG
#error "flagmod's @cflags reached another module's @source"
#endif
int other_answer(void) { return 1; }
EOF
cat > "$SC/othermod/module.ae" <<'EOF'
@source("other.c")
extern other_answer() -> int
one() -> int { return other_answer() }
EOF
cat > "$SC/main.ae" <<'EOF'
import flagmod
import othermod
import std.string
main() { println(string.from_int(flagmod.answer() + othermod.one())) }
EOF
if ! ( cd "$SC" && "$AETHERC" main.ae probe.c >/dev/null 2>&1 && grep -q '^// aether-source-flags:' probe.c ); then
  echo "  SKIP: this ae does not emit '// aether-source-flags:' (needs Aether >= 0.1010.0)"
else
  rm -f "$SC/probe.c"
  cp "$APP/.build.ae" "$SC/.build.ae"
  OUT="$( cd "$SC" && "$AEB" .build.ae 2>&1 )"
  BIN="$(find_bin "$SC/target" prog)"
  if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "43" ]; then
    pass "manual path: a module's @cflags reach its own @source only"
  else
    fail "manual path: another module's @source got flagmod's @cflags (expected 43)"
    echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
  fi
  # The program's own link_flag("-D...") reaches every @source file, scoped
  # or not, as it did when they compiled inside the link command.
  SU="$WORK/scopeuser"; mkdir -p "$SU"
  cp -R "$SC/flagmod" "$SC/othermod" "$SC/main.ae" "$SU/"
  cat >> "$SU/othermod/other.c" <<'EOF'
#ifndef FROM_LINK_FLAG
#error "the program's link_flag -D did not reach a module's @source"
#endif
EOF
  cat > "$SU/.build.ae" <<'EOF'
import bldr
import aether
import aether (source, output, link_flag)
aeb(cap) { bldr.build() { aether.program() { source("main.ae") output("prog") link_flag("-lm") link_flag("-DFROM_LINK_FLAG") } } }
EOF
  OUT="$( cd "$SU" && "$AEB" .build.ae 2>&1 )"
  BIN="$(find_bin "$SU/target" prog)"
  if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "43" ]; then
    pass "manual path: the program's link_flag -D still reaches every @source"
  else
    fail "manual path: the program's link_flag -D did not reach a module's @source"
    echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
  fi
  SCC="$WORK/scopec"; mkdir -p "$SCC"
  cp -R "$SC/flagmod" "$SC/othermod" "$CP/main.c" "$SCC/"
  cat > "$SCC/half.ae" <<'EOF'
import flagmod
import othermod
import std.string
report() { println(string.from_int(flagmod.answer() + othermod.one())) }
EOF
  cp "$CP/.build.ae" "$SCC/.build.ae"
  OUT="$( cd "$SCC" && "$AEB" .build.ae 2>&1 )"
  BIN="$(find_bin "$SCC/target" prog)"
  if [ -n "$BIN" ] && [ "$("$BIN" 2>/dev/null)" = "43" ]; then
    pass "c.program: a module's @cflags reach its own @source only"
  else
    fail "c.program: another module's @source got flagmod's @cflags (expected 43)"
    echo "$OUT" | grep -E 'error|FAIL' | head -4 | sed 's/^/    /'
  fi
fi

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "module-build-flags-smoke: all assertions passed"
  exit 0
else
  echo "module-build-flags-smoke: $FAILURES assertion(s) FAILED"
  exit 1
fi
