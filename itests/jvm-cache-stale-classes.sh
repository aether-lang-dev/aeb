#!/usr/bin/env bash
# itests/jvm-cache-stale-classes.sh — the kotlinc, scalac, groovyc (main and
# test) and clojure AOT cache entries hold what that compile produced, nothing
# else, so a hit does not replay classes an older build left in the tree.
# java.javac / javac_test have their own test (java-cache-stale-classes.sh);
# this is the same check for the other JVM compilers, which tarred their whole
# output dir on a miss in the same way.
#
# Per compiler (each SKIPs where its toolchain is absent):
#   1. classes from an "older build" are planted in classes/ and
#      test-classes/ before a cold build (cache miss);
#   2. they are deleted by hand, and the warm build is a cache hit;
#   3. the hit must not bring them back, and the real classes must be there.
#
# Toolchains: kotlinc (KOTLIN_HOME or PATH), scalac (PATH), groovyc (PATH or
# GROOVY_HOME), clojure (the clojure 1.12 + spec jars from ~/.m2, or
# CLOJURE_JARS=a.jar:b.jar:c.jar). Needs a JDK.
# Usage: AETHER=/path/to/ae ./itests/jvm-cache-stale-classes.sh [kotlin|scala|groovy|clojure]...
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
skip() { echo "  SKIP: $1"; }
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_jvmstale)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM
unset AEB_REMOTE_CACHE_URL
WANT="${*:-kotlin scala groovy clojure}"

