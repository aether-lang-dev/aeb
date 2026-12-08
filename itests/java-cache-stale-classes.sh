#!/usr/bin/env bash
# itests/java-cache-stale-classes.sh — a javac / javac_test cache entry holds
# what that compile produced from its inputs, nothing else, and a hit does not
# replay classes from an older build.
#
# The bug (servirtium-vcr's long-lived lab tree on cachyos, 2026-12-08): the
# tree's target/.../test-classes still held com/paulhammant/... classes from a
# build before the package was renamed. javac_test compiled into that dir and,
# on a cache miss, tarred the WHOLE dir into the cache, stale classes too. The
# key (sources, classpath, flags, JDK) was right; the blob was not a function
# of it. Deleting the stale classes by hand did not help: every hit restored
# them, and JUnit ran tests for a package that no longer existed, until the
# cache entry itself was deleted. The same held for java.javac and classes/.
#
#   1. javac_test: stale classes planted in test-classes before a cold build
#      are not stored: delete them, rebuild from the cache (a hit), and they
#      do not come back.
#   2. javac: the same for classes/.
#   3. A renamed test source leaves no class behind, on a miss and on a hit.
#
# Needs a JDK (javac); skipped, exit 0, where there is none.
# Usage: AETHER=/path/to/ae ./itests/java-cache-stale-classes.sh
set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="${AEB:-$REPO_ROOT/aeb}"
AETHER="${AETHER:-ae}"; export AETHER
command -v "$AETHER" >/dev/null 2>&1 || { echo "error: '$AETHER' not found" >&2; exit 1; }
if ! command -v javac >/dev/null 2>&1 || ! javac -version >/dev/null 2>&1; then
    echo "  SKIP: no JDK (javac) on this host"; exit 0
fi
FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_javastale)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM
export AEB_CACHE_DIR="$TMP/cache"     # a cold cache of our own
unset AEB_REMOTE_CACHE_URL

P="$TMP/proj"
mkdir -p "$P/lib/src/main/java/demo" "$P/lib/src/test/java/dev/vcr"
( cd "$P" && git init -q . 2>/dev/null )
cat > "$P/lib/src/main/java/demo/Hello.java" <<'JAVA'
package demo;
public class Hello { public static String hi() { return "hi"; } }
JAVA
cat > "$P/lib/src/test/java/dev/vcr/NewTest.java" <<'JAVA'
package dev.vcr;
public class NewTest { public String s() { return demo.Hello.hi(); } }
JAVA
cat > "$P/lib/.build.ae" <<'AE'
import bldr
import java
import java (source_layout)
aeb(cap) {
    bldr.build() {
        java.javac() { source_layout("maven idiomatic") }
        java.javac_test() { source_layout("maven idiomatic") }
    }
}
AE
CLS="$P/target/build/lib/classes"
TCLS="$P/target/build/lib/test-classes"
LOG="$TMP/run.log"
run() { ( cd "$P" && "$AEB" --telemetry-json "$TMP/t.json" lib/.build.ae ) > "$LOG" 2>&1; }
# the node's own output is in its per-node log; it is truncated each run
seen() { cat "$LOG" "$P"/target/.aeb/logs/* 2>/dev/null; }
hit() { seen | grep -q "javac-test cache hit"; }
main_hit() { seen | grep -q "javac cache hit"; }

echo "[java-cache-stale-classes]"

# A tree an older build left behind: classes for packages that no longer exist.
mkdir -p "$TCLS/com/paulhammant/vcr" "$CLS/com/paulhammant/old"
printf 'stale' > "$TCLS/com/paulhammant/vcr/OldTest.class"
printf 'stale' > "$CLS/com/paulhammant/old/Old.class"

echo
echo "1+2: stale classes in the output dirs are not stored in the cache"
run || { echo "  the first build failed:"; tail -15 "$LOG" | sed 's/^/    /'; exit 1; }
[ -f "$TCLS/dev/vcr/NewTest.class" ] && pass "cold: NewTest.class compiled" || fail "cold: no NewTest.class"
# Clean the stale classes by hand (what the lab agent did), and rebuild: the
# sources are unchanged, so both compiles are cache hits.
rm -rf "$TCLS/com" "$CLS/com"
run || { fail "the warm build failed"; tail -15 "$LOG" | sed 's/^/    /'; }
if hit && main_hit; then pass "warm: both compiles are cache hits"; else fail "warm: expected javac and javac-test cache hits"; seen | grep -n "cache" | sed 's/^/    /'; fi
[ -e "$TCLS/com/paulhammant/vcr/OldTest.class" ] && fail "javac_test: the hit restored the stale OldTest.class" || pass "javac_test: the hit did not restore stale classes"
[ -e "$CLS/com/paulhammant/old/Old.class" ] && fail "javac: the hit restored the stale Old.class" || pass "javac: the hit did not restore stale classes"
[ -f "$TCLS/dev/vcr/NewTest.class" ] && pass "warm: NewTest.class restored" || fail "warm: NewTest.class missing after the hit"
[ -f "$CLS/demo/Hello.class" ] && pass "warm: Hello.class restored" || fail "warm: Hello.class missing after the hit"

echo
echo "3: a renamed test source leaves no class behind"
mkdir -p "$P/lib/src/test/java/dev/renamed"
sed 's/package dev.vcr;/package dev.renamed;/; s/NewTest/RenamedTest/' "$P/lib/src/test/java/dev/vcr/NewTest.java" > "$P/lib/src/test/java/dev/renamed/RenamedTest.java"
rm -rf "$P/lib/src/test/java/dev/vcr"
run || { fail "the build after the rename failed"; tail -15 "$LOG" | sed 's/^/    /'; }
hit && fail "rename: expected a javac-test miss" || true
[ -f "$TCLS/dev/renamed/RenamedTest.class" ] && pass "miss: RenamedTest.class compiled" || fail "miss: no RenamedTest.class"
[ -e "$TCLS/dev/vcr/NewTest.class" ] && fail "miss: NewTest.class outlived its source" || pass "miss: NewTest.class is gone"
# Rename back: the key is the first build's again, so this is a hit.
mkdir -p "$P/lib/src/test/java/dev/vcr"
cat > "$P/lib/src/test/java/dev/vcr/NewTest.java" <<'JAVA'
package dev.vcr;
public class NewTest { public String s() { return demo.Hello.hi(); } }
JAVA
rm -rf "$P/lib/src/test/java/dev/renamed"
run || { fail "the build after renaming back failed"; tail -15 "$LOG" | sed 's/^/    /'; }
hit && pass "rename back: a javac-test cache hit" || fail "rename back: expected a javac-test cache hit"
[ -f "$TCLS/dev/vcr/NewTest.class" ] && pass "hit: NewTest.class restored" || fail "hit: no NewTest.class"
[ -e "$TCLS/dev/renamed/RenamedTest.class" ] && fail "hit: RenamedTest.class outlived its source" || pass "hit: RenamedTest.class is gone"

echo
if [ "$FAILURES" -eq 0 ]; then echo "java-cache-stale-classes: all assertions passed"; exit 0; fi
echo "java-cache-stale-classes: $FAILURES assertion(s) failed"; exit 1
