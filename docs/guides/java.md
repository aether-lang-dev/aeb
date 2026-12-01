# Java in aeb

How aeb builds Java: what it does itself, where it still calls Maven and why,
and where the code lives. For converting an existing multi-module Maven build,
read [`maven-migration-guide.md`](maven-migration-guide.md) after this; for how
Maven artifacts become nodes and who picks a version when two poms disagree,
[`../design/maven-nodes-and-arbitration.md`](../design/maven-nodes-and-arbitration.md).

## The design goal: no Maven reactor

Maven's reactor reads `<modules>`, orders the projects, and walks each one
through the lifecycle (validate, compile, test, package, install) before
moving to the next. The order comes from the project model, which is
assembled at run time from parent poms, profiles and property interpolation;
what a phase does comes from whichever plugins are bound to it. None of that
can be read with `grep`.

aeb replaces the reactor, not the ecosystem:

- **The graph is aeb's.** Each module has its own `.build.ae` / `.tests.ae`,
  and every edge is a literal `dep("path/to/.build.ae")` line, extracted as
  text before anything runs. Modules with no edge between them have no order
  and build concurrently.
- **Each step is a plain tool call.** `javac`, JUnit's own console runners,
  and `jar` are invoked directly with a command line built by a pure,
  unit-tested function. There is no lifecycle and no phase binding: a
  `.tests.ae` node runs tests because it says `java.junit5()`, not because a
  phase reached `test`.
- **The repository format is kept.** Maven Central, poms, BOMs and the
  `src/main/java` layout are what the Java world publishes and expects, and
  aeb reads them as they are. A dependency on Central is
  `dep("maven:group:artifact[:version]")`.

So a Java project in aeb needs a JDK, and nothing from Maven unless it
declares third-party coordinates (and even then, not a `mvn` binary).

## Where canonical Maven is still invoked, on purpose

Avoiding the reactor is not the same as refusing to run Maven. Where real
Maven is the faithful way to do one job, aeb calls it for that job, as one
step inside one node, and the graph stays aeb's. All of these are opt-in, and
none is on the path of an ordinary Java build:

| Where | What runs | Why |
|---|---|---|
| `java.mvn_project()` | writes a temporary pom from the node's coordinates and `release()`, then `mvn compile` (and `mvn test` for a test project) | a module that needs Maven's own compiler and Surefire behaviour. Skips green when `mvn` is not on `PATH`. |
| `maven.test()` / `maven.install()` | `mvn -q test` / `mvn -q -DskipTests install` against an existing `pom.xml`, as is | a binding or sub-project that already has a working pom and is not worth converting (any JVM language). |
| Migration, step 1 | `mvn install` of the parent poms, then `mvn dependency:list` per module, once | the pom is the truth until the `.ae` files replace it; see the migration guide. Not needed afterwards. |
| `classpath_file(...)` | reads a classpath that `mvn dependency:build-classpath` (or anything else) wrote | an escape hatch for a pre-resolved classpath. |

