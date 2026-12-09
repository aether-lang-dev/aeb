#!/usr/bin/env bash
# itests/maven-plugin-step.sh — a Maven plugin goal as one step of a node
# (maven.plugin, TODO 25 rung b): aeb writes a throwaway pom holding only that
# plugin and its configuration and runs `mvn g:a:v:goal` against it, with no
# lifecycle. The node's place in the DAG decides the order; Maven does the job.
#
# The plugin is protobuf-maven-plugin, driving the system protoc. The node
# generates Java from a .proto, compiles it with java.javac's new source_root()
# beside a Main that uses it, and runs it.
#
#   1. The generated class is written where config(...) said.
#   2. java.javac compiles it through source_root(...), and Main runs.
#   3. A config value is XML-escaped into the pom.
#   4. A goal that fails reddens the node, naming the goal.
#   5. With inputs(...) and outputs(...) declared, a second run is up to
#      date; editing the .proto reruns the goal.
#   6. Without mvn on PATH the node fails, saying so (no silent skip).
#
# SKIPs without mvn, protoc or a JDK, or when Maven cannot fetch the plugin
# (offline with an empty ~/.m2).
#
# Usage: ./itests/maven-plugin-step.sh
# Exit: 0 if every assertion passed (or skipped); 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

for t in mvn protoc javac java; do
    if ! command -v "$t" >/dev/null 2>&1; then echo "SKIP: no $t on PATH"; exit 0; fi
done
PROTOC="$(command -v protoc)"
PB_VER="$(protoc --version | sed -n 's/^libprotoc \([0-9.]*\).*/\1/p')"
case "$PB_VER" in 3.*) ;; *) echo "SKIP: protoc $PB_VER (this test pins protobuf-java 3.x)"; exit 0 ;; esac
PLUGIN="org.xolstice.maven.plugins:protobuf-maven-plugin:0.6.1"

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_mvnplugin)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

# Can Maven get the plugin at all? (One fetch; offline with nothing cached
# is a SKIP, not a failure of aeb.)
mkdir -p "$TMP/probe/target"
cat > "$TMP/probe/pom.xml" <<POM
<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>
<groupId>p</groupId><artifactId>p</artifactId><version>0</version></project>
POM
if ! ( cd "$TMP/probe" && mvn -B -q dependency:get -Dartifact="$PLUGIN" -Dtransitive=true ) >/dev/null 2>&1; then
    echo "SKIP: Maven could not fetch $PLUGIN (offline?)"; exit 0
fi

