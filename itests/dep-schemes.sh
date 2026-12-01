#!/usr/bin/env bash
# itests/dep-schemes.sh — a package dep() names its ecosystem, and lib/depspec
# is the one place that reads it.
#
# "Contains a colon" used to mean Maven, decided in four places that had to
# agree (bldr.dep, extract-deps, mvngraph.is_coord, the resolver's .bom.ae
# reader), so a NuGet id with a version would have been taken for a Maven
# coordinate without a word. Now a package says maven:, npm: or git:, a bare
# coordinate is refused with the fix, and a scheme no SDK reads yet (nuget:,
# cargo:, pypi:) is refused by name.
#
#   1. dep("maven:g:a:v") is a package, not an edge: the node builds.
#   2. dep("g:a:v") stops the build at graph time, before anything compiles,
#      naming dep("maven:g:a:v").
#   3. The same in a .bom.ae the node loads.
#   4. dep("nuget:...") is refused, saying no SDK reads nuget: yet.
#   5. --resolve-only (the SBOM) lists a maven: coordinate.
#
# Usage: AETHER=/path/to/ae ./itests/dep-schemes.sh
# Exit: 0 if every assertion passed; 1 otherwise.

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
AEB="$REPO_ROOT/aeb"

FAILURES=0
pass() { echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t aeb_schemes)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT INT TERM

W="$TMP/w"
mkdir -p "$W/.aeb" "$W/app"
( cd "$W" && git init -q . 2>/dev/null )
node() { # node <dep line> [<extra line>]
    cat > "$W/app/.build.ae" <<AE
import bldr
import bldr (dep)
import maven (load_bom_file)
aeb(cap) {
    bldr.build() {
        $1
        ${2:-}
    }
}
AE
}
run() { rm -rf "$W/target"; ( cd "$W" && "$AEB" app/.build.ae ) > "$TMP/out" 2>&1; echo $? > "$TMP/rc"; }
rc() { cat "$TMP/rc"; }
has() { grep -qF -- "$1" "$TMP/out"; }
built() { [ -d "$W/target/.aeb/logs" ] && ls "$W/target/.aeb/logs" | grep -q app; }
show() { grep -v 'W1001\|-->\|^ *[0-9]* |\|^ *|\|Type checking' "$TMP/out" | sed 's/^/        /' | tail -12; }

echo "1. maven: is a package, not an edge"
node 'dep("maven:org.example:thing:1.0")'
run
if [ "$(rc)" = 0 ]; then pass "the node builds"; else fail "maven: node: exit $(rc)"; show; fi

echo "2. a bare coordinate"
node 'dep("org.example:thing:1.0")'
run
if [ "$(rc)" != 0 ] && has 'dep("maven:org.example:thing:1.0")'; then
    pass "refused, naming the fix"
else fail "bare coordinate: exit $(rc)"; show; fi
if ! built; then pass "refused before any node ran"; else fail "a node ran"; fi

echo "3. a bare coordinate in a loaded .bom.ae"
printf 'dep("org.example:other:2.0")\n' > "$W/app/x.bom.ae"
node 'load_bom_file("x.bom.ae")'
run
if [ "$(rc)" != 0 ] && has 'x.bom.ae' && has 'dep("maven:org.example:other:2.0")'; then
    pass "refused, naming the file and the fix"
else fail ".bom.ae bare coordinate: exit $(rc)"; show; fi

echo "4. a scheme no SDK reads yet"
node 'dep("nuget:Newtonsoft.Json:13.0.1")'
run
if [ "$(rc)" != 0 ] && has 'no aeb SDK reads nuget:'; then
    pass "nuget: refused by name"
else fail "nuget: exit $(rc)"; show; fi

echo "5. --resolve-only (the SBOM) finds a maven: coordinate"
# aeb-sbom looked only for the retired dep(b, "...") form, so it reported
# {"maven":[]} for every build file written since the b-free DSL.
if [ -f "$REPO_ROOT/tools/aeb-resolve.jar" ]; then
    node 'dep("maven:org.slf4j:slf4j-api:2.0.13")'
    ( cd "$W" && "$AEB" --resolve-only app/.build.ae ) > "$TMP/out" 2>/dev/null
    if has '"org.slf4j:slf4j-api:2.0.13"'; then pass "the SBOM names it"
    else fail "the SBOM does not name it: $(head -c 200 "$TMP/out")"; fi
else
    echo "  SKIP: no tools/aeb-resolve.jar (build it: aeb tools/resolver/.dist.ae)"
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "dep-schemes: all passed"; exit 0; fi
echo "dep-schemes: $FAILURES failure(s)"; exit 1