The rule these follow: **Maven may do a job; it may not decide the order of
jobs.** The same rule makes running a single Maven plugin goal acceptable
(say, a code generator with no standalone equivalent), outside any lifecycle,
as a step in a node. That is not built yet; see
[TODO.md § Java/Maven](../../TODO.md#javamaven).

## Tier 1: a JDK and nothing else

A module whose dependencies are other in-tree modules builds from `dep()`
edges alone. The classpath is each dep's `jvm_classpath` artifact, read off
disk; no resolver runs and nothing is fetched.

```aether
// greeter/.build.ae
import bldr
import bldr (dep)
import java
import java (release, source_layout)

aeb(cap) {
    bldr.build() {
        dep("util/.build.ae")
        java.javac() {
            release("21")
            source_layout("maven idiomatic")
        }
    }
}
```

| Builder | Does |
|---|---|
| `java.javac` | compiles `src/main/java` (or the sources the layout names); with `source_layout("maven idiomatic")` also copies `src/main/resources` onto the classpath. Cached in aeb's content-addressed cache, keyed on sources, classpath and the JDK version. |
| `java.javac_test` | compiles test sources against the module and its deps |
| `java.junit` / `java.junit5` | runs JUnit 4 (`JUnitCore`) / JUnit 5 (`ConsoleLauncher`) directly; pass/fail counts feed the `[telemetry]` block |
| `java.java_main` | runs a main class, e.g. as a test |
| `java.package_jar` / `java.thin_jar` / `java.shade` | a jar, a jar with a `Class-Path` of sibling jars, a fat jar |

Setters on `javac` cover the maven-compiler-plugin surface: `release`,
`source_ver`/`target_ver`, `encoding`, `lint`, `deprecation`, `parameters`,
`debug`, `enable_preview`, `processor`/`processor_path`, `generated_sources`,
`module_path`/`no_module_info` (a `module-info.java` switches to a modular
compile unless told not to). JDK choice is per module: `select_jdk` picks the
compiling JDK from those installed side by side, `min_jdk` makes a running
step fail without a JDK at or above a floor, and `skip_below_jdk` makes it
skip instead.

## Tier 2: third-party jars

Four ways in, from least to most machinery:

1. **`java.jar_vendored("libs/x.jar")`**: a jar committed to the repo.
2. **`java.jar_pinned("g:a:v", "<sha256>")`**: a coordinate and its hash,
   with no jar committed. Resolved from aeb's content-addressed cache, then
   `~/.m2`, then Central, and refused on a hash mismatch. `java.mvn_repo() {
   central() repo(...) pinned(...) }` is the same for a whole closure, with
   the repositories to try listed.
3. **`dep("maven:g:a[:v]")`** with `load_bom_file("x.bom.ae")`: the transitive
   closure is resolved at build time by aeb's resolver jar, BOM-managed
   versions included, and the result is cached. This is what the
   spring-data-examples migration uses.
4. **Artifacts as nodes.** Where a `maven_nodes("third_party/java")` line is
   in reach, each artifact of the closure is a build file of its own,
   `third_party/java/<group>/<artifact>/<version>/.jar.ae`, carrying its jar's
   sha256 and a `dep()` on what its pom asks for. `aeb mvn add <g:a:v>` writes
   them, or a build writes them on first use. `aeb --locked` (the default when
   `CI` is set) refuses to write anything, so CI builds only what is already
   recorded. Where two poms ask for different versions of one artifact, the
   build stops until a person writes a `dep_arbitration(...)`; aeb does not
   pick ("nearest wins" is Maven's rule, not ours).

The resolver behind 3 and 4 is `tools/resolver/BldResolve.java`, packaged as
`aeb-resolve.jar` by `aeb tools/resolver/.dist.ae`. It uses the dependency
resolution of [bld](https://github.com/rife2/bld) (rife2), so it needs a JDK
but not `mvn`. Until a bld release containing rife2/bld#99 (poms that begin
with a byte-order mark) is on Maven Central, `tools/resolver/.build.ae` builds
bld from source at a pinned commit, through `bld-from-source.sh`.

## Where it lives

| Path | Holds |
|---|---|
| `lib/java/module.ae` | the Java language: the builders and setters above, plus the jar-sourcing builders (`jar_vendored`, `jar_pinned`, `mvn_repo`, `jar_maven`, `pom_maven`, `jar_bundle`) and `mvn_project` |
| `lib/maven/module.ae` | Maven as a repository: BOM loading, resolution through `aeb-resolve.jar`, the classpath, caching; `maven.test` / `maven.install`. Language-neutral: Kotlin, Scala, Groovy and Clojure use it too. |
| `lib/mvngraph/module.ae` | the pure half of version arbitration (text in, text out) |
| `tools/resolver/` | the resolver jar's source and build files |
| `tools/aeb-mvn.ae` | `aeb mvn add` |
| `docs/sdk-ladder.md` § java | each stage graded "aeb does it" or "delegated", with `file:line` evidence |

Some of what sits in `lib/java` is Maven-ecosystem rather than Java-language
(`mvn_project`, `mvn_repo`, `jar_maven`) and would read better in
`lib/maven`; that move is listed in TODO.md.

## What is not covered yet

The everyday loop of compile, resolve, test and jar is aeb's own. What a
typical Maven build gets from further plugins mostly is not: resource
filtering, manifest attributes beyond `Main-Class`, sources and javadoc jars,
Spring Boot repackaging, a Failsafe-style integration-test phase, coverage,
Surefire's forking and XML reports, publishing (pom emission, signing,
deploy), and Gradle in any form. The list, ordered by how much a typical Java
shop needs each, is [TODO.md § Java/Maven](../../TODO.md#javamaven).