W="$TMP/w"
mkdir -p "$W/.aeb" "$W/app/proto"
( cd "$W" && git init -q . 2>/dev/null )
cat > "$W/app/proto/greet.proto" <<'PROTO'
syntax = "proto3";
package demo;
option java_package = "demo.pb";
message Greeting { string name = 1; int32 times = 2; }
PROTO
cat > "$W/app/Main.java" <<'JAVA'
import demo.pb.Greet.Greeting;
public class Main {
    public static void main(String[] a) {
        Greeting g = Greeting.newBuilder().setName("protobuf").setTimes(3).build();
        System.out.println("hello " + g.getName() + " x" + g.getTimes() + " (" + g.toByteArray().length + " bytes)");
    }
}
JAVA
node() {  # $1: extra config line; $2: the goal
cat > "$W/app/.build.ae" <<AE
import bldr
import bldr (inputs, outputs)
import java
import maven
aeb(cap) {
    bldr.build() {
        dep("maven:com.google.protobuf:protobuf-java:${PB_VER}")
        maven.plugin("${PLUGIN}", "$2") {
            config("protocExecutable", "${PROTOC}")
            config("protoSourceRoot", "{source_dir}/proto")
            config("outputDirectory", "{target_dir}/generated-sources/protobuf")
            $1
        }
        java.javac() {
            source_root("{target_dir}/generated-sources/protobuf")
        }
        java.java_main("Main")
    }
}
AE
}
run() { ( cd "$W" && PATH="${1:-$PATH}" "$AEB" app/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
logs() { cat "$W"/target/.aeb/logs/*.log 2>/dev/null; }
show() { { tail -12 "$TMP/out"; logs | tail -12; } | grep -v 'W100\|^ *[0-9]* |\|^ *|' | sed 's/^/        /'; }

echo "1-2. generate, compile, run"
node "" compile
run
GEN="$(find "$W/target" -path '*generated-sources/protobuf/demo/pb/Greet.java' 2>/dev/null | head -1)"
if [ -n "$GEN" ]; then pass "Greet.java generated where config(outputDirectory) said"; else fail "no Greet.java (exit $(rc))"; show; fi
if [ "$(rc)" = 0 ] && { grep -q 'hello protobuf x3' "$TMP/out" || logs | grep -q 'hello protobuf x3'; }; then
    pass "javac compiled it through source_root(); Main ran"
else fail "build/run: exit $(rc)"; show; fi
if grep -q 'one goal, no lifecycle' "$TMP/out" || logs | grep -q 'one goal, no lifecycle'; then pass "ran as one goal"; else fail "the step did not say what it ran"; fi

echo "3. a config value is XML-escaped"
POMF="$(find "$W/target" -path '*mvn-plugin/pom.xml' | head -1)"
node 'config("checkStaleness", "a<b&c")' compile
run
POMF="$(find "$W/target" -path '*mvn-plugin/pom.xml' | head -1)"
if grep -q '<checkStaleness>a&lt;b&amp;c</checkStaleness>' "$POMF" 2>/dev/null; then pass "escaped in the pom"; else fail "not escaped"; grep -o '<checkStaleness>[^/]*' "$POMF" | sed 's/^/        /'; fi

echo "4. a failing goal reddens the node"
node '' no-such-goal
run
if [ "$(rc)" != 0 ] && { grep -q "no-such-goal" "$TMP/out" || logs | grep -q "no-such-goal"; }; then pass "exit $(rc), naming the goal"; else fail "a bad goal: exit $(rc)"; show; fi

echo "5. declared inputs and outputs: up to date, then an edit reruns"
node 'inputs("proto/*.proto") outputs("{target_dir}/generated-sources/protobuf")' compile
run
run
UTD="maven.plugin-${PLUGIN//:/-}-compile up to date"
if [ "$(rc)" = 0 ] && { grep -qF "$UTD" "$TMP/out" || logs | grep -qF "$UTD"; }; then pass "second run: up to date"
else fail "not up to date: exit $(rc)"; show; fi
sed -i 's/int32 times = 2;/int32 times = 2; string note = 3;/' "$W/app/proto/greet.proto"
run
GEN="$(find "$W/target" -path '*generated-sources/protobuf/demo/pb/Greet.java' 2>/dev/null | head -1)"
if [ "$(rc)" = 0 ] && ! { grep -qF "$UTD" "$TMP/out" || logs | grep -qF "$UTD"; } && grep -q 'getNote' "$GEN" 2>/dev/null; then pass "a .proto edit reruns the goal"
else fail "after a .proto edit: exit $(rc)"; show; fi

echo "6. no mvn on PATH"
node "" compile
# Each PATH dir that holds an mvn is replaced by a copy of it (symlinks)
# without mvn, so bash, git and the JDK stay reachable.
CLEAN=""; n=0
IFS=: ; for d in $PATH; do
    if [ -x "$d/mvn" ]; then
        n=$((n + 1)); c="$TMP/nomvn$n"; mkdir -p "$c"
        for f in "$d"/*; do [ "$(basename "$f")" = mvn ] || ln -s "$f" "$c/" 2>/dev/null; done
        d="$c"
    fi
    CLEAN="${CLEAN:+$CLEAN:}$d"
done; unset IFS
run "$CLEAN"
if [ "$(rc)" != 0 ] && { grep -q 'mvn is not on PATH' "$TMP/out" || logs | grep -q 'mvn is not on PATH'; }; then pass "fails, saying mvn is missing"
else fail "no mvn: exit $(rc)"; show; fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "maven-plugin-step: all passed"; exit 0; fi
echo "maven-plugin-step: $FAILURES failure(s)"; exit 1
