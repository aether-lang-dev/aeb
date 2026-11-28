#!/bin/sh
# bld-from-source.sh <commit> <out-jar>
#
# Builds bld (rife2/bld) at one commit and puts its jar at <out-jar>. Used by
# tools/resolver/.build.ae until a bld release with rife2/bld#99 (poms that
# begin with a byte-order mark) is on Maven Central; then the resolver goes
# back to java.jar_pinned and this script goes.
#
# The commit is the pin. A git commit id is a hash of its tree, and bld's tree
# records the commit of its `core` submodule, so this one id fixes all the
# source. bld's tests are not run (the bld project runs them on every push).
# bld's own wrapper does the build and fetches its build tool from Maven
# Central at the versions that commit names in lib/bld/bld-wrapper.properties.
#
# Needs git, a JDK >= 17 and network. A jar already at <out-jar> is reused.
set -eu
commit="$1"
out="$2"
[ -s "$out" ] && exit 0

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT INT TERM

git clone -q --no-checkout https://github.com/rife2/bld.git "$work/bld"
cd "$work/bld"
# The commit may be on no branch yet (a pull request's head), so fetch it by id.
git fetch -q --depth 1 origin "$commit"
git checkout -q --detach "$commit"
if [ "$(git rev-parse HEAD)" != "$commit" ]; then
    echo "bld-from-source: checked out $(git rev-parse HEAD), wanted $commit" >&2
    exit 1
fi
# .gitmodules names core by an ssh URL; fetch it over https instead.
git -c url.https://github.com/.insteadOf=git@github.com: submodule update -q --init --depth 1

./bld compile jar

jar=""
for f in build/dist/bld-*.jar; do
    case "$f" in *-sources.jar|*-javadoc.jar) ;; *) jar="$f" ;; esac
done
if [ -z "$jar" ] || [ ! -s "$jar" ]; then
    echo "bld-from-source: no jar under build/dist after ./bld compile jar" >&2
    exit 1
fi
mkdir -p "$(dirname "$out")"
cp "$jar" "$out.tmp.$$"
mv -f "$out.tmp.$$" "$out"
echo "bld-from-source: built bld at $commit -> $out"