# check <lang> <node-dir> <stale-pairs: rel-outdir=...> -- <hit pattern>...
#   P (project dir) and the node's sources are set up by the caller.
check() {
    lang="$1"; node="$2"; shift 2
    outs=""; while [ "$1" != "--" ]; do outs="$outs $1"; shift; done; shift
    T="$P/target/build/$node"
    LOG="$TMP/$lang.log"
    run() { ( cd "$P" && AEB_CACHE_DIR="$TMP/cache-$lang" "$AEB" "$node/.build.ae" ) > "$LOG" 2>&1; }
    seen() { cat "$LOG" "$P"/target/.aeb/logs/* 2>/dev/null; }
    for o in $outs; do
        mkdir -p "$T/$o/com/paulhammant/old"
        printf 'stale' > "$T/$o/com/paulhammant/old/Old.class"
    done
    if ! run; then fail "$lang: the cold build failed"; tail -20 "$LOG" | sed 's/^/    /'; return; fi
    for o in $outs; do rm -rf "$T/$o/com"; done
    if ! run; then fail "$lang: the warm build failed"; tail -20 "$LOG" | sed 's/^/    /'; return; fi
    for h in "$@"; do
        if seen | grep -q "$h"; then pass "$lang: warm build: '$h'"; else fail "$lang: warm build: no '$h'"; seen | grep -n "cache" | sed 's/^/    /'; fi
    done
    for o in $outs; do
        if [ -e "$T/$o/com/paulhammant/old/Old.class" ]; then fail "$lang: the hit restored stale classes into $o/"
        else pass "$lang: the hit did not restore stale classes into $o/"; fi
        if find "$T/$o" -name '*.class' -path '*demo*' | grep -q .; then pass "$lang: $o/ has its real classes after the hit"
        else fail "$lang: $o/ lost its real classes after the hit"; ls -R "$T/$o" | head -20 | sed 's/^/    /'; fi
    done
}

newproj() { P="$TMP/proj-$1"; mkdir -p "$P"; ( cd "$P" && git init -q . 2>/dev/null ); }

echo "[jvm-cache-stale-classes]"

for lang in $WANT; do
echo
case "$lang" in
kotlin)
    if ! command -v kotlinc >/dev/null 2>&1 && [ ! -x "${KOTLIN_HOME:-/nonexistent}/bin/kotlinc" ]; then skip "kotlin: no kotlinc"; continue; fi
    newproj kotlin
    mkdir -p "$P/lib/src/main/kotlin/demo" "$P/lib/src/test/kotlin/demo"
    printf 'package demo\nfun hi(): String = "hi"\n' > "$P/lib/src/main/kotlin/demo/Hello.kt"
    printf 'package demo\nclass HelloTest { fun s(): String = hi() }\n' > "$P/lib/src/test/kotlin/demo/HelloTest.kt"
    cat > "$P/lib/.build.ae" <<'AE'
import bldr
import kotlin
import kotlin (source_layout)
aeb(cap) {
    bldr.build() {
        kotlin.kotlinc() { source_layout("maven idiomatic") }
        kotlin.kotlinc_test() { source_layout("maven idiomatic") }
    }
}
AE
    check kotlin lib classes test-classes -- "kotlinc cache hit" "kotlinc (test) cache hit"
    # The test compile's key holds its sources: kotlinc_test read
    # string.split's array as a list, wrote an empty source list, and an
    # edited test source hit the old entry (2026-06 to 2026-12-09).
    printf 'package demo
class HelloTest { fun s(): String = hi()
  fun added(): Int = 1 }
' > "$P/lib/src/test/kotlin/demo/HelloTest.kt"
    if ! run; then fail "kotlin: the build after a test-source edit failed"; tail -20 "$LOG" | sed 's/^/    /'
    elif seen | grep -q "kotlinc (test) cache hit"; then fail "kotlin: an edited test source hit the old cache entry"
    elif command -v javap >/dev/null 2>&1 && ! javap -cp "$P/target/build/lib/test-classes" demo.HelloTest 2>/dev/null | grep -q "added"; then fail "kotlin: test-classes/ lacks the edited source's method"
    else pass "kotlin: an edited test source recompiles"; fi
    ;;
scala)
    if ! command -v scalac >/dev/null 2>&1; then skip "scala: no scalac"; continue; fi
    newproj scala
    mkdir -p "$P/lib/src/main/scala/demo" "$P/lib/src/test/scala/demo"
    printf 'package demo\nobject Hello { def hi: String = "hi" }\n' > "$P/lib/src/main/scala/demo/Hello.scala"
    printf 'package demo\nclass HelloTest { def s: String = Hello.hi }\n' > "$P/lib/src/test/scala/demo/HelloTest.scala"
    cat > "$P/lib/.build.ae" <<'AE'
import bldr
import scala
import scala (source_layout)
aeb(cap) {
    bldr.build() {
        scala.scalac()
        scala.scalac_test() { source_layout("maven idiomatic") }
    }
}
AE
    check scala lib classes test-classes -- "scalac cache hit" "scalac (test) cache hit"
    ;;
groovy)
    if ! command -v groovyc >/dev/null 2>&1 && [ ! -x "${GROOVY_HOME:-/nonexistent}/bin/groovyc" ]; then skip "groovy: no groovyc"; continue; fi
    newproj groovy
    mkdir -p "$P/lib/src/main/groovy/demo" "$P/lib/src/test/groovy/demo"
    printf 'package demo\nclass Hello { static String hi() { "hi" } }\n' > "$P/lib/src/main/groovy/demo/Hello.groovy"
    printf 'package demo\nclass HelloTest { String s() { Hello.hi() } }\n' > "$P/lib/src/test/groovy/demo/HelloTest.groovy"
    cat > "$P/lib/.build.ae" <<'AE'
import bldr
import groovy
import groovy (source_layout)
aeb(cap) {
    bldr.build() {
        groovy.groovyc() { source_layout("maven idiomatic") }
        groovy.groovyc_test() { source_layout("maven idiomatic") }
    }
}
AE
    check groovy lib classes test-classes -- "groovyc cache hit" "groovyc (test) cache hit"
    ;;
clojure)
    jars="${CLOJURE_JARS:-}"
    if [ -z "$jars" ]; then
        m2="$HOME/.m2/repository/org/clojure"
        c=$(ls "$m2"/clojure/1.12.*/clojure-1.12.*.jar 2>/dev/null | head -1)
        s=$(ls "$m2"/spec.alpha/*/spec.alpha-*.jar 2>/dev/null | head -1)
        cs=$(ls "$m2"/core.specs.alpha/*/core.specs.alpha-*.jar 2>/dev/null | head -1)
        [ -n "$c" ] && [ -n "$s" ] && [ -n "$cs" ] && jars="$c:$s:$cs"
    fi
    if [ -z "$jars" ]; then skip "clojure: no clojure 1.12 jars in ~/.m2 (set CLOJURE_JARS)"; continue; fi
    newproj clojure
    mkdir -p "$P/rt" "$P/lib/src/demo"
    {
        echo 'import bldr'; echo 'import java'; echo 'import java (jar_vendored)'
        echo 'aeb(cap) {'; echo '    bldr.build() {'
        IFS=: ; for j in $jars; do echo "        jar_vendored(\"$j\")"; done; unset IFS
        echo '    }'; echo '}'
    } > "$P/rt/.build.ae"
    printf '(ns demo.core (:gen-class))\n(defn -main [& _] (println "hi"))\n' > "$P/lib/src/demo/core.clj"
    cat > "$P/lib/.build.ae" <<'AE'
import bldr
import clojure
import clojure (main_ns)
aeb(cap) {
    bldr.build() {
        dep("rt/.build.ae")
        clojure.compile() { main_ns("demo.core") }
    }
}
AE
    check clojure lib classes -- "clojure AOT cache hit"
    ;;
*) echo "unknown language '$lang'" >&2; exit 2 ;;
esac
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "jvm-cache-stale-classes: all assertions passed"; exit 0; fi
echo "jvm-cache-stale-classes: $FAILURES assertion(s) failed"; exit 1
