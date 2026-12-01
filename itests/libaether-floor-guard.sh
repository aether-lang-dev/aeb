#!/usr/bin/env bash
# itests/libaether-floor-guard.sh — a stale libaether.a beside a current `ae`
# is refused up front, naming both releases and the archive, not left to fail
# the link with a wall of `undefined reference to aether_*`.
#
# The bug this guards (servirtium-vcr, 2026-09-19): a box had a current `ae`
# beside a STALE <prefix>/lib/aether/libaether.a (an older install's leftover)
# shadowing the current <prefix>/lib/libaether.a. ae and aeb-link both look in
# lib/aether/ first, so everything linked the stale archive. The guard used to
# live only in aeb-link and test for os_arch_raw (the 0.681 marker), but aeb
# builds its own helpers against the same archive BEFORE aeb-link runs, so
# those failed first with raw undefined references and the guard never spoke.
# Now the launcher checks that the archive names the compiler's release before
# building anything, and aeb-link makes the same check on the archive it links.
#
# The test builds a fake install from the toolchain root `ae` actually resolves
# (only its bin/ lib/ share/ include/: a copied `current` symlink would send
# `ae` back to the real install), stages an older release's libaether.a as
# lib/aether/libaether.a, and asserts:
#   1. the build is refused, exit 2, naming the archive and the compiler's
#      release, with no undefined-reference wall;
#   2. a correct install builds, and is not refused.
# The stale leg SKIPs when no older release's archive is installed under
# ~/.aether/versions or ~/.cache/aeb/toolchain.
#
# Usage: AEB=/path/to/aeb AETHER=/path/to/ae ./itests/libaether-floor-guard.sh
#        (KEEP=1 leaves the work dir behind for a look.)
# Exit: 0 if the guard behaves correctly (or skipped), 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"
AETHER="${AETHER:-ae}"
export AETHER
if [ ! -x "$AEB" ]; then echo "error: aeb not found at '$AEB' (set \$AEB)" >&2; exit 1; fi
if ! command -v "$AETHER" >/dev/null 2>&1; then echo "error: '$AETHER' not found (set \$AETHER)" >&2; exit 1; fi
unset AETHER_HOME

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
WORK="$(mktemp -d)"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT

# The toolchain root and release `ae` resolves.
TC_LINE="$("$AETHER" --version 2>/dev/null | sed -n 's/^aetherc:[[:space:]]*//p' | sed -n 1p)"
TC_PATH="${TC_LINE% (*}"
TC_VER="${TC_LINE##* (}"; TC_VER="${TC_VER%)}"
ROOT="$(cd "$(dirname "$TC_PATH")/.." && pwd)"
echo "toolchain: $TC_VER at $ROOT"

mk_repo() {
  local d="$1"; mkdir -p "$d/.aeb" "$d/core" "$d/leaf1"
  ( cd "$d" && git init -q . 2>/dev/null )
  printf 'exports(hello)\nhello() -> string { return "x" }\n' > "$d/core/greet.ae"
  cat > "$d/core/.build.ae" <<'EOF'
import bldr
import aether
import aether (source, output)
aeb(cap) {
  bldr.build() {
    aether.shared_lib() { source("greet.ae") output("libgreet.so") }
  }
}
EOF
  printf 'echo ok\n' > "$d/leaf1/ok.sh"
  printf 'import bldr\nimport bash\naeb(cap) { bldr.build() { bash.test() { script("ok.sh") } } }\n' > "$d/leaf1/.build.ae"
}

# --- An older release's archive to stage as the stale copy. ---
STALE_A=""
for cand in "$HOME"/.aether/versions/v*/lib/libaether.a "$HOME"/.cache/aeb/toolchain/aether-*/lib/libaether.a; do
  [ -f "$cand" ] || continue
  if ! grep -a -q -F "$TC_VER" "$cand" 2>/dev/null; then STALE_A="$cand"; break; fi
done

# --- 1. A stale archive is refused up front. ---
if [ -z "$STALE_A" ]; then
  echo "  SKIP: no older release's libaether.a installed to stage the stale copy"
else
  echo "stale copy: $STALE_A"
  FAKE="$WORK/prefix"; mkdir -p "$FAKE"
  for sub in bin lib share include; do [ -e "$ROOT/$sub" ] && cp -a "$ROOT/$sub" "$FAKE/"; done
  mkdir -p "$FAKE/lib/aether"
  cp "$STALE_A" "$FAKE/lib/aether/libaether.a"   # stale nested archive shadows the flat one
  mk_repo "$WORK/repo_stale"
  LOG="$WORK/stale.log"
  ( cd "$WORK/repo_stale" && AETHER="$FAKE/bin/ae" "$AEB" --scan '.build.ae' ) >"$LOG" 2>&1
  RC=$?
  if [ "$RC" = 2 ] && grep -q "not from its compiler's release" "$LOG" && grep -q "$TC_VER" "$LOG" \
     && grep -q "$FAKE/lib/aether/libaether.a" "$LOG"; then
    pass "stale libaether.a refused (exit 2), naming $TC_VER and the archive"
  else
    fail "stale archive not refused as expected (rc=$RC)"; tail -10 "$LOG" | sed 's/^/    /'
  fi
  # a linker's own line quotes the symbol: undefined reference to `aether_...'
  if ! grep -q "undefined reference to \`" "$LOG"; then pass "no undefined-reference wall"
  else fail "the build reached the link: $(grep -c 'undefined reference to `' "$LOG") undefined references"; fi
fi

# --- 2. A correct install builds, and is not refused. ---
mk_repo "$WORK/repo_ok"
LOG2="$WORK/ok.log"
( cd "$WORK/repo_ok" && "$AEB" --scan '.build.ae' ) >"$LOG2" 2>&1
RC2=$?
if grep -q "not from its compiler's release" "$LOG2"; then
  fail "correct install was refused"; grep -A3 "not from" "$LOG2" | sed 's/^/    /'
elif [ "$RC2" = 0 ]; then
  pass "correct install builds (exit 0)"
else
  fail "correct install: exit $RC2"; tail -10 "$LOG2" | sed 's/^/    /'
fi

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "libaether-floor-guard: all assertions passed"
  exit 0
else
  echo "libaether-floor-guard: $FAILURES assertion(s) FAILED"
  exit 1
fi
