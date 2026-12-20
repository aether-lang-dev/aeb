# aeb

> Your build is a graph whether you acknowledge it or not.

A build system for polyglot monorepos. Small declarative files replace
Makefiles, `pom.xml`, `package.json` scripts, `deps.edn`, `Cargo.toml`,
`.csproj`, and `pyproject.toml` — and replace them consistently across
languages. Convention does the work; you declare the intent. If you know
Bazel, aeb is a little like it: one dependency graph across languages, read
from small per-module files by grepping their `dep(...)` lines. Unlike Bazel,
it uses the compilers on your PATH rather than fetching pinned, hermetic ones.

aeb aims to replace other build tools outright: a terse grammar for every
major language, driving the compilers (`javac`, `kotlinc`, `tsc`, `dmd`, `cc`,
`erlc`, ...) directly. Handing a whole step to Maven, Cargo, Gradle or MSBuild
is a fallback the user chooses, not the default. The
[SDK ladder](docs/sdk-ladder.md) shows, language by language, where that stands
today.

(`aeb` was originally short for "Aether Build" — the runner is written
in Aether and was the project's first non-trivial Aether application.)

## Interface at a glance

The ways to invoke aeb — one row each:

| Invocation | What it is |
|------------|------------|
| `aeb <target>` | Build one node (`path/.build.ae`, or a `path:name` synonym). |
| `aeb --scan '<glob>'` | Build every node matching a glob (fan-out under `-jN`). |
| `aeb --since <ref>` / `aeb --print-affected <ref>` | Build (or list) only targets affected by a git change. |
| `aeb --graph [dot\|mermaid]` | Render the build DAG (pipe to graphviz, or paste a Mermaid fence). |
| `aeb --report [text\|mermaid\|dot]` | Render the last build's timing / critical path / cache, read-only over artifacts. |
| `aeb --report=<tier>` | Dial the inline `[telemetry]` verbosity (`counts`\|`targets`\|`per-rule`\|`full`). |
| `aeb --query '<expr>'` / `--owners <src>` / `--path a b` | Ask the DAG questions (deps, reverse-deps, ownership, why-depends). |
| `aeb --list` | List the nodes here and their canonical labels. |
| `aeb --watch [target]` | Rebuild on source change (inotify / fswatch). |
| `aeb gcheckout <target>` | Sparse-checkout only the modules a target needs. |
| `aeb cargo add <crate>[@<req>][+<feature>]...` | Resolve crates.io crates once (with Cargo) and write a sha256-pinned build file per crate under `third_party/rust`; builds then need only rustc. |
| `aeb --sandbox` / `aeb --vet` | Run contained (deny-by-default) / static supply-chain veto of the build tree. |
| `aeb --prereqs <target>` / `--preflight <target>` | List a target's toolchain prerequisites / probe them against the host. |

## Scope coverage — honest status

`✓ Done` · `◐ Partial` · `✗ TODO`. The `✗` rows are shown, not hidden. (The
[AGENTS.md](AGENTS.md) copy of this table carries the implementation detail; keep
the two in step.)

| Dimension | aeb status |
|-----------|------------|
| Build-graph topology | ✓ File-based DAG via `dep("path")`, scanned without compilation. |
| Multi-language polyglot | ✓ One SDK per language under `lib/`; the full list, and which steps each one does itself versus hands to the language's own build tool, is in the [SDK ladder](docs/sdk-ladder.md). |
| Cross-language FFI artifacts | ✓ JNI / cdylib / shared-lib handoff wired (Java→Rust, Java→Go, C#→Rust, Python→Rust, …). |
| Local incremental cache | ✓ Content-addressed (sha256), whole-module. Wired into `aether`, `java`, `kotlin`, `scala`, `groovy`, `clojure` (only `compile` with `main_ns`), `maven`, `go`, `rust` (only the single cdylib), `dotnet` (not test projects) and `ts` (`ts.tsc` and `ts.tsc_files`, not `mocha`). The other SDKs (`c`, `cpp`, `zig`, `swift`, `nim`, `d`, `crystal`, `javascript`, `pnpm`, `jest`, `webpack`, `angular`, ...) do not use it; see the [ladder](docs/sdk-ladder.md). Any command, in any SDK or none: `sh.task("x") { inputs(...) outputs(...) step(...) }` (or `pwsh.task`) is skipped when its inputs, commands, build file and upstream tasks are unchanged and its outputs are as it left them (`itests/declared-task-up-to-date.sh`). The same up-to-date skip (no shared store) is in `c`, `cpp`, `zig`, `dart.compile` and `moonbit.build` (`itests/sdk-up-to-date.sh`); in builders that run a project's own tool (`nim.build`, `elixir.compile`, `swift.build_pkg`, `gleam.build`, `webpack.bundle`, ...) and `maven.plugin` when the build file declares `inputs(...)`/`outputs(...)`; in every SDK's test steps given `inputs(...)` (`itests/test-up-to-date.sh`); and in Aether written in the build file, through `bldr.up_to_date("name") { ... }` and `bldr.mark_built("name")` (`itests/declared-outputs-up-to-date.sh`). |
| Affected-target detection | ✓ `aeb --since <ref>` builds only impacted targets; `--print-affected` lists them. |
| Dependency resolution (transitive) | ◐ aeb's own resolver covers Maven only (`lib/maven` and `aeb mvn add`, on `aeb-resolve.jar`); the JVM SDKs use it. Rust crates.io closures are resolved once by `cargo metadata` at `aeb cargo add` and then built by aeb with rustc. npm/pnpm, NuGet and Python are delegated to `pnpm`/`npm`, `dotnet build` restore and `pip install`. See the [ladder](docs/sdk-ladder.md). |
| Build graph visualisation | ✓ `aeb --graph` (DOT / Mermaid). |
| Build report / bottleneck | ✓ `aeb --report` (timing, critical path, cache) + `--report=<tier>` verbosity. |
| Watch mode | ✓ `aeb --watch` (inotify / fswatch → narrowed rebuild). |
| Sandboxing / isolation | ✓ `aeb --sandbox` (deny-by-default, no tcp; Linux, aether ≥ 0.230). |
| Supply-chain build veto | ✓ `aeb --vet` (AST deny-rules + allowlist, bring-your-own SAST, agent-side rules). |
| Sparse checkout for monorepos | ✓ `aeb gcheckout` (DAG walk → `git sparse-checkout`, or a `.lore/` view filter). |
| Configuration DSL ceiling | ✓ Closure-with-setters, Aether-native, no eval'd config. |
| Migration story | ✓ Per-module `.build.ae`, coexists with existing tooling; proven against real repos. |
| Structured node-failure capture | ✓ `target/_aeb/_failures.jsonl` — one JSON record per failed node. |
| Test orchestration | ◐ Test SDKs + per-target pass/fail counts feed `[telemetry]`; structured XML reports TODO. |
| Build telemetry | ◐ Per-module timing + cache in `[telemetry]`; standalone view + tiers done; file/web renderers TODO. |
| Hermetic toolchains | ✗ Selects what's on `PATH`, never provisions (a deliberate divergence). |
| Remote build cache | ◐ A shared filesystem store behind the local cache (`AEB_REMOTE_CACHE_URL=file:///…`: NFS, a CI volume); HTTP not wired yet. |
| Lockfiles for reproducibility | ◐ Maven: with `maven_nodes(...)` each artifact is a committed, sha256-pinned build file and `--locked` refuses anything new. Rust: `aeb cargo add` writes each crate as a sha256-pinned build file (with the `Cargo.lock` it resolved from). Other ecosystems keep their own lockfiles. |
| Artifact publishing | ✗ TODO — builds fat jars; no publish step yet. |
| IDE / LSP integration | ✗ TODO — no `aeb-lsp` yet. |
| Cross-compilation | ✗ TODO — roadmap. |
| CI system integration | ✗ Deliberately CI-agnostic today. |

The same truth by language, showing which build stages aeb does itself and which it hands to the language's own build tool: [docs/sdk-ladder.md](docs/sdk-ladder.md).

## Configuration precedence

A setting expressible in more than one place has **one documented winner**.
aeb does not read an external config file — a `.ae` build file is the source of
truth — so this is only about how the CLI / environment / `.ae` / built-in layers
rank. Strongest wins:

1. **Explicit CLI flag** — `--jobs N`, `--coverage`, `--sandbox`, `--vet`,
   `--report=<tier>`. Always wins; passing the flag overwrites any inherited env.
2. **Environment variable** — `AEB_JOBS`, `AEB_COVERAGE`, `AEB_REPORT`,
   `AEB_CONTAINER_ENGINE`, … Wins over the built-in default.
3. **`.ae`-declared intent** — setters in the dot-file (the build's own
   declaration of what it needs).
4. **Built-in default** — `nproc` for jobs, non-coverage, no sandbox, `full`
   telemetry.

Examples: `aeb --jobs 4` beats an inherited `AEB_JOBS=8`, and `AEB_JOBS` beats
the `nproc` default. `aeb --coverage` sets `AEB_COVERAGE=1`, so flag and env are
consistent by construction (the flag *is* the env's on-switch). `--report=<tier>`
overrides `AEB_REPORT`.

## What it looks like

A Java component with one dependency:

```aether
import bldr
import java

aeb(cap) {
    bldr.build() {
        dep("java/components/vowelbase/.build.ae")
        java.javac()
    }
}
```

A Rust shared library that depends on a vendored `jni` crate:

```aether
import bldr
import rust

aeb(cap) {
    bldr.build() {
        dep("libs/rust/registry/vendor/jni/.jni.crate.ae")
        rust.cargo_project() {
            crate_name("vowelbase")
            edition("2021")
            crate_type("cdylib")
            lib_path("lib.rs")
            lib_name("libvowelbase.so")
        }
    }
}
```

A JUnit test module with vendored `junit.jar`:

```aether
import bldr
import java

aeb(cap) {
    bldr.build() {
        dep("java/components/vowelbase/.build.ae")
        dep("libs/java/junit/.junit.jar.ae")
        dep("libs/java/hamcrest/.hamcrest.jar.ae")
        java.javac_test()
        java.junit()
    }
}
```

A Spring Boot test module with Maven dependencies via a BOM:

```aether
import bldr
import java
import maven (load_bom_file)

aeb(cap) {
    bldr.build() {
        dep("jpa/example/.build.ae")
        load_bom_file("../../spring-boot.bom.ae")
        dep("maven:org.springframework.boot:spring-boot-starter-test")
        dep("maven:org.springframework.boot:spring-boot-data-jpa-test")
        java.javac_test() {
            release("25")
            source_layout("maven idiomatic")
            enable_preview()
            parameters()
        }
        java.junit5() {
            enable_preview()
        }
    }
}
```

## How it works

A module's build intent lives in one or more dot-prefixed `.ae` files:

| File                       | Role                                      |
|----------------------------|-------------------------------------------|
| `.build.ae`                | compile the module                        |
| `.build-<tag>.ae`          | additional binary in the same module dir  |
| `.tests.ae`                | compile + run tests                       |
| `.tests-<tag>.ae`          | additional test binary in the same dir    |
| `.dist.ae`                 | package (fat jar, Docker image, wheel…)   |
| `.dist-<tag>.ae`           | additional packaging variant              |
| `.{name}.jar.ae`           | vendored JVM jar                          |
| `.{name}.crate.ae`    | vendored / registry Rust crate            |
| `.{name}.npm.ae`      | vendored / registry npm package           |
| `.{name}.nupkg.ae`    | vendored / registry NuGet package         |
| `.{name}.whl.ae`      | vendored / registry Python wheel          |

#### Multiple build files per directory

A module dir can hold more than one of each role using a `<tag>`
suffix. Useful when the same source tree produces multiple binaries
(e.g. a server and a paired seeder), or runs multiple test phases
against shared sources:

```
ae/myserver/
├── .build.ae           # → label "ae/myserver"
├── .build-seed.ae      # → label "ae/myserver:seed"
├── .tests.ae           # → label "test:ae/myserver"
└── .tests-it.ae        # → label "test:ae/myserver:it"
```

Each tagged file is its own graph node — `aeb --graph` shows them
separately, `aeb --since` walks them independently, and a downstream
`dep("ae/myserver/.build-seed.ae")` references just the seed
target. The labels appear in `[telemetry]` so you can see per-target
timing for each binary.

The runner (`aeb`) does four things:

1. **Scan** — walk the tree and collect every `.*.ae` file
2. **Graph** — grep each `dep("…/.serde_json.crate.ae")` line to derive a file-based DAG
3. **Sort** — topologically order the files
4. **Generate + link** — produce a single orchestrator `.ae` file with one
   function per module, compile them all to C, link into a single native
   binary, run it

The generated binary is one process with one in-memory visited-module map.
Each module function calls its deps directly — no subprocesses, no
file-based coordination. Per-module artifacts (classpaths, library paths,
crate paths, NuGet refs, source paths) are written to `target/<module>/`
so downstream modules can read and compose them transitively.

File paths encode to C-safe function names:

```
java/components/vowelbase/.build.ae
→ java_components_vowelbase__D_build_D_ae
```

(`/` → `_`, `.` → `_D_`, `-` → `_H_`, `_` → `__`.)

## Installing

aeb is written in Aether, so it needs the [Aether toolchain](https://github.com/aether-lang-dev/aether)
(`ae`) first.

Release builds and bootstrap downloads use Aether **0.1007.0** (`AETHER_FETCH`).
The minimum supported version is **0.967.0** (`AETHER_PIN`); a newer
installed toolchain is accepted, and an explicit `AETHER=/path/to/ae` selects
the toolchain to use.

**One toolchain per build.** Everything one `aeb` run compiles and links (the
orchestrator built from your `.ae` build files, and the programs they build)
uses one Aether install: its `ae`, `aetherc`, `libaether.a`, headers and
stdlib. aeb picks it once, in this order:

| Setting | Toolchain |
|---|---|
| `AETHER=/path/to/ae` | that one, whatever its version |
| `AEB_TOOLCHAIN=pinned` | aeb's private copy of `AETHER_FETCH`, fetched into aeb's cache on first use |
| neither (default) | the `ae` on `PATH` if it is at least `AETHER_PIN`; otherwise aeb's private copy |

The private copy lives under `$AEB_CACHE_DIR/toolchain/` (default
`~/.cache/aeb/toolchain/`) and is never put on `PATH`. aeb hands the choice to
every process of the build as `AETHER` (the absolute path of its `ae`) and
`AETHER_HOME` (its root), replacing an inherited `AETHER_HOME`, since `ae` and
`aetherc` read their stdlib from `AETHER_HOME` ahead of their own install. If
the `ae` you chose is itself steered by `AETHER_HOME` to an `aetherc` of
another release, aeb stops and names both versions. `aeb --toolchain` prints
the choice and why. The helper tools aeb builds for itself are stamped with the
toolchain that built them (`tools/<name>.toolchain`) and rebuilt when it
changes. Decided 2026-11-20:

- The default is the `ae` on `PATH` when it meets `AETHER_PIN`;
  `AEB_TOOLCHAIN=pinned` is the explicit choice of the private copy.
- One toolchain per run is the rule. A target that wants a different Aether
  needs a separate `aeb` run (with its own `AETHER`) or a container.
- An `AETHER_HOME` that names a different install of the *same* version as
  the `ae` chosen is allowed (aeb normalises it to that `ae`'s root); a
  different version is refused.
- The five helpers a release bundle ships (`aeb-main`, `aeb-link`, `aeb-graph`,
  `affected-targets`, `gcheckout`) are stamped `prebuilt <tag> <platform>`,
  not with a toolchain: they are linked statically and need nothing of the
  toolchain they run under, so a bundle install keeps them for any `ae` that
  meets the pin and does not rebuild them on first run. Helpers a toolchain
  built are still rebuilt when it changes. (The bundle ships five of the
  helpers a build uses; the others, and the orchestrator of every build,
  are still compiled on the node, with the node's C compiler or aeb's zig
  fallback.)

**Don't have Aether's `ae` yet?** One line installs it (Aether's own installer,
into `~/.local`; `PREFIX=` to override, `AETHER_REF=vX.Y.Z` to pin). Aether
compiles to C, so the only prerequisites are a C compiler and GNU make — no
chicken-and-egg toolchain:

```sh
curl -fsSL https://raw.githubusercontent.com/aether-lang-dev/aether/main/get.sh | sh
```

Make sure `~/.local/bin` is on your `PATH` (the installer prints a note if it
isn't):

```sh
command -v ae || export PATH="$HOME/.local/bin:$PATH"   # add to your shell rc to persist
```

**Then install aeb** the same way — one line into the same no-sudo prefix. Like
`ae`, this is binary-first: it downloads the prebuilt, **sha256-verified** aeb
release for your platform (no compile), falling back to a source build only when
no asset exists. Pin in CI with `AEB_REF=v0.297`:

```sh
curl -fsSL https://raw.githubusercontent.com/aether-lang-dev/aeb/main/get.sh | sh
```

Or from a clone:

```sh
git clone https://github.com/aether-lang-dev/aeb.git && cd aeb && make install
```

`aeb --version` then reports the release tag it installed.

**Bootstrapping a repo that builds with aeb?** The same [`get.sh`](get.sh) is
*also a sourceable library* — the one helper that ensures **both** `ae` and
`aeb` in the right order (aeb's installer needs an `ae` to target). Executed
(`| sh`) it installs; **sourced** it just defines the functions
(`aeb_bootstrap`, `ae_ensure`, `aeb_ensure`) without running anything. So a
consumer repo's README (or CI step) carries this two-liner against its own pin —
no `bootstrap.sh` file needed:

```sh
AEBGET_SOURCE_ONLY=1 . <(curl -fsSL https://raw.githubusercontent.com/aether-lang-dev/aeb/main/get.sh)
AE_PIN=0.645.0 aeb_bootstrap        # ensures ae (>= AE_PIN) THEN aeb
```

(`AEBGET_SOURCE_ONLY=1` makes sourcing *define* the functions without installing;
without it a bare-shell `$0` makes `get.sh` execute the install immediately.)

Both tools are binary-first — prebuilt gh-release tarballs (with a runtime
`.sha256` verify on aeb), falling back to the source installers for no-asset
platforms or `AEB_FROM_SOURCE=1`.

Full guide — pinning in CI, tracking HEAD, an automation recipe — in
[docs/guides/bootstrap-from-source.md](docs/guides/bootstrap-from-source.md).

## Setup

Initialize a repo to use aeb:

```bash
aeb --init
```

This creates symlinks in `.aeb/lib/` for every shipped SDK module and
adds `.aeb/` to `.gitignore`. Safe to re-run.

## Running

```bash
# Run one target (file-based — the primary form):
aeb jpa/example/.build.ae
aeb jpa/example/.tests.ae

# Or from inside the module directory:
cd jpa/example && aeb .tests.ae

# A directory stands for the one build file in it, whatever its name
# (.build.ae, .compile.ae, ...). With several, aeb lists them and stops:
aeb jpa/model

# Synonym address (resolves to .build.ae, echoes the canonical path):
aeb jpa/example:build

# Scan mode — build every node matching a glob (the glob is REQUIRED):
aeb --scan '.tests.ae'              # every test target in the tree
aeb --since main --scan '.tests.ae' # only those impacted since `main`
```

A bare `aeb` with no target and no `--scan` is an error — aeb never builds
the whole tree implicitly; scoping is always explicit (name a target, or
`--scan '<glob>'`).

Build files declare their entrypoint as `aeb(cap)` (the capability the
trusted host injects; legacy `main()` also works) — see the examples above
and [docs/design/capability-entrypoint.md](docs/design/capability-entrypoint.md).

**A build file reaches only what it declares.** Every function in a build
file is sealed: it may use the modules and names it imports, but not a
standard module that carries ambient authority (`os`, `fs`, `io`, `file`,
`dir`, `net`, `http`, ...) unless its entrypoint names it:

```aether
import bldr
import std.os
aeb(cap, os) {                      // this build file runs commands itself
    bldr.build() {
        rc = os.system("./generate.sh")
    }
}
```

Without the `os` there, `os.system` is a compile error (`E0304`) and aeb
says what to add. aeb's SDKs and your project's own modules are admitted:
they are where commands belong. `aeb explain <file>` shows what a build file
declares. This is legibility, not a sandbox; `--sandbox` is the containment.

aeb auto-detects Podman's socket and sets `DOCKER_HOST` so TestContainers
works without a daemon.

### Sparse checkout (`aeb gcheckout`)

`aeb gcheckout` walks the `.ae`-file dependency DAG starting from a target
and adds each visited module's directory to the VCS sparse-checkout, so a
monorepo consumer can fetch only the modules they actually need.

```bash
aeb gcheckout --init                      # enable sparse-checkout, add scaffolding
aeb gcheckout add jpa/example/.tests.ae   # walk DAG from target, sparse-add each dir
aeb gcheckout add java/components/vowels  # directory form: the one build file in it
aeb gcheckout --reset                     # disable sparse-checkout
```

The walk goes through the same `extract-deps` tool the rest of `aeb` uses,
so any `.jar.ae` / `.crate.ae` / `.npm.ae` / `.nupkg.ae` / `.whl.ae`
third-party dep file is followed automatically.

> **Note** — the DAG walk is VCS-agnostic; the backend is auto-detected
> and only the *emit* differs. A `.lore/` marker selects the **Lore**
> backend (Epic Games' Rust VCS): the visited set becomes a `.lore/view`
> filter and `lore sync --view` narrows the tree. Otherwise the **git**
> backend runs `git sparse-checkout add` per dir, as before. (Lore caveat:
> `lore sync --view` narrows on *materialization* — fresh clone, a sync
> that moves the revision, or a branch switch — not retroactively on a
> static revision, so an already-materialized tree contracts on the next
> such event, not in place.) Mercurial would be a third backend of the
> same shape (`narrowhg` on the hg side); the dep-walking logic is reused
> unchanged across all of them.

### Typical output

```
aeb: 18 build + 2 dist + 17 tests
  build: rust/components/vowelbase
  build: java/components/vowelbase
  ...
  dist: java/applications/monorepos_rule
  tests: javatests/components/vowelbase
  ...
javatests/components/vowelbase: tests PASSED
```

### Test output is preserved

Each test SDK that participates writes its full stdout+stderr to
`target/<module>/test_output.log` for failure diagnosis after the
build. Terminal scrollback isn't reliable (especially in CI), so
the persisted file is the authoritative record. Currently wired
in `java.junit5`, `java.junit`, `jest.test`, `python.pytest`, and
`dotnet.test`; other SDKs are tracked for follow-up.

### Build graph visualisation (`aeb --graph`)

`aeb --graph` emits the build-file DAG as a graphviz DOT description
on stdout. `aeb --graph mermaid` emits a Mermaid flowchart suitable
for Markdown.

```bash
# Render to SVG via graphviz
aeb --graph | dot -Tsvg > deps.svg

# Render to PNG
aeb --graph | dot -Tpng > deps.png

# Embed in Markdown via Mermaid (renders inline on GitHub)
aeb --graph mermaid > deps.md
```

The graph reflects exactly what the build pipeline sees: every
dot-prefixed `.ae` target under cwd, with edges drawn from each
`dep("path")` line. No render-only data; this is the
authoritative DAG. Useful for debugging "why isn't X depending on
Y", reviewing dep changes in a PR, or onboarding someone to a
monorepo's structure.

**Coloured by the last build.** When a build has run in this tree, both
`aeb --graph` (DOT) and `aeb --graph mermaid` colour each node by that
run's outcome — read from the per-node markers under `target/.aeb/rc/`:

- **green** — invoked this run and succeeded,
- **red** — invoked and failed,
- **dimmed grey** — in the static tree but *not* executed by the last
  invocation (e.g. outside a `aeb <target>` / `--since` scope).

(mermaid renders these via `:::ok/fail/uninvoked` classes; DOT via
`[style=filled, fillcolor=…]`, so `aeb --graph … | dot -Tsvg` is coloured
too.) So the graph answers not just "what's the shape" but "what did
*this* `aeb …` actually touch, and how did it go" — executed paths vs the
muted parsed-only deps, at a glance. The DAG stays file-level (aeb doesn't
graph control flow *inside* a build body) and the muted nodes keep all
their edges — it's the same dependency graph, just tinted by the run. With
no prior build (a cold `--graph`), the graph is plain/uncoloured.
See [docs/design/graph-mermaid-run-colouring.md](docs/design/graph-mermaid-run-colouring.md).

### Build graph queries

`aeb explain`, `aeb deps`, `aeb rdeps`, `aeb query`, `aeb owners`,
`aeb path`, and `aeb why` answer read-only questions against the same
build-file DAG that `aeb --graph` renders. They scan the tree, write
`target/_aeb/_edges.txt`, print the answer, and exit before compiling or
running any target. Each takes a build file or a directory holding one.

```bash
# What a build file is and does: its type, what it says it is for
# (meta.desc), the builders it runs, whether it runs commands of its own,
# its deps and dependents, and the package coordinates it resolves
aeb explain libs/core/.build.ae

# Every target that depends on this one, directly or not:
# what to rebuild and retest when you change it
aeb rdeps libs/core

# Everything this target depends on
aeb deps apps/api/.build.ae

# Transitive dependencies of a target
aeb query 'deps(apps/api/.build.ae)'

# Transitive reverse dependencies of a target
aeb query 'rdeps(libs/core/.build.ae)'

# Owning .ae target(s) for a source path, using the same nearest
# enclosing-build-file rule as --since / --print-affected.
aeb owners apps/api/src/main/java/com/acme/Api.java

# One dependency path from a target to another target
aeb path apps/api/.dist.ae libs/core/.build.ae

# Alias for path, intended for "why does this depend on that?"
aeb why apps/api/.dist.ae libs/core/.build.ae
```

The query expression should be quoted in a shell because unquoted
parentheses are shell syntax. `deps(...)` walks dependency edges
outward; `rdeps(...)` walks reverse edges to consumers.

### Seeing what's here (`aeb --list`)

A bare `aeb` deliberately does **not** build the whole tree — scoping is
always explicit. But it no longer dead-ends: it points at `--list`.

```bash
aeb --list
```

```
sets:
  .presubmit.ae
tests:
  libs/core/.tests.ae
  apps/api/.tests.ae
build:
  libs/core/.build.ae
```

Builds nothing, reads no edges — one tree scan, grouped by the target's
own type, with named target sets first because they answer "what do I
run?".

Scoping matches every other aeb verb: the scan is rooted at CWD, so
running it from a subdirectory lists that subtree only. Because that is
easy to misread as "this is the whole repo", the listing says so
explicitly when you are below the project root:

```
# Note: targets from parent directories omitted
#       (listing is scoped to this directory; run from /path/to/repo for all)
```

### Version from the working copy (`meta.version_from_vcs`)

`meta.version("1.2.3")` is a literal, so the number lives in two places
— the tag and the build file — and drifts. `version_from_vcs` asks the
working copy instead:

```aether
import bldr
import meta (version_from_vcs)

aeb(cap) {
    bldr.build() {
        aether.program() { source("main.ae") output("hello") }
        meta.version_from_vcs("0.0.0-dev")   // 2nd arg = fallback
    }
}
```

Yields e.g. `v2.5.0` on a tagged commit, `v2.5.0-1-ge22998f-dirty` once
you have moved past it with local edits. The tag *is* the version — no
second copy, and no stamping commit polluting history.

**VCS-neutral.** aeb's root discovery already honours eight systems, and
this covers the same set rather than treating git as the default:

| Marker | Asks | Looks like |
|---|---|---|
| `.git` | `git describe --tags --dirty --always` | `v1.2.3-4-gabc1234` |
| `.hg` | `hg id -t` / `hg id -i` | `1.2.3` |
| `.svn` | `svnversion` | `1234M` |
| `.bzr` | `bzr revno` | `42` |
| `.fslckout` | `fossil info` | `abc1234567` |
| `.pijul` | `pijul log` | `abc1234567` |
| `.avn` | `avn id` | avn's own form |

Detection is by working-copy **marker**, so aeb runs one command, not
seven. Each string is that VCS's own idiom, deliberately not normalised
into a fake semver — a stamp identifies the tree it was built from, and
rewriting `r1234` as `0.0.1234` would invent precision that is not there.

The fallback (2nd argument) is used when the tree has no marker, the VCS
CLI is absent, or the command fails — an exported tarball, a fresh clone
with no tags. One-arg `version_from_vcs()` falls back to `""`.

### Post-build steps (`post_build`)

aeb has always had ways to act *before* the work — `pre_command` in
`lib/bash`, `regen(...)` in `lib/aether` (generate sources, tweak flags).
`post_build` is the other half of the sandwich: act on the **output**,
once the artifact exists.

```aether
import bldr
import java

aeb(cap) {
    bldr.build() {
        java.javac() { release("21") }

        post_build("sha256sum {target_dir}/app.jar > {target_dir}/app.jar.sha256")
        post_build("syft {target_dir}/app.jar -o spdx-json > {target_dir}/app.sbom")
        return bldr.run_post_build()
    }
}
```

Generic and SDK-agnostic — it records on the build context, not a builder
map, so it works after any builder (or none). `{target_dir}` and
`{module_dir}` are substituted so a step can address what was just built
without hardcoding a path. Steps run in declaration order.

**A failing step fails the node** (and stops the remaining steps). That is
deliberate: embedding an SBOM or signing a binary is part of the artifact
being correct, so a silent failure would be a green build that proves
nothing.

Note `run_post_build()` is called by *your* build file, not by the SDK —
which keeps the SDKs unaware of it and the feature opt-in.

### Any command, skipped when up to date (`sh.task`, `pwsh.task`)

A command that is not one of the SDKs' own builders still gets a skip if it
says what it reads and what it writes. The module is the shell the steps run
in:

```aether
import sh

aeb(cap) {
    bldr.build() {
        sh.task("tool") {
            inputs("src/**/*.c")             // globs; ** spans directories
            inputs("Makefile")
            outputs("{target_dir}/tool")
            step("make tool && cp tool '{target_dir}/tool'")
        }
    }
}
```

The second build prints `task tool up to date` and the row says
`[up-to-date]`. It runs again when an input's content changes (not its
mtime), when the command or the build file changes, when an output is
deleted or edited, or when a task in a dep ran again. A task with no outputs
always runs, and a failed one is never remembered as done.
`AEB_NO_UPTODATE=1` runs every task. Repeated `step(...)` calls run in order
as one unit: in one `/bin/sh` joined with `&&` for `sh.task`; for
`pwsh.task`, as a `.ps1` run by `pwsh -File` that stops at a failing cmdlet
or at a program's non-zero exit (`pwsh` must be on PATH). The catch is the usual one: a file the
command reads but you did not declare cannot rerun it.

Tests can skip the same way. Declare what a test step reads, and it is
skipped while that, its scripts or test binary, and its command are as they
were when every test last passed; the skipped run still reports the counts
(`2/2 PASS`, marked `[up-to-date]`). It is opt-in: with no `inputs(...)`
the tests run every time, and a failing run is never remembered. Every
SDK's test runners take it (`junit5`, `cargo test`, `pytest`, `go test`,
`bash.test`, `aether.program_test`, `maven.test`, ...). Each adds what it
actually runs to the key: the test binary, the classpath, the `--extern`
rlibs, `Cargo.lock`, `go.sum`, a dependency's built output. So a
dependency rebuilt by another node reruns the tests without being declared.
A package installed into a shared environment (a pytest venv, a gem set) is
not seen; declare the requirements file.

```aether
import bash
import bldr (inputs)

aeb(cap) {
    bldr.build() {
        bash.test() {
            script("test_cli.sh")
            inputs("lib/*.sh")       // what the scripts source
            inputs("fixtures/**")
        }
    }
}
```

### Named target sets (`.presubmit.ae`)

A dot-prefixed `.ae` file whose body is nothing but `dep(...)`
lines is a **named set of targets**. Building it builds the set.

```aether
// .presubmit.ae — what must be green before you push
import bldr

aeb(cap) {
    bldr.build() {
        dep("libs/core/.tests.ae")
        dep("apps/api/.tests.ae")
        dep("apps/web/.tests.ae")
    }
}
```

```bash
aeb .presubmit.ae
```

No flag, no registry, no special-casing — the existing rules already
allow it. Any dot-prefixed `.ae` file is a node, `dep()` is the
only edge mechanism, and the filename is the route, so `.presubmit.ae`
self-classifies as type `presubmit` and reports as
`aeb: 1 build + 1 tests + 1 presubmit`. Members run concurrently; if
one fails, the set exits non-zero.

The name is yours — `.merge-queue.ae`, `.smoke.ae`, `.release.ae`,
`.nightly.ae` all work identically, and sets may depend on sets.

Add `meta.desc("Must be green before push")` to say what the set is
for — it's the highest-value line in the file for whoever reads it next.
A set may also carry an inline guard (failed via `bldr.fail`) for a
condition that belongs to the set rather than to any member — but only a
*reproducible* one, such as a missing tool the whole set needs. The doc
works through why the guard people ask for first, "fail if the working
tree is dirty", is the wrong thing to reach for.

> **Caveat.** A set is only as honest as its members. A hand-rolled
> node that discards its exit code (`_ = os.system("...")`) reports
> success regardless — which inside a presubmit set means a green
> result that proves nothing. Prefer an SDK builder for anything a set
> depends on.

Full write-up: [`docs/design/presubmit-target-sets.md`](docs/design/presubmit-target-sets.md).

### Affected-target detection (`aeb --since`, `aeb --print-affected`)

`aeb --since <git-ref>` builds only the targets transitively
impacted by changes since `<git-ref>`. `aeb --print-affected <ref>`
lists them without building.

```bash
# CI shape: in a PR, build/test only what the PR touched.
aeb --since main
aeb --since origin/main          # vs the merge base
aeb --since HEAD~10              # vs 10 commits back

# Inspect the impact set without building (one path per line).
aeb --print-affected main
```

The walk: `git diff --name-only <ref>` → list of changed paths →
each path's owning target (nearest enclosing dir with a build
file) → reverse-dep BFS → affected target set. Targets outside
the impact set don't run.

Source-to-target ownership uses **nearest enclosing dir with a
build file**. A change to `lib/foo/src/main.c` is owned by the
nearest `.build*.ae` walking up: `lib/foo/.build.ae` if present,
else `lib/.build.ae`, else nothing. Multiple build files in one
dir (the `.build-<tag>.ae` case) all share ownership of files in
that dir.

Combines well with cache integration: targets that are affected
but cache-hit on their inputs still skip work. Telemetry shows
what built and what hit the cache.

#### Scan mode (`aeb --scan <glob>`)

The main way to build is **target mode** — you name a leaf:
`aeb path/to/.build.ae` (or a directory that resolves to one).
**Scan mode** is the explicit, scoped counterpart: `aeb --scan
'<glob>'` walks the whole tree and builds every `.ae` node whose
basename matches the glob. The glob is **required** — a bare
`aeb` with neither a target nor `--scan` is an error, so aeb
never builds the whole tree implicitly (the un-scoped posture is
exactly what `--scan` exists to forbid, and the dangerous one
under `--vet`).

The glob is POSIX fnmatch (`*`, `?`, `[abc]`) on the basename,
so it doubles as a target-type filter — and composes with
`--since` to narrow an affected set. Designed for CI shapes where
you want only one *type* of target — typically tests on a PR
check, distributions on a release tag:

```bash
# PR check: run only tests impacted by the PR. Skip .build.ae,
# .dist.ae rebuild rows.
aeb --since main --scan '.tests.ae'

# Cover convention variations (.tests.ae, .tests-it.ae, etc.)
aeb --since main --scan '.tests*.ae'

# Release pipeline: build only impacted .dist.ae packagers.
aeb --since main --scan '.dist.ae'

# All matching targets in the tree (no diff filter).
aeb --scan '.tests.ae'

# Inspect the filtered set without running it.
aeb --print-affected main --scan '.tests.ae'
```

The match is against the file's basename, so `.tests.ae`
matches both `lib/foo/.tests.ae` and `apps/bar/.tests.ae`.
Empty intersection (pattern matched nothing in the affected
set) exits 0 with a clear note — distinct from "nothing was
affected at all," which is also exit 0 but a different message.

`--scan` composes with `--since`, `--coverage`, position-
agnostic. Build telemetry rolls up across the filtered set in
one `[telemetry]` block (vs. piping `--print-affected` through
`xargs aeb`, which would produce N separate blocks and re-scan
the tree N times).

#### Shard target sets for CI (`aeb --shard`)

`--shard N/M` deterministically partitions the current build set after
`--since` and `--scan` filtering. This lets CI fan out the same aeb
selection across multiple runners while keeping aeb responsible for
stable target assignment.

```bash
# Runner 2 of 8: impacted test targets only
aeb --since main --scan '.tests*.ae' --shard 2/8

# Four-way split of all test targets under cwd
aeb --scan '.tests*.ae' --shard 1/4
aeb --scan '.tests*.ae' --shard 2/4
aeb --scan '.tests*.ae' --shard 3/4
aeb --scan '.tests*.ae' --shard 4/4
```

The shard key is the sorted target path list. Shard `1/M` receives
positions `0, M, 2M...`; shard `2/M` receives `1, M+1...`, and so on.
Empty shards exit 0 with a clear note. CI owns runner allocation and
parallel job scheduling; aeb owns the deterministic partitioning.

#### Wall-clock cap + process reaping (`aeb --timeout`)

`--timeout N` (or `AEB_TIMEOUT=N`, seconds) caps the whole build's
wall-clock. On overrun aeb terminates the build and exits **124** (the
coreutils `timeout` convention):

```bash
aeb --timeout 600                 # fail the build if it runs > 10 min
AEB_TIMEOUT=600 aeb --since main  # same, via env (CI-friendly)
```

Independently of `--timeout`, aeb runs the whole build in its **own
process group** and group-reaps it on completion — so a step that
backgrounds a server or leaks a helper can't leave a process lingering
into aeb's exit (which, under a sandboxed agent/CI harness, can
otherwise poison the exit code). This reap is always on and is a no-op
when a build leaves nothing running. Per-*step* timeouts and isolation
are a deferred design (see `docs/plans/lifecycle-plan.md` §9) — today the cap and
reap are build-wide.

#### Per-node output, and `--in-process`

By default aeb runs each build node as its **own subprocess** and
redirects that node's tool output (javac, junit, jest, cargo, …) into a
**per-node log**, so aeb's own stdout carries only its framing + the
telemetry summary — chatty tools (an SLF4J binding warning, npm notices)
no longer interleave onto it:

```bash
aeb                              # tool output → target/.aeb/logs/<label>.log
cat target/.aeb/logs/<label>.log # inspect one node's full output
aeb --in-process                 # opt out: all-in-one, tool output on stdout
```

The summary, JSON dumps, and pass/fail are identical either way (same
renderers); only the *location* of tool output differs, and a failing
node's log is surfaced inline.

Per-node runs **in parallel**: on Linux and macOS aeb's own scheduler
(built on Aether's `os.spawn_proc` / `os.wait_any`) spawns up to N ready
nodes, reaps whichever finishes first and unblocks its dependents — so
independent nodes build concurrently while deps are respected. Job count
defaults to `nproc`; cap it with `AEB_JOBS=<n>` (`AEB_JOBS=1` forces
sequential). On the polyglot sim this is **~2× faster** than the
all-in-one path, not slower.

`AEB_SCHED=make` schedules through GNU make instead: aeb emits a Makefile
(one target per node, prerequisites from the dep DAG) and runs `make -jN`.
That was the default until 2026-12-02 and still is on Windows. It costs
more per node (make starts one recipe every few milliseconds, each a shell
timing the node with `date`), about 55 ms on a 26-node no-op. If `make`
isn't on PATH it falls back to a sequential per-node loop.

Every scheduler handles a failure the same way: a node whose dep failed is
**skipped**, not run (its log says which dep failed), nodes that don't
depend on the failure keep building, and aeb exits non-zero.

> **Windows:** the emitted recipes are POSIX shell, so the `make` on
> `PATH` must be the **MSYS/MinGW** GNU make (aeb runs it via MSYS `sh`,
> never `cmd.exe`). Without it you get the serial path, which is a
> supported configuration. See
> [`docs/guides/windows-cross-platform-notes.md`](docs/guides/windows-cross-platform-notes.md) § 4.

**`AEB_SCHED=native`** asks for aeb's own scheduler on Windows too, where
it is not yet the default. Same DAG, same `.rc`/`.ms` markers, same
telemetry; no Makefile and no external `make`.

```bash
AEB_SCHED=native aeb .presubmit.ae
```

**`AEB_NODE_TIMEOUT=<secs>`** caps each node's wall clock, which
`--timeout` cannot: the whole-build watchdog kills the entire process
group, so one hung node takes healthy siblings down with it. Per-node,
only the culprit dies:

```bash
AEB_NODE_TIMEOUT=600 aeb .presubmit.ae
```

```
aeb-driver: node slow/.tests.ae exceeded AEB_NODE_TIMEOUT=6s; terminating
```

The offender's `.rc` records **137** (128+SIGKILL), distinguishing a
timeout from an ordinary failure; siblings finish normally and the
`[telemetry]` block still renders — which the whole-build timeout path
does not do at all. Native scheduler only (it warns if set without it).

**`--in-process`** (or `AEB_IN_PROCESS=1`) runs the older all-in-one
orchestrator — one process, all nodes in-process, tool output streamed
inline. Simplest to debug, and fine for small builds. Design:
[`docs/design/nodes-as-subprocesses.md`](docs/design/nodes-as-subprocesses.md).

#### Composite targets via `bldr.scan()`

Where `--scan` is the imperative one-shot ("filter to .tests.ae
right now"), `bldr.scan()` is the declarative recurring form:
commit a composite `.ae` file once, point CI at it forever.

```aether
// .all-tests.ae at the repo root
import bldr
aeb(cap) {
    bldr.build() {
        bldr.scan("**/.tests.ae")
    }
}
```

```bash
aeb .all-tests.ae --since main          # recurring CI shape
aeb .all-tests.ae --since main --coverage
```

`bldr.scan("<glob>")` expands to every matching `.ae` file at
build-graph extraction time (the same grep pass that picks up
`dep` lines), so the DAG is still grep-extractable from the
source tree — `aeb --graph`, `aeb --since`, `aeb --print-affected`
all see the expanded set.

Composes naturally with manual deps and other scans:

```aether
// .smoke-tests.ae — narrower aggregator
aeb(cap) {
    bldr.build() {
        bldr.scan("javatests/components/**/.tests.ae")
        bldr.scan("csharptests/components/**/.tests.ae")
    }
}

// .integration.ae — compose scans with explicit deps
aeb(cap) {
    bldr.build() {
        dep(".smoke-tests.ae")
        dep(".release-builds.ae")
        dep("end-to-end/.tests.ae")
    }
}
```

Implementation notes:

- Patterns are POSIX globs with `**` recursive marker (auto-prepended
  with `./` so the marker fires from depth 0). `*` is single-level.
- A `scan()` call's pattern matching its own file is silently
  excluded — self-loop avoidance.
- Zero matches is a hard error at runtime (typo protection — better
  to fail loudly than silently produce a green build that ran nothing).
- `dep` and `bldr.scan` interleave freely: dedup is automatic.

### Watch mode (`aeb --watch`)

`aeb --watch [target]` does an initial build, then watches every
source directory and re-runs aeb (against the affected-target
set) on every change. Save a file, the right things rebuild —
most cache-hit, telemetry shows what actually ran.

**Validate-then-swap.** A bad edit never leaves you stuck. If an
edited `.build.ae` no longer compiles, the rebuild aborts at the
orchestrator compile/link — *before* any node executes and writes
its `target/` — so the previous DAG and artifacts stay intact and
the last-good binaries still run. The watch prints the compile
error plus `kept the last-good build`, and stays watching; fix the
typo, save again, and the next rebuild recovers with no manual
`aeb` re-invocation. A rapid save-burst is debounced into a single
rebuild, and the loop is sequential, so the live build state is
never half-applied.

```bash
# Watch everything visible from cwd
aeb --watch

# Watch with an initial-build target
aeb --watch ae/myserver
```

Platform support:
- **Linux**: requires `inotifywait` from `inotify-tools` (apt:
  `inotify-tools`, dnf: `inotify-tools`).
- **macOS**: requires `fswatch` (`brew install fswatch`).

`target/`, `.aeb/`, and `.git/` are excluded from the watch (the
build itself writes there; including them would feedback-loop).
Per-target test output (`test_output.log`), cache markers
(`.aeb_cache`), and timestamps are also excluded.

The watch list is computed from the edges file at start; only
directories that *exist on disk* are watched, so it composes
cleanly with `aeb gcheckout`'s sparse-checkout (dirs that
sparse-checkout has hidden don't error). Re-running aeb-watch
after `aeb gcheckout add ...` picks up the newly materialised
dirs.

### Build telemetry (`[telemetry]` block)

Every `aeb` run prints a per-target summary at the end. No
configuration; no opt-in flag.

```
[telemetry]
  build:   java/components/vowelbase     1.21s [miss]
  build:   rust/components/vowelbase     0.01s [hit]
  tests:   javatests/components/vowelbase 3.03s [n/a] 17/17 PASS
  tests:   apptests/integration          5.40s [n/a] 28/30 FAIL
            - blame against demo	expected 'alice' got 'bob'
            - log shows three commits	exit 1
total: 9.65s wall
aeb: 2 build + 2 tests
```

Per-target row format: `<type>: <label> <wall>s [<cache>] <P>/<T> PASS|FAIL`

- **`<type>`** — the build file's name, verbatim: the stem between the
  leading `.` and trailing `.ae` (`.build.ae` → build, `.tests.ae` →
  tests, `.dist.ae` → dist, `.essais.ae` → essais, `.構築.ae` → 構築).
  No normalization — the summary speaks the repo's own filename
  vocabulary (see docs/design/filename-is-the-route.md).
- **`<label>`** — module path, with `:tag` suffix for tagged build
  files (see "Multiple build files per directory" above).
- **`<wall>s`** — wall time in seconds, two decimals.
- **`[<cache>]`** — content-addressed cache outcome:
  `hit` (used cached output, skipped work) /
  `miss` (cache key didn't match, ran the build) /
  `unavailable` (cache disabled or errored) /
  `n/a` (this SDK doesn't participate in caching yet).
- **`<P>/<T> PASS|FAIL`** — only on test rows. P passed of T total.
  Verdict is `FAIL` if any failed.

When a test target fails AND the SDK provides per-test detail
(currently `aether.driver_test` driven by `contrib.aeocha`),
failed test names are indented under the FAIL line with their
failure messages. Other test SDKs (jest, junit5, bash.test, etc.)
report counts only — adding per-test-name detail is per-SDK
follow-up.

The bottom-line summary (`total: 9.65s wall`) is wall-clock for
the whole build session. `aeb: 2 build + 2 tests` counts the
targets that ran (independent of cache outcome) — one `<n> <type>`
clause per distinct verbatim type, first-seen order; types with no
targets are simply not shown.

#### Skipped nodes (`bldr.skip`, `--strict-skips`)

A node that has nothing it can test on this box (a toolchain, an extension
or a runtime it needs is absent) says so with `bldr.skip(reason)` inside its
`bldr.build() { ... }` block, then returns 0:

```aether
aeb(cap, os) {
    bldr.build() {
        dep("core/.build.ae")
        if os.system("php -r 'exit(extension_loaded(\"ffi\") ? 0 : 1);'") != 0 {
            bldr.skip("ext-ffi is not loaded (install php-ffi, set extension=ffi)")
            return 0
        }
        // ... run the tests
    }
}
```

The node prints `php: SKIPPED — <reason>` and stays green, but aeb
knows it skipped: its row reads `SKIPPED` instead of `0/0 PASS`, the block
lists every skipped node and why before the verdict
(`SKIPPED: 1 target` / `  tests: php — ext-ffi is not loaded ...`), and the
telemetry JSON row carries `"skip_reason"`. An SDK's own skips
(`skip_below_jdk(N)`, an absent Erlang/LFE/Pharo/Crystal toolchain) are
recorded the same way. A hand-rolled `println("php: SKIPPED ...")` +
`return 0` is none of this: to aeb it is a pass.

`aeb --strict-skips` (or `AEB_STRICT_SKIPS=1`) makes any skip fail the run:
after the telemetry block it prints the skipped nodes and their reasons and
exits non-zero. Default off, so a skip is green unless a presubmit asks for
the stricter verdict. `itests/strict-skips.sh` pins both.

#### Machine-readable build outputs

CI systems can request JSON sidecar files without changing what aeb
prints to stdout:

```bash
aeb \
  --telemetry-json target/_aeb/telemetry.json \
  --artifacts-json target/_aeb/artifacts.json \
  --tests-json target/_aeb/tests.json
```

- **Telemetry JSON** contains the same per-target records that feed the
  `[telemetry]` block under a versioned schema: `version`, `aeb_version`,
  `since_ref`, `targets[]`, and `summary`. Each target row includes label,
  type, status, duration, cache outcome, rc, and nested test counts when
  present (`tests: null` otherwise).
- **Tests JSON** contains only test rows, with pass/fail counts,
  verdict, cache outcome, and failed-test detail when an SDK provides it.
- **Artifacts JSON** lists non-internal files found under each target's
  `target/<module>/` directory after the run, with target label, type,
  name, path, and target directory.

These files are intended for GitHub Actions, GitLab CI, Buildkite,
TeamCity, Jenkins, and other consumers that need structured data while
keeping aeb itself CI-agnostic.

### Content-addressed cache

aeb caches per-target build artifacts by hash of the inputs. Same
shape as Bazel's local cache or sccache. When inputs (sources +
flags + classpath + toolchain version) hash to a key already in
the cache, the cached artifact is restored and the build step is
skipped — `[hit]` in `[telemetry]`.

Storage:

- Default location: `~/.cache/aeb/` — XDG (`$XDG_CACHE_HOME/aeb` when set;
  override either with `$AEB_CACHE_DIR`).
- Content-addressed via sha256; entries are zlib-compressed.
- No size cap or eviction yet; users prune manually if needed.

Wired into the SDKs listed below, not every artifact-producing one (`lib/python`
reports `[n/a]` by design — a venv isn't portably cacheable; `c`, `cpp`,
`zig`, `swift`, `nim`, `d`, `crystal`, `javascript`, `pnpm`, `jest`, `webpack`
and `angular` do not use it at all; see the [SDK ladder](docs/sdk-ladder.md)):

- **`lib/aether`** — manual-path link binary
- **`lib/java`** / **`lib/kotlin`** / **`lib/scala`** / **`lib/groovy`** — `classes/` and
  `test-classes/` trees (tar+zlib)
- **`lib/maven`** — resolved classpath (separate cache from per-target)
- **`lib/ts`** — `ts.tsc` and `ts.tsc_files` out-dir tree (excludes `*.tsbuildinfo`); `mocha` is not cached
- **`lib/dotnet`** — `bin/<config>` (never `obj/`; test projects not cached)
- **`lib/go`** / **`lib/rust`** — the output binary/.so (single-file; for rust only the single cdylib)
- **`lib/clojure`** — AOT `classes/` tree (only `compile` with `main_ns`)

A cached entry holds what that step produced from its inputs and nothing
else. The JVM compile steps (`java.javac`/`javac_test`, `kotlin.kotlinc`/
`kotlinc_test`, `scala.scalac`/`scalac_test`, `groovy.groovyc`/`groovyc_test`
and `clojure.compile`'s AOT) compile into a stage of their own
(`target/.../.aeb_out/<step>/`), cache the stage, and copy it into
`classes/` / `test-classes/`, first removing the classes the same step put
there last time; so classes an older build left in a reused tree are never
stored and replayed on a hit, and a deleted or renamed source leaves no class
behind (`itests/java-cache-stale-classes.sh`,
`itests/jvm-cache-stale-classes.sh`).

When you run `aeb` twice in a row with no source changes, the
second run is mostly `[hit]` lines. When you change a single
source file, only its target and its direct downstream rebuild;
everything else stays cached. The `--coverage` flag is part of
the cache key, so coverage and non-coverage builds segregate
cleanly (you don't get a stale instrumented binary when you
asked for a clean build, or vice versa).

The cache works orthogonally to incremental-build mtimes (which
SDKs check independently). Incremental skips work that's
clearly redundant on this machine; the cache shares work across
machines via the remote cache below.

Set **`AEB_NO_CACHE=1`** to force a fresh build: aeb skips the cache
*read* (every manual-path target rebuilds) but still *writes* the
result back, so the run repopulates the cache correctly rather than
leaving a gap — unlike `rm -rf ~/.cache/aeb`, which also evicts every
unrelated good entry. Use it when the environment changed underneath a
key aeb can't see through (e.g. a system library swapped at the same
path).

#### Remote cache (shared, cross-machine)

Point `$AEB_REMOTE_CACHE_URL` at a shared store and `aeb` consults it
*behind* the local cache — transparently, with no SDK changes. On a
local miss it pulls the blob from the remote into the local store and
serves it (so the compiler never runs); on a build it writes local and
pushes the blob to the remote. The remote holds the same
zlib-compressed, sha256-sharded blobs as local, so the two are
interchangeable.

```bash
# CI runner — populate the shared cache:
AEB_REMOTE_CACHE_URL=file:///mnt/ci-cache AEB_REMOTE_CACHE_MODE=write aeb ...

# Developer — reuse CI's artifacts, read-only:
AEB_REMOTE_CACHE_URL=file:///mnt/ci-cache AEB_REMOTE_CACHE_MODE=read aeb ...
```

- **Backend (today):** a shared **filesystem** root — `file:///abs/path`
  or a plain `/abs/path` (an NFS mount, a shared CI volume, a container
  bind-mount). The equivalent of Bazel's `--disk_cache` / Buck2's disk
  cache. `http(s)://` URLs are recognised but not yet wired (HTTP/S3
  backend is next — see TODO.md).
- **Mode:** `AEB_REMOTE_CACHE_MODE` = `off` | `read` | `write` |
  `readwrite` (default `readwrite` when a URL is set). CI runners
  typically `write`; developer machines `read`.
- **Safety:** every remote operation is best-effort — a slow or
  unreachable remote degrades to a local miss / a skipped upload and
  **never fails the build**.

### Coverage (`aeb --coverage`)

Cross-cutting build flag. Today only the `aether` SDK acts on it (it passes
`--coverage` to `ae build`); every other SDK ignores it.

```bash
aeb --coverage                        # build everything with coverage
aeb --coverage <target>               # one target, with coverage
aeb --coverage --since main           # affected-targets, with coverage
```

Currently wired in `lib/aether/`:

- `aether.program`/`aether.program_test` shell-out path: appends
  `--coverage` to `ae build` (the Aether 0.115 feature). The
  driver injects `gcc --coverage` and forces `-O0 -g` for
  accurate `.ae.gcov` line attribution.
- `aether.program`/`aether.program_test` manual path (when
  `extra_source`/`link_flag`/`regen` is declared): swaps gcc's
  `-O2` for `-O0 -g --coverage`.

After running an instrumented binary, `.gcda` files appear next
to the binary. aeb does not render reports — delegate to your
preferred tool:

```bash
# graphviz / per-file gcov reports
gcov -p -b -c target/<module>/bin/<binary>-*.gcda

# HTML report via gcovr
gcovr -r . --html --html-details -o coverage.html
```

The cache key includes the coverage flag, so `aeb` and `aeb --coverage`
back-to-back both run real builds (no stale instrumented hit when
you wanted a clean build, or vice versa).

Other SDKs (java, jest, pytest, dotnet, go, rust, etc.) have
their own native coverage flows (jacoco, jest --coverage,
coverage.py, dotnet test --collect, `-cover`, llvm-cov, etc.) —
not yet wired through `aeb --coverage`. Tracked in TODO.md as
follow-up.

### Supply-chain veto & sandbox (`aeb --vet` / `--sandbox`)

A build script is itself an untrusted supply-chain surface. aeb can vet a
build before running it and contain it while it runs — enforced by the
*trusted harness*, so a `.build.ae` can't clear a verdict about itself. The
operator policy is always out-of-tree (an in-tree policy path is refused).

```bash
# Static veto before the build (AST deny-rules + coordinate allowlist):
aeb --vet [--veto-policy /etc/aeb/veto.ae] app/.build.ae

# Bring your own scanner (repeatable; non-zero exit vetoes):
aeb --vet --vet-tool 'semgrep --error .' app/.build.ae

# Vet the whole scanned set:
aeb --vet --scan '.build.ae'

# Runtime containment: run the build under a deny-by-default grant profile
# (no network, write only target/, exec only the toolchain). A denied syscall
# dies at the libc boundary regardless of how the build computed it.
aeb --sandbox [--sandbox-profile /etc/aeb/grants.ae] app/.build.ae
```

Layers (use any subset): a Tier-A tree/patch rule scan (secrets, `binding.gyp`,
`pre/postinstall` hooks, `curl|sh`, tree-size cap), an AST veto over `aetherc
--emit=ast` (deny extern/exec/net/import, a coordinate allowlist), an external
SAST hook (`--vet-tool`), and `spawn_sandboxed` runtime containment. Fail-closed
throughout. `--sandbox` is Linux-only (needs aether ≥ 0.230.0). Full design in
[docs/design/build-veto-and-sandbox.md](docs/design/build-veto-and-sandbox.md).

### Distribution metadata (`meta` SDK) and exporters (`brew`, …)

Distribution is just another target type. Declare metadata via
the `meta` SDK and an exporter closure (e.g. `brew.formula()`)
inside a `.dist.ae` file; `aeb` walks it like any other target,
running the exporter to emit the formula.

```aether
// lib/hello/.dist.ae
import bldr
import meta
import brew

aeb(cap) {
    bldr.build() {
        meta.desc("Tiny hello-world greeter")
        meta.homepage("https://example.com/hello")
        meta.license("MIT")
        meta.version("0.1.0")
        meta.url("https://example.com/dl/hello-0.1.0.tar.gz")
        meta.sha256("0123...cdef")

        brew.formula() {
            aeb_target("lib/hello/.build.ae")  // what `def install` runs
            binary("hello-world")               // optional override
        }
    }
}
```

```bash
aeb lib/hello/.dist.ae          # emits target/lib/hello/hello-world.rb
```

`meta.url` + `meta.sha256` are required (Homebrew won't accept a
formula without them); `aeb_target` is required (so `def install`
knows which target to build). Class name is auto-derived from the
binary name (hyphens become CamelCase: `hello-world` → `HelloWorld`,
overridable via `class_name(...)`). Custom test assertion via
`test_assertion("...")`.

Because distribution targets are real graph nodes, they compose
with everything else: `aeb --affected --since main` will surface
a `.dist.ae` whose upstream `meta.version` changed; `aeb --graph`
shows them; `aeb --watch` rebuilds them on file edits.

`meta.*` is the source-of-truth — future exporters
(`nix.derivation`, `deb.control`, `pkgsrc.makefile`) will read
the same fields, only adding their packaging-specific overrides
in their own closure.

### Approval checks

Approval checks are non-interactive go/no-go checks against an
external system of record. They do not pause for a human and aeb does
not store approval state. CI/CD remains responsible for human approval
UI; aeb only asks "is this artifact allowed to proceed right now?"

The evidence shape is deliberately common across backends:

```json
{
  "provider": "servicenow",
  "subject": "CHG123456",
  "ok": true,
  "approvals": [
    {"id": "person1", "approved_at": "2026-05-09T10:00:00Z", "status": "approved"},
    {"id": "person2", "approved_at": "2026-05-09T10:05:00Z", "status": "approved"},
    {"id": "person3", "approved_at": "2026-05-09T10:07:00Z", "status": "approved"}
  ],
  "failures": []
}
```

Jira status/label/field checks:

```aether
// apps/api/.dist.ae
import bldr
import approval
import approval (base_url, issue, require_status, require_label,
                 require_field, token_env)

aeb(cap) {
    bldr.build() {
        dep("apps/api/.tests.ae")

        approval.jira() {
            base_url("https://jira.example.com")
            issue("REL-1234")
            require_status("Approved")
            require_label("release-approved")
            require_field("Risk", "Accepted")
            token_env("JIRA_TOKEN")        // default if omitted
        }
    }
}
```

At runtime the builder:

- reads the token from the named environment variable
- fetches `/rest/api/2/issue/<issue>` with `curl`
- checks issue status, labels, and requested fields
- writes evidence JSON to `target/<module>/jira-approval.json`
- fails the target if any requirement is missing

Optional setters:

- `evidence("path/to/evidence.json")` — override the evidence path.
- `timeout("30")` — curl max-time in seconds.

Use Jira field IDs such as `customfield_12345` for custom fields when
Jira's REST payload does not expose a friendly field name.

For systems that expose approval rows, use the common approval grammar:

```aether
approval.servicenow() {
    base_url("https://instance.service-now.com")
    issue("CHG123456")
    require_approver("person1")
    require_approver("person2")
    require_approver("person3")
    approval_status("approved")
    token_env("SERVICENOW_TOKEN")
}
```

The path setters map native JSON to normalized evidence:

```aether
approval.http() {
    url("https://release.example.com/api/approval/release-1")
    subject("release-1")
    bearer_env("RELEASE_TOKEN")
    require_json("change.status", "approved")
    approvals_path("approvals")
    approver_id_path("id")
    approved_at_path("approved_at")
    approval_status_path("status")
    approval_status("approved")
    require_approver("person1")
    require_approver("person2")
    require_approver("person3")
}
```

Backend entry points:

- `approval.jira()` — Jira/Jira Service Management issue checks.
- `approval.servicenow()` — ServiceNow approval rows for a change.
- `approval.github()` — GitHub approval JSON via `url(...)`, or
  environment metadata via `owner(...)`, `repo(...)`, `environment(...)`.
- `approval.gitlab()` — GitLab deployment approvals via `url(...)`, or
  `project(...)` + `deployment(...)`.
- `approval.azure_devops()` — Azure DevOps checks/approvals endpoint
  via `url(...)`.
- `approval.http()` — generic bearer-token JSON endpoint.
- `approval.command()` — command prints JSON to stdout, then aeb
  verifies the same paths/approvers:

  ```aether
approval.command() {
    subject_env("CHANGE_ID")
    run("scripts/check-release-approval.sh")
    arg_env("CHANGE_ID")
    approvals_path("approvals")
    approver_id_path("id")
    approved_at_path("approved_at")
    require_approver("person1")
    require_approver("person2")
    require_approver("person3")
  }
  ```

CI systems usually provide the change/release identifier as a job
parameter. Jenkins, TeamCity, GitHub Actions, or GitLab can export
`CHANGE_ID=CHG123456`; aeb reads it through `subject_env(...)`,
`issue_env(...)`, `url_env(...)`, or passes it to local scripts with
`arg_env(...)`.

Approval scripts can also emit a plain-text attestation claim and let
aeb normalize, hash, and verify it against a Live Verify-style endpoint:

```aether
approval.attestation() {
    subject_env("CHANGE_ID")
    attestation_command("scripts/approval-attestation.sh \"$CHANGE_ID\"")
    verify_via("https://verify.example.com/c")
}
```

The attestation claim is ordinary text containing the release/change
number, approver IDs, approval timestamps, and any other audit facts:

```text
Release: R-2026-05-09
Change: CHG123456
person1: approved at 2026-05-09T10:00:00Z
person2: approved at 2026-05-09T10:05:00Z
person3: approved at 2026-05-09T10:07:00Z
```

aeb canonicalizes the text (line endings, trailing whitespace, final
newline), computes SHA-256 with `std.cryptography`, verifies
`verify_via/<hash>` with `curl`, and writes evidence containing the
canonical claim, hash, and verify URL. Future systems of record can
emit this canonical approval claim directly; current firms can bridge
through scripts.

## Dependencies

Every dependency — local module, third-party library, Maven coordinate, npm
package, NuGet package, Cargo crate, or Python wheel — is declared with a
single `dep()` call. The form of the argument distinguishes them:

```aether
// Local module (reference the dep module's directory)
dep("java/components/vowelbase/.build.ae")

// Vendored / registry third-party (reference its directory)
dep("libs/java/junit/.junit.jar.ae")
dep("libs/rust/registry/vendor/jni/.jni.crate.ae")
dep("libs/javascript/mocha/.mocha.npm.ae")
dep("libs/dotnet/Shouldly/.Shouldly.nupkg.ae")
dep("libs/python/pytest/.pytest.whl.ae")

// A package names its ecosystem: maven:, npm:, or git: for a build file
// in another repo (version from a BOM if a Maven one is omitted)
dep("maven:org.springframework.boot:spring-boot-starter-data-jpa")
dep("maven:com.github.javafaker:javafaker:1.0.2")
dep("npm:@angular/core:11.2.4")
```

A string with no scheme and a colon in it (`dep("org.x:y:1.0")`) is refused
before anything builds, with the `maven:` spelling to use instead.
`nuget:`, `cargo:` and `pypi:` are reserved and refused until an SDK reads
them. `lib/depspec` is the one place that decides what a `dep()` string
names; the graph extraction and the runtime both ask it.

All of these lines are greppable — the build graph is extracted by
scanning source files, not by compiling them. Same contract as Bazel's
`BUILD` files.

### Third-party dep files: `.ae-as-dep`

Rather than a dozen bespoke helpers (`bldr.npm_dep`, `bldr.cargo_dep`,
`bldr.lib`, …), each third-party dep is its own `.ae` file that registers
its contribution via a language-SDK builder. Examples:

```aether
// libs/java/junit/.junit.jar.ae — vendored jar
aeb(cap) {
    bldr.build() {
        java.jar_vendored("libs/java/junit/junit.jar")
    }
}
```

```aether
// libs/rust/registry/vendor/jni/.jni.crate.ae — registry Rust crate
aeb(cap) {
    bldr.build() {
        rust.crate_registry("jni~0.21.1")
    }
}
```

```aether
// libs/python/pytest/.pytest.whl.ae — pypi wheel
aeb(cap) {
    bldr.build() {
        python.wheel_registry("pytest~")
    }
}
```

Each SDK has symmetric `X_vendored` / `X_registry` builders:

| Language | Vendored              | Registry / fetched     |
|----------|-----------------------|------------------------|
| Java     | `java.jar_vendored`   | `java.jar_registry`    |
| Rust     | `rust.crate_vendored` | `rust.crate_registry`  |
| TS       | `ts.npm_vendored`     | `ts.npm_registry`      |
| .NET     | `dotnet.nuget_vendored` | `dotnet.nuget_registry` |
| Python   | `python.wheel_vendored` | `python.wheel_registry` |

Consumers don't care which — they just `dep("libs/...")`.

## Language SDKs

```aether
import java
java.javac() { release("25") source_layout("maven idiomatic") }
java.javac_test() { enable_preview() parameters() }
java.junit()          // JUnit 4
java.junit5()         // JUnit 5 / Jupiter
java.shade("com.Main", "app.jar")
```

```aether
import maven
// One Maven plugin goal as a step: aeb writes a throwaway pom with just this
// plugin and runs `mvn g:a:v:goal`, no lifecycle. The DAG decides the order.
maven.plugin("org.xolstice.maven.plugins:protobuf-maven-plugin:0.6.1", "compile") {
    config("protoSourceRoot", "{source_dir}/proto")
    config("outputDirectory", "{target_dir}/generated-sources/protobuf")
}
java.javac() { source_root("{target_dir}/generated-sources/protobuf") }
// The Maven dependency nodes `aeb mvn add` writes:
maven.jar_maven("g:a:v", "<sha256>")    // also maven.pom_maven, maven.jar_bundle, maven.mvn_repo
```

```aether
import kotlin
kotlin.kotlinc()
kotlin.kotlinc_test()
kotlin.kotlin_test("pkg.TestClassKt")
```

```aether
import go
go.go_build("c-shared", "libname.so")
go.go_test()
```

```aether
import rust
// rustc directly, one node per in-tree crate, no Cargo: dep() edges become
// --extern / -L dependency= (lib, proc-macro, cdylib, bin)
dep("crates/util/.build.ae")
rust.rustc() { crate_type("bin") }      // crate_root, edition, cfg, features
rust.rustc_test()                       // what cargo test runs: unit tests
                                        // (rustc --test), tests/*.rs, and a
                                        // lib's doc tests (rustdoc --test)
                                        // doctests("off"), integration_tests("off")
rust.rustc() { build_script("build.rs") }   // aeb runs it, as Cargo would
// crates.io: `aeb cargo add serde@1+derive` resolves once (cargo metadata)
// and writes third_party/rust/<name>/<ver>/.crate.ae per crate, pinned by
// sha256; builds then need rustc only:
dep("third_party/rust/serde/1.0.229/.crate.ae")
// or hand a crate (and its crates.io deps) to Cargo:
rust.cargo_project() { crate_name("…") edition("2021") crate_type("cdylib") }
rust.cargo_workspace() { … }    // root-level workspace Cargo.toml
rust.cargo_crate() { … }        // workspace member Cargo.toml
rust.check_workspace()
rust.test_workspace()
```

```aether
import ts
ts.tsc()
```

```aether
import scala
scala.scalac()
scala.scalac_test()
scala.munit()
```

```aether
import clojure
clojure.compile()
clojure.test()
```

```aether
import dotnet
dotnet.build_project() { … }   // generates .{name}.generated.csproj, then builds it
dotnet.test()
```

```aether
import python
python.install()           // pip install deps into venv
python.pytest()
python.package() { … }     // generate pyproject.toml and build wheel
```

```aether
import bash

bash.test() {              // exit 0 = PASS, non-zero = FAIL
    script("test_a.sh")
    script("test_b.sh")
}
bash.test()                // no script(...) → auto-discover test_*.sh
bash.test() {              // run up to 4 scripts concurrently
    jobs(4)
}
bash.test() { jobs(0) }    // 0 = auto = nproc/2

bash.test() {              // pre/post commands run around every script.
    pre_command("source setup.sh")    // pres always run before each script
    post_command("source teardown.sh") // posts always run after, pass or fail
    script("test_acl.sh")
}                           // (forces sequential mode if jobs(N>1) also set)

bash.test() {              // on_failure fires ONCE if any script fails —
    script("test_acl.sh")   //   diagnostics / notification, not cleanup.
    on_failure("echo \"FAILED: \$AEB_MODULE_DIR (\$AEB_TEST_FAILED/\$AEB_TEST_TOTAL)\"")
    on_failure("curl -X POST \$SLACK_WEBHOOK -d \"text=tests broke\"")
}                           // env: $AEB_TEST_PASSED, $AEB_TEST_FAILED,
                            // $AEB_TEST_TOTAL, $AEB_MODULE_DIR.
                            // Compatible with parallel mode (fires after).

bash.test() {                                       // structured server fixtures —
    fixture_seed("primary") {                     //   spawned per-script, env vars
        path("/tmp/myapp_data")                      //   exposed to the script,
        seed_bin("target/myapp-seed/bin/seed")       //   cleaned up after.
    }                                                //   $PRIMARY_PATH is exported
    fixture_server("primary") {                   //   to the script.
        bin("target/myapp/bin/server")
        args("demo $PRIMARY_PATH 9540 --token X")    // shell-interpolates at run time
        port(9540)                                   //   ($PRIMARY_PATH from the seed
        ready_after_ms(1500)                         //   above is visible).
    }
    script("test_acl.sh")                            // sees $PRIMARY_PATH, $PRIMARY_PORT,
}                                                    // $PRIMARY_BIN, $PRIMARY_PID.

bash.test() {                                       // multi-fixture: declare each
    fixture_seed("source")      { path("/tmp/r1") }      //   with a different name. Names
    fixture_seed("destination") { path("/tmp/r2") }      //   become env-var prefixes
    fixture_server("source")      {                       //   ($SOURCE_PORT,
        bin("target/myapp/bin/server"); port(9430); ready_after_ms(500)
    }                                                        //   $DESTINATION_PORT, …).
    fixture_server("destination") {                       // Ports are caller-chosen;
        bin("target/myapp/bin/server"); port(9431); ready_after_ms(500)
    }                                                        //   ready-check is sleep-
    script("test_replication.sh")                            //   then-go (no real probe).
}

bash.run() {               // non-test runner: codegen, asset prep, etc.
    script("gen.sh")
}
```

```aether
import aether

aether.program() {                   // shells out to `ae build` by default —
    source("main.ae")                 //   honours aether.toml [[bin]].
    output("hello")
}
aether.program() {                   // declaring any of extra_source /
    source("main.ae")                 //   link_flag / regen opts into the
    output("hello")                     //   manual aetherc + gcc path (.build.ae
    regen("ae/client/accessors.ae")   //   becomes the single source of truth,
    regen("ae/client/handlers.ae")    //   aether.toml ignored for this target).
    link_flag("-pthread")
}
                                      // regen(X.ae) runs `aetherc --emit=lib`
                                      // when the paired X_generated.c is missing
                                      // or older than X.ae, then links it in.
                                      // Capabilities (--with=net|fs|os|extern)
                                      // are worked out over the module's whole
                                      // import closure, project and std modules
                                      // alike, with aetherc's own table:
                                      // std.fs/file/dir → fs, std.net/http/
                                      // tcp/udp → net, std.os/ipc/dl → os, an
                                      // `extern` in project code → extern.

aether.program() {                   // regen_with overrides that — the
    source("main.ae")                 //   caps are then exactly what you
    output("hello")                     //   declare.
    regen_with("ae/client/auth.ae", "net,fs")
}

aether.csrc() {                      // C-SOURCE package (aether 0.357
    source("greet.ae")                //   `ae build --emit=csrc`): emits
    output("greet")                   //   greet.c + greet.h (catalog header)
    caps("net")                       //   under target/<module>/ — no gcc,
}                                     //   no host .so. Compile it anywhere:
                                      //   `cc -fPIC -shared greet.c $(ae cflags)`,
                                      //   WASM, or static-link. Publishes
                                      //   c_source / c_header / c_header_dirs /
                                      //   c_needs_aether_runtime, so a dependent
                                      //   c.program -I's the header dir and
                                      //   links libaether without extra wiring.
                                      //   caps("net,fs") → --with= opt-ins;
                                      //   omit when the module needs none.

aether.program() {                   // hand-written extras still work via
    source("main.ae")                 //   extra_source(...) — combine freely
    output("hello")                     //   with regen(...) entries.
    extra_source("legacy_helper.c")
    regen("ae/client/accessors.ae")
}
aether.program() {                   // extra_source_glob expands a glob at
    source("main.ae")                 //   build-time. Pattern is module-relative;
    output("hello")                     //   the matched files are content-hashed
    extra_source_glob("contrib/*.c")  //   into the cache key, so adding/removing
    extra_source_glob("gen/*.c")      //   matched files invalidates the cache.
}
aether.program() {                   // no_closure_regen() — for "thin Aether
    source("ui_live.ae")              //   over a C backend": the entry imports
    output("app")                       //   modules that are extern declarations
    no_closure_regen()                //   of a C ABI (ui.ae over GTK/AppKit/…).
    extra_source("backend_gtk4.c")    //   Such modules can't be --emit=lib'd, so
    extra_source("backend_extras.c")  //   the closure-regen pass is suppressed:
    link_flag("$(pkg-config --cflags --libs gtk4)")  // the entry is plain-
}                                     //   compiled, your extra_source C + flags
                                      //   link it. The closure still feeds the
                                      //   cache key; explicit regen(...) still runs.
aether.program_test() { ... }        // same as program, plus runs the binary
aether.program_test() {                   // env(K, V) — needs `import bldr (env)` —
    source("abi_tests.ae")                //   exports K=V to the test binary, e.g.
    env("MY_LIB", dep_artifact("core/.build.ae", "shared_lib"))  // a dep's .so
}                                         //   path. Repeatable.

aether.driver_test() {                    // Aether driver program that
    driver("test_app_driver.ae")           //   exercises a *separate* compiled
    output("app_driver")                   //   binary built elsewhere in the
                                           //   graph (e.g. a server, a CLI).
    binary_under_test("app") {          // The driver imports contrib.aeocha
        path("target/app/bin/app")         //   (or whatever), spawns $APP_BIN
    }                                      //   via os.run_capture, asserts
    fixture_seed("primary") {           //   about its output. Same fixture
        path("/tmp/app_data")              //   grammar as bash.test — env vars
    }                                      //   exposed to the driver are
    fixture_server("primary") {         //   $PRIMARY_PATH, $PRIMARY_PORT,
        bin("$APP_BIN")                    //   $PRIMARY_BIN, $PRIMARY_PID, plus
        args("demo $PRIMARY_PATH 9540")    //   $<NAME>_BIN (or env_var()
        port(9540)                         //   override) for each
        ready_after_ms(1500)               //   binary_under_test. Driver's exit
    }                                      //   code is the PASS/FAIL signal.
}

aether.driver_test() {                    // Custom env-var name override.
    driver("test_with_custom_env.ae")
    binary_under_test("app") {
        path("target/app/bin/app")
        env_var("APP_BINARY")              // → $APP_BINARY (vs default $APP_BIN)
    }
}
```

> **Setters need only `import bash`.** Inside a `bash.test() { ... }` block,
> a bare name such as `script` or `jobs` resolves against `bash`, the
> block's module. aeb's files once carried a second `import bash (script,
> jobs)` line for this; no Aether that aeb runs on (0.927 or later) needs
> it, and it is harmless where it remains. A function of a *different* module called bare
> inside the block still needs its own selective import: `load_bom_file`
> inside `bldr.build() { ... }` needs `import maven (load_bom_file)`.

> **Sharing code between build scripts.** A build script can't `import` a
> module just because it sits in the same directory: aeb compiles a copy of
> the script under `target/`, and imports resolve from the repo root, not
> from the script's own folder. Name the module by its path from the repo
> root instead. For `release/pins.ae` (or `release/pins/module.ae`), write
> `import release.pins` and call `pins.match_all(…)`, namespaced by the last
> segment. This works from any directory you run `aeb` in. The repo root is
> the nearest directory above with an `.aeb` marker, or failing that a VCS
> marker (`.git`, `.hg`, `.svn`, …).
>
> Functions a script defines for itself (a top-level `pin(i)` beside
> `aeb(cap)`) are private to that script, so two scripts can each define a
> helper with the same name.

For `ae add` binary-package releases, `aether.emit_binary_package()` preserves
Linux libc identities in both library and checksum names: compiler targets
`x86_64-linux-musl` and `aarch64-linux-musl` produce release triples
`linux-x86_64-musl` and `linux-arm64-musl`. Glibc keeps the existing
`linux-x86_64` / `linux-arm64` names, so both variants can coexist in one
release. Use Aether 0.838.0 or newer to consume these with libc-aware `ae add`.

## Maven / BOM support

A `.bom.ae` file at the repo root declares Maven BOMs and extra repos:

```aether
// spring-boot.bom.ae
maven_bom("org.springframework.boot:spring-boot-dependencies:4.0.4")
```

Modules load it via `load_bom_file("../../spring-boot.bom.ae")`, then
use `dep("maven:group:artifact")` with version omitted — the BOM
supplies it. Resolution is performed by `tools/aeb-resolve.jar` (aeb's own,
on bld's resolver), which caches to `~/.local/share/aeb/repo` (XDG data dir;
`$XDG_DATA_HOME/aeb/repo` when set). A resolve that cannot get everything it
was asked for fails the node; it never hands back part of a classpath.

### Maven artifacts as hashed nodes

By default `dep("maven:group:artifact:version")` resolves at build time and records
nothing. A team that wants its artifacts kept says so, in a build file or in
the `.bom.ae` its build files load:

```aether
maven_nodes("third_party/java")      // the directory is yours to name
```

From then the poms are read once and what they said is build files, one per
artifact, each with its jar's sha256.

```sh
aeb app/.build.ae        # first use: dep("maven:org.hibernate:hibernate-core:5.4.32.Final")
                         # writes third_party/java/<group dirs>/<artifact>/<version>/.jar.ae,
                         # 20 of them; review and commit
aeb --locked app/.build.ae   # writes nothing; a coordinate with no node is an error
```

`--locked` is the default when `CI` is set. `aeb mvn add <g:a:v>...` writes
the same files without a build, and a node can be named by path:

```aether
dep("third_party/java/org/hibernate/hibernate-core/5.4.32.Final/.jar.ae")
```

Each node depends on what its own pom asks for, at the version the pom
declares. Where that puts one artifact on a classpath at two versions, aeb
does not pick: the build stops, names the versions and who asked for each,
and a person writes the decision, in the node that meets it or as a default
beside the artifact (`aeb mvn add --pick <g:a>=<v>`):

```aether
dep_arbitration("org.jboss.logging:jboss-logging", "3.4.1.Final", and_not("3.3.2.Final"))
```

It covers the versions it names and no others. A BOM's managed versions are
written the same way, by aeb, into the `.bom.ae` that names the BOM. See
[docs/design/maven-nodes-and-arbitration.md](docs/design/maven-nodes-and-arbitration.md).

## Cross-language dependencies

Modules in different languages can depend on each other:

```aether
dep("rust/components/vowelbase/.build.ae")    // Java → Rust (JNI .so)
dep("kotlin/components/sonorants/.build.ae")  // Java → Kotlin (JVM classpath)
dep("go/components/nasal/.build.ae")          // Java → Go (shared library)
```

Each SDK writes artifact metadata to `target/<module>/`:

- `jvm_classpath_deps_including_transitive`
- `rust_path_deps_including_transitive` / `rust_registry_deps_including_transitive`
- `npm_deps_including_transitive` / `npm_registry_deps_including_transitive`
- `dotnet_nuget_deps_including_transitive`
- `python_pypi_deps_including_transitive` / `python_vendored_wheels_including_transitive`
- `ldlibdeps` / `shared_library_deps` (for JNI-style linking)

Downstream SDKs read these files to assemble classpaths, library paths,
Cargo.toml `[dependencies]`, `<PackageReference>`s, `pyproject.toml`
`[project.dependencies]`, and `tsconfig` path mappings.

Working cross-language chains include Java→Rust (JNI), Java→Kotlin,
Java→Go, TypeScript→Go, C#→Rust, Python→Rust (ctypes).

## Incremental builds

SDK builders check source file timestamps against a per-module timestamp
file before doing work. Unchanged modules are skipped at the compile
step; tests always re-run.

## Project layout

`aeb` itself is a bash trampoline (~600 lines — a thin dispatch core plus
opt-in feature arms for `--vet` / `--sandbox` / `--timeout` / remote-agent
dispatch and process-group reaping). It picks up `AETHER`, `AEB_HOME`, and the
working directory, optionally exports a Podman socket, and dispatches `--init` /
`gcheckout` / normal builds to the matching Aether-language tool under `tools/`.
Everything else — argument parsing, scan/target discovery, dep extraction, topo
sort, per-file compile, orchestrator generation, gcc link, exec — runs in
Aether.

A pure-Aether entrypoint, `tools/aeb-cli`, is a faithful facsimile of this bash
trampoline — full flag parity (including `--sandbox`, `--init`, `--version`), the
same supervised exec (own process group, signal forwarding, timeout, group-reap),
verified to produce identical exit code + artifacts + telemetry via the `ab.sh`
A/B harness, and it runs natively on Windows. **It may become the default `aeb`
in a future release** (retiring the bash trampoline, making `aeb` pure Aether end
to end); for now bash `aeb` is the default and `aeb-cli` the proven-equivalent
alternate. See `mingw_a_b_plan.md` and
[docs/plans/aether-runtime-needs.md](docs/plans/aether-runtime-needs.md).

```
aeb/
├── aeb                        # thin bash trampoline → tools/aeb-main
├── lib/                       # shipped SDK modules (symlinked into consumer repos)
│   ├── build/module.ae        # core: session, deps, context, artifact helpers
│   ├── java/module.ae         # language: javac, junit, junit5, shade, jar_vendored, jar_registry
│   ├── kotlin/module.ae
│   ├── go/module.ae
│   ├── rust/module.ae         # cargo_project / cargo_workspace / cargo_crate / crate_vendored / crate_registry
│   ├── ts/module.ae           # tsc, npm_vendored, npm_registry
│   ├── scala/module.ae
│   ├── clojure/module.ae
│   ├── dotnet/module.ae       # .csproj generation, nuget_vendored, nuget_registry
│   ├── python/module.ae       # pyproject.toml generation, wheel_vendored, wheel_registry
│   ├── aether/module.ae       # native Aether programs (program / program_test)
│   ├── bash/module.ae         # bash test runner (exit 0 = PASS) and non-test script runner
│   ├── approval/module.ae     # non-interactive external approval checks
│   ├── maven/module.ae        # BOM parsing, Maven resolution wrapper
│   ├── pnpm/module.ae         # pnpm-based npm resolution
│   ├── jest/module.ae
│   ├── webpack/module.ae
│   ├── angular/module.ae
│   └── container/module.ae    # OCI image builds, LXC
├── tools/                     # Aether-language tools that aeb dispatches to
│   │  # core build pipeline
│   ├── aeb-main.ae            # arg parsing, scan/target discovery, sort, exec aeb-link
│   ├── aeb-link.ae            # per-file compile + orchestrator + gcc link + exec
│   ├── aeb-driver.ae          # per-node parallel driver (emits the Makefile)
│   ├── gen-orchestrator.ae    # emits the single-binary orchestrator
│   ├── transform-ae.ae        # rewrites user .ae files for linking (pure-Aether
│   │                          #   transitive-import resolver, no shell)
│   ├── aeb-init.ae            # `aeb --init` symlink + .gitignore setup
│   ├── aeb-cli.ae             # pure-Aether entrypoint (facsimile of the bash `aeb`)
│   │  # graph / query / affected
│   ├── aeb-graph.ae           # `aeb --graph` DOT/Mermaid
│   ├── aeb-query.ae           # `aeb query/owners/path/why`
│   ├── affected-targets.ae    # `aeb --since` / `--print-affected` walk
│   ├── gcheckout.ae           # `aeb gcheckout` sparse-checkout DAG walker
│   │  # trust / containment
│   ├── aeb-vet.ae             # `aeb --vet` supply-chain veto
│   ├── aeb-sandbox.ae         # `aeb --sandbox` runtime containment (Linux)
│   ├── aeb-sbom.ae            # `aeb --resolve-only --sbom-json` dep-closure SBOM
│   ├── aeb-trace.ae           # `aeb --trace-intent` doppelganger intent trace
│   │  # remote agent (opt-in; built via `aeb tools/agent/.install.ae`)
│   ├── aeb-agent.ae           # remote build agent — RBE executor (HTTP listener; per-job toolchain container via --run-on podman)
│   ├── aeb-remote.ae          # `aeb --use-remote-agents` dispatch client
│   │  # helpers (lazy-built, pure-Aether)
│   ├── encode-name.ae         # path → C-safe identifier
│   ├── infer-type.ae          # filename suffix → build/test/dist
│   ├── file-to-label.ae       # file path → bldr.build() module label
│   ├── extract-deps.ae        # a .ae file's dep("...") edges (+ --prereqs), as a command
│   ├── aebdeps/module.ae      # the same, in-process: what aeb-main calls per node
│   ├── scan-ae-files.ae       # walk cwd for every .*.ae build file
│   ├── topo-sort.ae           # DFS post-order over the file dep graph
│   ├── mvn-to-aeb.ae          # pom.xml → .build.ae migration helper
│   ├── cargo-to-deps-ae.sh    # Cargo.toml → .crate.ae dep files (migration)
│   ├── cargo-crate-to-ae.sh   # one crate → .crate.ae (migration)
│   └── resolver/              # Maven resolver on bld (→ aeb-resolve.jar)
├── tools/container/           # aeb-ctr (compile-in-container/execute-on-host) + image
├── itests/                    # integration tests (real open-source projects)
├── README.md
└── TODO.md
```

## Example repo

[google-monorepo-sim](https://github.com/paul-hammant/google-monorepo-sim)
— a simulated Google-style monorepo with Java, Kotlin, Go, Rust, C#,
TypeScript, and Python modules, cross-language FFI, JNI, and per-language
third-party deps. Everything builds and tests from a single `aeb`
invocation.

## Unit tests (`tests/`)

Command-string builder tests for every SDK — `javac_cmd()`, `cargo_build_cmd()`,
`go_build_cmd()`, `kotlinc_cmd()`, `junit_cmd()`, `lxc_cmd()`,
`image_build_cmd()`, `dockerfile_content()`. Each test constructs a config
map and asserts the generated command string matches expectations. No
external tools needed — pure string-builder testing.

Run locally on macOS or Linux:

```bash
./tests/run.sh              # all tests
./tests/run.sh cargo        # pattern filter — runs test_cargo_cmd only
AETHER=/path/to/ae ./tests/run.sh   # override ae binary
```

Output classifies each test as `BUILD OK / RUN PASS`, `BUILD FAIL`, or
`RUN FAIL`, so it's obvious whether a failure is a regression in aeb
or an upstream Aether compiler issue. Exits non-zero on any failure.

## Integration tests (`itests/`)

Real-world open-source projects converted from their native build systems
to aeb. Upstream sources are fetched via `itests/fetch-upstream.sh`
and not committed — only the `.build.ae`, `.tests.ae`, `.dist.ae`,
`.bom.ae`, and migration-status docs are tracked. Some repositories are
pinned to a specific commit to avoid source drift against unreleased
upstream dependencies.

### spring-data-examples (Maven → aeb)

Source: [spring-projects/spring-data-examples](https://github.com/spring-projects/spring-data-examples)
(pinned to commit `cd0d2b36`)

~90 leaf modules across JPA, MongoDB, Redis, Cassandra, JDBC, R2DBC, REST,
Web, and multi-store scenarios. Replaces 107 `pom.xml` files. Uses
`java.javac()` + `java.junit5()` with a Spring Boot BOM for version
management, TestContainers for integration tests (Podman-compatible).

### nx-examples (Nx → aeb)

Source: [nrwl/nx-examples](https://github.com/nrwl/nx-examples)

13 TypeScript modules — Angular 21 (ngc), React 18 (tsc), shared
libraries, Web Components. Uses `ts.tsc` / `angular.ngc` / `jest.test`.
npm deps resolved via pnpm.

### clojure-multiproject-example (deps.edn → aeb)

Source: [adityaathalye/clojure-multiproject-example](https://github.com/adityaathalye/clojure-multiproject-example)

6 Clojure modules — shared library (grugstack), 4 Ring/Jetty/SQLite web
apps, 1 stub. Replaces `deps.edn` aliases and `build/build.clj`
orchestration. Clojure's source-path classpath model is chained
transitively via a `clojure_src_path` artifact.

### scala-cli-multi-module-demo (scala-cli → aeb)

Source: [VirtusLab/scala-cli-multi-module-demo](https://github.com/VirtusLab/scala-cli-multi-module-demo)

3 Scala 3 modules — shared library + 2 apps. The Scala 3 compiler is
invoked directly (`java -cp dotty.tools.dotc.Main`), same as javac. No
scala-cli, Bloop, Coursier, or sbt — `aeb-resolve.jar` + `java` replaces
the entire stack.

### dotnet-architecture-eShopOnWeb (.NET solution → aeb)

Source: [dotnet-architecture/eShopOnWeb](https://github.com/dotnet-architecture/eShopOnWeb)

10 .NET projects — ASP.NET Core MVC, Blazor WASM, REST API, EF Core,
xUnit. Upgraded from .NET 8 to .NET 10. aeb **generates**
`.{name}.generated.csproj` files from `.build.ae` declarations — NuGet
via `dotnet.nuget_registry`, project refs via `dep()`.

### fyne-io/fyne (Go workspace → aeb)

Source: [fyne-io/fyne](https://github.com/fyne-io/fyne)

Multi-module Go workspace. Uses `go.go_build` / `go.go_test`.

### Oxen-AI/Oxen (Rust workspace → aeb)

Source: [Oxen-AI/Oxen](https://github.com/Oxen-AI/Oxen)

Large Rust workspace; exercises `rust.cargo_workspace` and
`rust.cargo_crate`, with `Cargo.toml` generation for both the workspace
root and every member crate. `crate_registry` handles dozens of
dependencies with feature flags.

### python-monorepo-demo (Pants → aeb)

Source: [SystemCraftsman/pants-python-monorepo-demo](https://github.com/SystemCraftsman/pants-python-monorepo-demo)

A small Python monorepo. Uses `python.install` / `python.pytest` with
`.whl.ae` dep files (`python.wheel_registry` / `wheel_vendored`).
`python.package()` generates `pyproject.toml` at build time — no
hand-written packaging metadata.

### mrhdias_rust_store (Tokio → aeb)

Source: [mrhdias/store](https://github.com/mrhdias/store)

A small Tokio/axum Rust project. Single-crate `Cargo.toml` generation.

## Requirements

- [Aether](https://github.com/AetherLang/aether) compiler (`ae`) —
  recent enough to include the `hoist_loop_vars` and parameter-redeclare
  fixes in `codegen/`.
- Language toolchains for whatever you build: `javac`, `kotlinc`, `go`,
  `cargo`, `tsc`/`node`, `scala` (Scala 3 compiler jar), `clojure`,
  `dotnet` SDK, `python3`, `pnpm`, `dart` SDK, `moon` (MoonBit),
  `gleam`, `c++`/`clang++`/`g++`, `swift`, `zig`.
- For Java projects with Maven deps: build the resolver jar once —

### macOS notes

`aeb` itself works on macOS — the bash trampoline uses only POSIX-level
features and the orchestration has been ported to Aether, so nothing in
the runner path requires GNU bash or GNU coreutils. You can run
`./tests/run.sh` (the unit-test runner) straight from a vanilla macOS
install.

There is one known limitation for full multi-module builds: the link
step in `tools/aeb-link.ae` passes `-Wl,--allow-multiple-definition`,
which is GNU ld only. Apple's ld64 rejects it, and a full `./aeb` run
that links more than a handful of modules will fail with duplicate
symbol errors until that flag is platform-gated or the underlying
duplicate-symbol emission is fixed upstream in the Aether compiler.
See `TODO.md` for tracking.

Container-related SDKs also have reduced functionality on macOS:
Docker Desktop or Podman is required for image builds, and LXC is
Linux-only. All other SDKs (Java, Kotlin, Go, Rust, TypeScript, Scala,
Clojure, .NET) work identically to Linux.

  ```bash
  mvn -f tools/resolver/pom.xml package
  mv tools/resolver/target/aeb-resolve-1.0.0.jar tools/aeb-resolve.jar
  rm -rf tools/resolver/target
  ```
- For TestContainers-based tests: Docker or Podman. aeb auto-detects the
  user-level Podman socket.
