# Changelog

## v0.356 (2026-12-21)

### Fixed

- **Editing a module's `@source` C rebuilds the program.** The
  `aether.program` cache key (manual `aetherc` + gcc path) hashed every
  imported `.ae` but not the C or Objective-C those modules ship through
  `@source`, so editing only aether-ui's `backend/aether_ui_macos.m` got a
  cache hit and the old binary back, even after `rm -rf target/`. Each
  `@source` file named by the program or any module it imports is now in
  the key, with every C-family file beside it (`.h`, `.c`, `.m`, `.cpp`
  and the like): headers it includes, and `.c` files it `#include`s, as
  aether-ui's `aether_ui_control.c` does with `aether_ui_test_server.c`.
- **A header in the program's directory no longer empties the runtime `-I`
  list** on the manual `aether.program` path. The header sweep's unquoted
  `-name *.h` was globbed by the shell into the one header there, so gcc
  could not find `aether_panic.h`. aeb-link had the same guard (`set -f`)
  since 1abdb31 (2026-09-30); `lib/aether` now has it too.

## v0.355 (2026-12-21)

Release builds and bootstrap downloads fetch Aether 0.1010.0 (`AETHER_FETCH`); the floor is still 0.967.0 (`AETHER_PIN`).

### Fixed

- **A module's `@cflags` stay on its own `@source` files (Aether
  0.1010.0).** The compiler now says which module's flags each `@source`
  file takes (`// aether-source-flags:`), and aeb's manual `aether.program`
  link and `c.program` compile every such file apart with its own
  module's flags only, as `ae build` does: aether-ui's `-fobjc-arc` no
  longer reaches macae's Objective-C, and one module's `-D` no longer
  reaches another's C. On an older Aether, which writes no such lines,
  every `@source` file still takes every module's flags. The program's own
  `link_flag()` flags still reach every `@source` file, as they did when
  those compiled inside the link command (aether-ui's driver is switched on
  with `link_flag("-DAETHER_UI_WITH_DRIVER")`).

- **An `ae` run from an Aether checkout's `build/`** no longer puts every
  directory of the checkout on the `-I` list (about 1900 flags), which
  failed every `c.program` compile of generated C on Linux with
  "Argument list too long"; only its `runtime/` and `std/` go on it.

## v0.354 (2026-12-20)

Release builds and bootstrap downloads fetch Aether 0.1007.0 (`AETHER_FETCH`); the floor is still 0.967.0 (`AETHER_PIN`).

### Added

- **A module's `@cflags` and `@pkg_config` reach the build (Aether
  0.1007.0).** aeb's manual `aether.program` link and `c.program` read the
  generated C's `// aether-cflags:` and `// aether-pkg-config(-optional):`
  lines, as `ae build` does: the flags go on the compile of the generated C
  and of every `@source` file (Objective-C compiled apart included, so
  aether-ui's AppKit backend gets its `-fobjc-arc`), the libraries on the
  link. aeb runs pkg-config itself (`$PKG_CONFIG` when set), never as a
  `$(...)` string; a required package it cannot find fails the build by
  name, an optional one adds its flags and define only when found.

- **`define(NAME)` on `aether.program`** declares a build symbol, as
  `ae build -D NAME` does, for the manual aetherc compile, the regen
  compiles and the `ae build` shell-out alike; it is part of the link cache
  key. `when defined(NAME)` regions and arms, and a module's `@cflags` in
  them, follow it.

- **`rust.rustc_test` runs what `cargo test` runs.** It used to build only
  the crate root with `--test`, so a crate moved off Cargo lost its
  integration tests and doc tests and still read PASS. Now it also builds
  each `tests/*.rs` and `tests/<dir>/main.rs` as its own crate linked
  against the crate (a bin crate's binary is `CARGO_BIN_EXE_<name>`), and
  runs a lib's doc tests with `rustdoc --test`; the counts go into one row.
  Tests run from the package dir, as Cargo runs them. `doctests("off")` and
  `integration_tests("off")` opt out, as `doctest = false` and
  `autotests = false` do. Test binaries are no longer recompiled when
  nothing they are built from changed.

- **Test steps skip when up to date, opt-in.** A test builder whose build
  file declares `inputs(...)` (`import bldr (inputs)`) is skipped while
  those inputs, its scripts or test binary, its command and the build file
  are as they were when every test last passed. The skipped run records
  the same counts, so the row reads `2/2 PASS [up-to-date]`. A failing run
  is never remembered; `AEB_NO_UPTODATE=1` runs everything. In `bash.test`,
  `aether.program_test` and the project test builders (`maven.test`,
  `nim.test`, `elixir.test`, `javascript.test` with a step, ...), and every
  other SDK's test runners: java (junit, junit5, java_main, mvn_project),
  kotlin, scala, groovy, clojure, rust (cargo and rustc), go, python
  (pytest), ruby, dotnet, c, cpp, d, dart, gleam, erlang, crystal, swift,
  zig, ts (mocha), jest, julia, lfe, lua, nim, php, pharo, haskell and
  `aether.driver_test`. Each adds what it runs to the key (the test binary,
  the classpath, `--extern` rlibs, `Cargo.lock`, `go.sum`, ...), so a
  dependency rebuilt in another node reruns the tests undeclared.
  `itests/test-up-to-date.sh`.
- **`maven.plugin` skips when up to date** given `inputs(...)` and
  `outputs(...)`; the generated pom, with every `config(...)` value, is in
  the key. `itests/maven-plugin-step.sh`.
- **`tests/test_uptodate_key.ae`**: an edit to any one of 40 inputs moves
  the up-to-date key, and a file deleted from a 40-file directory output is
  seen. It fails on the code before the sort fix below; the itests, with two
  or three inputs each, did not. `itests/declared-outputs-up-to-date.sh`
  gains a 30-input case.

### Fixed

- **aeb's link of build files kept only the first `-framework`.** Its
  dedup of `@link` tokens dropped a repeated `-framework`, leaving
  `-framework A B` on the line for `@link("-framework A -framework B")`;
  pairs are now one token.
- **`c.program` relinked on the first unchanged rebuild** after a cold one
  when its Aether half imported a module that ships C: the up-to-date key
  named the shipped C from the previous build's generated C, which a cold
  build did not have. The key recorded is now that of the inputs as the
  build left them. `itests/c-program-module-source-smoke.sh`, which caught
  it, had been SKIPping on every recent Aether: its fixture broke on
  E0305 and the probe read any compile failure as an old toolchain. The
  fixture is fixed and a probe that does not compile now fails.
- **The container e2e tests use whichever engine answers,** podman or
  docker (OrbStack); a podman binary with no reachable machine failed them
  instead of skipping.

- **kotlinc_test's compile cache key now holds the test sources.** It read
  `string.split`'s array with `list.size`, so the source list it hashed was
  always empty and an edited test source was served the old test classes
  from the cache (since the cache was wired, 2026-06). Found wiring the
  test skip. `itests/jvm-cache-stale-classes.sh`.

- **An up-to-date step is no longer skipped after an input it names changed.**
  The key's input list went through a sort (`bldr._sort_unique_lines`) that
  moved lines with `strarr.get`/`strarr.set`; `set` stores a string's bytes,
  so after its second move a slot pointed into a freed string and the list
  came back with lines lost and others repeated. The key then hashed only a
  few of the step's inputs: on Linux an edit to a dropped file (sae's
  imported `lower/module.ae`, `ui/module.ae`) left `sae-driver` "up to date"
  with a binary a day old; on macOS a lost line read as the node's dir, the
  key could not be formed and the step ran every time. Every builder on the
  skip was affected (`sh.task`, `pwsh.task`, c, cpp, zig, `dart.compile`,
  `moonbit.build`, declared `inputs(...)`), and the version-sorted JDK and
  Groovy jar lists sorted the same way. Both now sort by swapping pointers.
  `itests/c-uptodate-key-inputs.sh`, `tests/test_bldr_task.ae`.
- **c's up-to-date key holds the headers beside a source outside the node's
  dir.** `**/*.h` does not follow a symlink, so the headers of a source
  reached through one (sae's `aether-ui -> ../aether-ui` backend) were left
  out, and a header edit was skipped. Each source's own dir is now named as
  `<dir>/*.h`.
- **c.program and c.aether_objects key on the Aether toolchain's content**:
  the aetherc that compiles and the `libaether.a` that links, so an upgrade
  under an unversioned path (`~/.aether/bin/aetherc`) or a dev tree rebuilt
  in place relinks.

## v0.353 (2026-12-08)

### Added

- **`bldr.skip(reason)`**, for a node with nothing it can test on this box (a
  toolchain or extension absent): prints `<dir>: SKIPPED — <reason>`, keeps
  the node green, and records the skip, so its telemetry row reads `SKIPPED`
  (not `0/0 PASS`), the block lists skipped nodes and why, and the telemetry
  JSON row carries `skip_reason`. SDK skips (`skip_below_jdk`, absent
  Erlang/LFE/Pharo/Crystal) are recorded the same way.
- **`--strict-skips` / `AEB_STRICT_SKIPS=1`**: a run in which any node
  skipped exits non-zero, naming the skipped nodes and their reasons. Default
  unchanged (a skip is green). `itests/strict-skips.sh`.

### Fixed

- **A `javac` / `javac_test` cache entry no longer stores, and replays, stale
  classes.** On a miss the step tarred its whole output dir into the cache,
  so classes an older build had left there (a renamed package in a reused
  tree) went in with it and came back on every hit, even after they were
  deleted by hand. Each step now compiles into its own stage, caches that,
  and copies it into `classes/` or `test-classes/` after removing the
  classes it wrote last time, so a deleted or renamed source also leaves no
  class behind. A hit no longer wipes the other steps' classes in a shared
  dir. `itests/java-cache-stale-classes.sh`. The same for `kotlinc`,
  `kotlinc_test`, `scalac`, `scalac_test`, `groovyc`, `groovyc_test` and
  `clojure.compile` (AOT): `itests/jvm-cache-stale-classes.sh`.

## v0.352 (2026-12-08)

### Added

- **c, cpp, zig, dart and moonbit skip a step that is up to date**, with the check
  `sh.task` uses: the key is the command text, the content of the sources
  and of every header (or `.zig`) under the node's dir, the build files, and
  the stamps of the node's dependencies; the outputs must be as the last run
  left them. `c.compile`, `c.aether_objects`, `c.generated_header`,
  `c.program`, `cpp.program`, `zig.build_pkg`, `dart.compile` and
  `moonbit.build` (with `build_artifact`). c's mtime check is gone: it
  missed a changed flag, a header, and a rebuilt dependency. The check is
  now three calls any builder can make (`bldr._uptodate_key`,
  `_uptodate_check`, `_uptodate_record`). `itests/sdk-up-to-date.sh`.

- **`inputs(...)` / `outputs(...)` for builders that write a directory or
  run a project's own build tool**: `nim.build`, `elixir.compile`,
  `haskell.build`, `erlang.compile`, `maven.install`, `javascript.build`,
  `swift.build_pkg`, `gleam.build`, `webpack.bundle`, `angular.ngc` and
  `angular.ng_build` skip when what they declare is unchanged
  (`import bldr (inputs, outputs)`). An output may be a directory; every
  file in it counts. `outputs` without `inputs` fails the node: with nothing
  to hash, an edit would be skipped.
- **`bldr.up_to_date("name") { inputs(...) outputs(...) }`**, the same skip
  for a step written in Aether in the build file: it returns 1 when up to
  date; the step calls `bldr.mark_built("name")` after writing its outputs.
  The build file is in the key, so editing the step reruns it.
  `itests/declared-outputs-up-to-date.sh`.

### Changed

- **A `*` or `**` in a task input no longer matches a name starting with
  `.`**, as in a shell glob, so `**/*.zig` stays out of `.zig-cache` and
  `.git`. Name the dot-dir to reach it (`.cfg/*.toml`).
- **`regen(...)` works out a module's capabilities over its whole import
  closure.** aetherc's `--emit=lib` gate looks at every import the module
  pulls in, std modules included, and at any `extern` in project code; aeb
  now walks the same closure, with aetherc's own table (`std.file`,
  `std.dir`, `std.udp`, `std.ipc` and `std.dl` were missing). A module aeb
  regenerates because something imports it no longer needs a
  `regen_with(...)` line. When aetherc still refuses, aeb says which caps it
  passed and how to declare them. `itests/regen-closure-caps.sh`.

## v0.351 (2026-12-05)

### Added

- **`sh.task("name") { inputs(...) outputs(...) step(...) }`: any command,
  skipped when nothing it declared has changed.** `pwsh.task` is the same
  with PowerShell steps (a `.ps1` that stops at a failing cmdlet or a
  program's non-zero exit; needs `pwsh` on PATH). The key covers the input
  files' content (globs, `**` included), the commands, the build files in the
  node's directory, and the tasks of its direct deps, so a dep that ran again
  reruns its dependents. A `touch` does not rerun it; deleting or editing an
  output does. No outputs, no skip. A failed task is never remembered as
  done. The telemetry row says `[up-to-date]`. `AEB_NO_UPTODATE=1` runs
  everything. An input you did not declare cannot rerun a task.

### Changed

- **Aether 0.967.0 is now the minimum and the version aeb fetches**
  (`AETHER_PIN` and `AETHER_FETCH`, both from 0.927.0 / 0.962.0). aeb hashes
  files with `cache.hash_file` now, since 0.967.0 removed
  `cryptography.sha256_file`.

### Fixed

- **A project's Aether packages reach aeb's own aetherc compiles.** Packages
  added with `ae add` (aether.toml `[dependencies]`) were found by `ae build`
  but not by the manual aetherc + gcc path (`link_flag`, `extra_source`) or by
  `regen()`: `unresolved import 'extra.cryptography.legacy.digest'`. aetherc
  does not read aether.toml, and a package's module root (`modules = "extra"`)
  need not be its repo name, so aeb asks `ae lib-path` in the project root and
  adds the package dirs after the root. The cache key hashes them too.

## v0.350 (2026-12-03)

Needs Aether 0.927.0 or later (was 0.898.0): sealing build files relies on
`seal except` fixes up to 0.927. Fetches 0.962.0 when it has to fetch one.

Two changes break build files. A package `dep()` must name its ecosystem:
`dep("org.x:y:1.0")` is now an error; write `dep("maven:org.x:y:1.0")`. And
a build file that uses `os`, `fs`, `io` (or another std module with ambient
authority) directly must declare it in its entrypoint: `aeb(cap, os) {`.

### Changed

- **The Maven dependency builders are `maven.<name>`.** `mvn_repo`,
  `jar_maven`, `pom_maven` and `jar_bundle` (with their setters `central`,
  `repo`, `pinned`, `excluding`) serve every JVM language, so they moved from
  `lib/java` to `lib/maven`. The `java.` spellings still work and print that
  they moved; `aeb mvn add` writes `import maven` / `maven.jar_maven(...)`.
  `java.mvn_project` stays in `lib/java`.
- **One `import` per SDK.** A bare setter inside `bash.test() { ... }`
  resolves against `bash` with only `import bash`; the second, selective
  `import bash (script, jobs)` line is unneeded on every Aether aeb runs on,
  and is gone from aeb's own build files and from what its generators write.
  It still works where you have it. A selective import remains necessary
  when the bare name belongs to a different module than its block
  (`load_bom_file` inside `bldr.build()`).
- **The native scheduler is the default on Linux and macOS.** aeb spawns
  ready nodes itself instead of generating a Makefile for `make -jN`;
  `AEB_SCHED=make` asks for make, which Windows keeps for now. Same
  failure handling (a dependent of a failed node is skipped, with its log
  saying why), and `AEB_NODE_TIMEOUT` now works without asking for native.
- **A no-op build costs about half what it did.** A 26-node no-op went from
  0.42 s to 0.21 s, and a one-file edit from 0.70 s to 0.36 s (medians of
  interleaved runs; cargo: 0.20 s and 0.29 s on the same workspace): the dep
  scan runs in-process instead of one `extract-deps` per node, `ae
  --version` is asked once per run instead of seven times, the launcher's
  freshness check is one `find` instead of a sed and a sort per module,
  the toolchain's link flags and the hashes of aetherc and libaether.a are
  kept between runs, and the scheduler change above.
- **Errors in a build file name the build file.** With an Aether that takes
  `#line` (0.962.0 or later), aeb's rewritten copy of each build
  file carries directives back to the original, so a type error or an
  undeclared `os.system` reads `--> app/.build.ae:5:16` with your own line
  under it, not a line of `target/_aeb/app__D_build_D_ae.ae`. aeb probes the
  compiler once per run; older ones are unchanged.
- **A one-line build file is sealed too.** `aeb(cap) { bldr.build() { ... } }`
  on one line was never sealed, so it could call `os.system` without
  declaring `os`.
- **A build file reaches only what it declares.** Every function in a build
  file is sealed (Aether's `seal except`): it may use what it imports, but a
  std module with ambient authority (`os`, `fs`, `io`, `file`, `dir`, `net`,
  `http`, ...) only when its entrypoint names it, `aeb(cap, os) {`. An
  undeclared `os.system(...)` is a compile error, and aeb says what to add.
  aeb's SDKs and a project's own modules are admitted. `aeb explain` shows
  what a build file declares. Legibility, not a sandbox: `--sandbox` is the
  containment. A legacy `main()` build file has no way to declare, so one
  that shells out moves to `aeb(cap, os)`.
- **A package `dep()` names its ecosystem: `maven:`, `npm:` or `git:`.** A
  bare coordinate such as `dep("org.slf4j:slf4j-api:2.0.13")` stops the build
  before anything compiles and names the spelling to use,
  `dep("maven:org.slf4j:slf4j-api:2.0.13")`; the same in a `.bom.ae`.
  `nuget:`, `cargo:` and `pypi:` are reserved and refused until an SDK reads
  them. "Has a colon, so Maven" was decided separately in five places; it is
  one module now (`lib/depspec`). Every build file in this tree is migrated.
- **Every build file in this tree says `aeb(cap)`, not `main()`**, and so do
  the files `aeb mvn add` writes. `main()` is still accepted.
- **A dependency cycle prints every edge of it**, with the edge that closes
  it marked, instead of naming one file.
- **`source_layout(...)` refuses a word it does not know**, naming the one it
  takes (`"maven idiomatic"`). Anything else used to be stored and then match
  nothing, so `source_layout("maven")` — the migration guide's own spelling,
  now corrected — compiled no sources and said nothing.
- **`--overrideDep` is now `--override-dep`**, like every other option. The
  old spelling is not kept; it is refused as an unknown option.
- **An option aeb does not know is an error (exit 2).** It used to fall
  through to the whole-tree scan, so a mistyped `aeb --rdep x` built the
  whole tree.

### Added

- **`maven.plugin("g:a:v", "goal") { config(...) }`: one Maven plugin goal
  as a step.** aeb writes a throwaway pom holding only that plugin and its
  configuration and runs that one goal, with no lifecycle; the node's place
  in the DAG decides the order. `java.javac() { source_root(dir) }` compiles
  what a generator wrote. Needs `mvn` for that step only, and fails without
  it rather than skipping.
- **Rust Tier 2: crates.io crates and build scripts, still rustc with no
  Cargo at build time.** `aeb cargo add serde@1+derive itoa` has Cargo
  resolve the closure once and writes one build file per crate (two for a
  crate needed both by a proc-macro and by your code), each pinned by its
  `.crate`'s sha256, under `third_party/rust`. A crate of yours uses one with
  `dep("third_party/rust/serde/<version>/.crate.ae")`. Build scripts, the
  crates' and your own (`rust.rustc() { build_script("build.rs") }`), are
  compiled and run by aeb with the environment Cargo gives them, and what
  they print (cfgs, env, link libraries and search paths) reaches rustc as
  Cargo would pass it. A crate whose `.crate` does not match its hash is
  refused.
- **`rust.rustc()` / `rust.rustc_test()`: Rust without Cargo, one node per
  crate.** An in-tree crate (lib, proc-macro, cdylib or bin) is compiled by
  `rustc` directly, its `--extern` and `-L dependency=` arguments coming from
  its `dep()` edges, the way `java.javac()` works with a classpath; a cdylib
  is published as a shared library for the JNI/ctypes handoff. `rustc_test()`
  builds the crate with `--test`, runs it and counts the results. A crate is
  not recompiled while rustc's own dep-info inputs and its dependencies are
  unchanged. Crates from crates.io: `aeb cargo add` (above).
- **`aeb explain <file>`**: a build file's type, what it says it is for, the
  builders it runs, any commands it runs itself, its deps and dependents, and
  the packages it resolves. **`aeb deps <file>`** and **`aeb rdeps <file>`**
  list what it depends on and what depends on it.

### Fixed

- **A stale `libaether.a` beside a current `ae` is refused up front**, naming
  the compiler's release and the archive, instead of failing with hundreds of
  `undefined reference to aether_*` lines. The old guard lived in aeb-link and
  could never fire: aeb builds its own helpers against the same archive first,
  and those failed with the raw link errors (605 of them in the test). The
  launcher now checks, before building anything, that the installed archive
  names the compiler's release (a dev tree's `build/` is not checked, as `ae`
  does not check it), and aeb-link makes the same check on what it links.
- **`--sbom-json` reads Maven coordinates from current build files.** It
  looked only for the retired `dep(b, "...")` form, so it found none in a
  build file written since the b-free DSL.

- **The Maven resolver (`aeb-resolve.jar`) is built on bld compiled from
  source at a pinned commit**, the head of rife2/bld#99, instead of bld 2.3.0
  from Maven Central. That pull request makes bld read a pom or
  `maven-metadata.xml` that begins with a byte-order mark, as Maven does, so
  the resolver's own workaround (re-fetching such a pom and writing it into
  bld's cache by reflection) is gone. Building the resolver now needs git, a
  JDK 17 or later and network access; the bld jar is cached under
  `~/.cache/aeb/bld-src/<commit>/`. When a bld release with the fix reaches
  Maven Central, `tools/resolver/.build.ae` goes back to `java.jar_pinned`.

### Faster

- **A build whose build files have not changed no longer compiles them
  again.** Every run used to turn every build file into C (transform-ae, then
  aetherc, about 0.2 s a file, one after another) and link the orchestrator
  afresh, so a 26-node no-op took about 6 s before a node ran. aeb-link now
  keeps, per build file, a key over what the compiler actually read, taken
  from aetherc's own dependency manifest (`--emit-deps`): the content of every
  module, SDK and std file in the import closure, and the absence of every
  path it looked in, so a file that would shadow an import also counts as a
  change. The orchestrator compile and the link are reused the same way. The
  26-node no-op now takes about 0.3 s; an edit recompiles only the files it
  touches. A build that says so prints `aeb-link: reused the compiled form of
  N of M build files`. `AEB_NO_FE_CACHE=1` turns it off.
  `itests/frontend-cache-invalidates.sh` pins the invalidations.

## v0.349 (2026-11-21)

Needs Aether 0.898.0 or later; fetches 0.931.0 when it has to fetch one.
One change can break a build file: a program node (`aether.program`,
`aether.program_test`) that imports a module from aeb's own `lib/` must now
say so with `lib("<aeb lib>")`; it no longer gets that directory for free.

### Fixed

- **Release bundles no longer ship `.pdb` files, and an incomplete bundle
  refuses to install.** A Windows cross-build leaves a debug-symbol file beside
  every `.exe` (2 to 3 MB each, more than half of a Windows bundle); nothing
  reads them, so `release/build-bundle.sh` removes them. `install.sh` used to
  skip a missing `lib`, `tools`, `veto`, `sandbox`, `VERSION`, `BUNDLE` or pin
  file and report success; each is now required. The bundle test builds the
  host bundle and a Windows one (where zig is present), has
  `release/check-payload.sh --bundle` judge them, and runs a build twice from
  the installed bundle to see the second run take its objects from the cache.
  `itests/prebuilt-bundle-no-rebuild.sh`.
- **The notes and docs no longer call a bundle install compiler-free.** A
  bundle's `install.sh` is a copy and needs no compiler and no `make`, and its
  five tools are not rebuilt on first run; but every build compiles and links its
  orchestrator through a C compiler (or the pinned `zig cc` aeb fetches when
  there is none, which needs the network; `AEB_NO_ZIG=1` turns that off), and
  the first build compiles eight helpers the bundle does not ship
  (`aeb-driver`, `aeb-query`, `aeb-report`, `extract-deps`, `gen-orchestrator`,
  `scan-ae-files`, `topo-sort`, `transform-ae`). The release notes, the
  bootstrap guide, the host setup guide, `AGENTS.md` and `get.sh` now say so; the
  release notes gain a "What a bundle needs on the node" paragraph.
- **An `aether.program` / `aether.program_test` node is no longer compiled with
  aeb's own `lib/` on its search path, so `import lua` in a program finds the
  package.** aeb's SDK modules are for build files, and several are named like
  the languages (`lua`, `python`, `ruby`, `go`, `java`); `aeb-link` exported
  `AEB_COMPILE_LIB` as `<aeb>/lib:<project root>` and `lib/aether` turned it into
  `--lib` flags on every program compile, ahead of the project's installed
  packages, so a program that did `import lua` for the bridge from
  `aether-guest-languages` got aeb's builder module and failed with
  `E0301 Undefined function 'lua.run'` (plain `ae build` of the same source
  worked). A program is now compiled with the project root only (the variable is
  `AEB_PROGRAM_LIB`; `AEB_COMPILE_LIB` is gone, nothing else read it) plus the
  node's own `lib()` dirs and the project's packages, which is what `ae build`
  sees. A program that imports an aeb SDK module declares it with
  `lib("${root}/lib")`: `tools/agent`, `tools/keygen` and `tools/lease`
  (`.dist.ae`), the only such nodes in this repository or the family checkouts,
  now do. `itests/program-imports-package-not-sdk.sh`;
  `asks/REPLY-lib-shadows-guest-language-bridges.md`.
- **A missing `tools/aeb-cc.sh` is an error, not a silent fallback.** `aeb-link`
  compiles the orchestrator's translation units through that script (in
  parallel, each cached by content); when the file was missing it fell back to
  one plain compile and said nothing, which is how every released aeb ran with
  the object cache off. It now stops with `aeb-link: FATAL` naming the file and
  saying that `AEB_NO_OBJ_CACHE=1` builds without the cache on purpose. (The
  script failing is a different case and still falls back, now saying so.)
  `itests/missing-cc-script-is-loud.sh`.
- **A released aeb has the scripts it runs from `tools/`, and so a working
  object cache.** `release/stage-payload.sh` deleted every executable file in
  `tools/` that was not `.ae` or `.md`, to get rid of the helpers a developer
  has built there, and so also deleted `tools/aeb-cc.sh` (aeb-link's parallel,
  content-addressed compile), `tools/aeb-watch`, `tools/container/aeb-ctr`,
  `tools/resolve-imports.sh`, `tools/cargo-*.sh` and `tools/check-workflow-env.py`
  from the payload and from every bundle. `aeb-link` went on without
  `aeb-cc.sh` and said nothing, so the object cache was off in every released
  aeb. The payload is now what git tracks under `lib/`, `tools/`, `veto/` and
  `sandbox/` (built files cannot be in it, so there is no list of what to
  delete), plus the host setup guide, which the stage step named by a path that
  does not exist (`docs/aeb-host-vm-or-container-setup.md`, under `|| true`) and
  which the release notes now point to at its real place,
  `docs/guides/aeb-host-vm-or-container-setup.md`. The release workflow's
  "source only" check, which counted executables and so approved the broken
  payload, is now `release/check-payload.sh`: every tracked runtime file is
  present with its executable bit, every `tools/` name the runtime sources
  mention is a shipped file, a helper built from a `tools/*.ae`, or named as
  built on demand, and nothing untracked is in the tree. The "prebuilt
  binaries" count in the notes counts binaries, not shell scripts.
  `itests/release-payload-contents.sh`.
- **A `java.javac` node's classpath artifact no longer grows on every re-run.**
  `javac` read the node's own `jvm_classpath_deps_including_transitive` file
  back (to keep the jars its own `jar_pinned`/`jar_vendored` calls wrote) and
  appended it to the artifact it wrote, so each re-run in the same `target/`
  added one more copy of the classes dir (`classes`, `classes:classes` on two
  lines, ...); a Kotlin consumer then saw a newline in its classpath and could
  not find any Java class. It now takes those jars from the in-memory list the
  two calls fill, as `java.shade` already did.
  `itests/java-classpath-artifact-stable.sh`;
  `asks/REPLY-java-classpath-artifact-grows-on-rerun.md`.
- **A release bundle's helpers are kept on first run, so a bundle install
  stays compiler-free.** Since v0.348 a helper with no
  `tools/<name>.toolchain` was rebuilt, and the five helpers a bundle ships
  carried none, so the first run rebuilt `aeb-main`, `aeb-link`, `aeb-graph`,
  `affected-targets` and `gcheckout` on the node, which needs a C compiler or
  aeb's zig fallback. The release now stamps each shipped helper
  `prebuilt <tag> <platform>` and writes the platform into the bundle's
  `BUNDLE`; `install.sh` carries both over. The trampoline (`aeb_fresh`) and
  `tools/aebfresh` keep such a helper when the tree's own `VERSION` and
  `BUNDLE` name the same tag and platform, for any `ae` the run accepts,
  and without comparing file times, which an unpacked or copied tree
  scrambles. They are statically linked and reach the user's `ae` only as a
  program they run, so the toolchain on the node does not matter to them.
  An unstamped file, a stamp for another platform or release, and a stamp in
  a tree with no `BUNDLE` (a development tree) are still rebuilt, as is any
  helper a toolchain built when that toolchain or a source changes. The
  bundle steps of `release.yml` are now `release/stage-payload.sh` and
  `release/build-bundle.sh`, so a test builds a bundle the way a release
  does: `itests/prebuilt-bundle-no-rebuild.sh`, and `tests/test_aebfresh.ae`.
  A bundle ships five of the helpers a build uses; the others (and the
  orchestrator, compiled for every build) are still built on the node.

### Decided (2026-11-20)

- The default toolchain stays the `ae` on `PATH` when it meets `AETHER_PIN`,
  with `AEB_TOOLCHAIN=pinned` the explicit choice. One toolchain per run is
  accepted: a target that wants a different Aether needs a separate run or a
  container. An `AETHER_HOME` naming another install of the same version stays
  allowed; only a different version is refused. README, AGENTS.md and
  `asks/two-aethers-pinned-toolchain-vs-declared-dep.md` say so.

## v0.348 (2026-11-20)

Needs Aether 0.898.0 or later, as before; fetches 0.931.0 when it has to
fetch one (was 0.898.0). aeb v0.336 and older cannot run on Aether 0.927.0
and later (their own tools pass a `ptr` where a `string` is wanted, which
the compiler now refuses), so a project moving to a current Aether needs
v0.347 or this.

### Added

- **Maven artifacts as hashed nodes.** A team that declares
  `maven_nodes("<dir>")` in a build file or the `.bom.ae` it loads gets one
  node per artifact under that directory
  (`<dir>/<group dirs>/<artifact>/<version>/.jar.ae`: coordinate, sha256,
  the edges its pom declares). `dep("maven:g:a:v")` is that node, written on first
  use; `--locked` (the default when `CI` is set) refuses to write. A
  classpath that reaches one artifact at two versions stops until
  `dep_arbitration("g:a", "<pick>", and_not("<v>, <v>"))` settles it: the
  leaf's own line, one it inherits through its `.bom.ae`, or the default
  beside the artifact. A BOM's managed versions are written as such lines.
  `aeb mvn add` does the generation by hand. Without the declaration a
  build resolves at build time as before.
  `docs/design/maven-nodes-and-arbitration.md`; jooby (core, guice, hikari,
  netty) and a Spring Data JPA example in `itests/` build this way.
- **A directory names the one build file in it.** `aeb some/dir` and
  `dep("some/dir")` mean the single dot-prefixed build file there, whatever
  its stem; two or more is an error naming them.
- **`php.test` verifies the phpunit phar.** `phpunit_phar_url` now requires
  `phpunit_phar_sha256`; the download and the check go through `lib/fetch`,
  a mismatch fails the node and deletes the file, and a URL with no digest
  is refused before any download.
- **`rust.test` and `ts.mocha` record the runner's own counts**, not 1/0 or
  0/1: cargo's `test result:` lines summed over every test binary, mocha's
  passing/failing/pending summary.
- **`aeb --toolchain`** prints which Aether a run will use and why.
- `docs/sdk-ladder.md`: per language, what aeb does itself and what it hands
  to the language's own tool, kept in step with `lib/` by
  `tools/check-sdk-ladder.py`.

### Changed

- **A Maven resolve that could not get everything fails.** It used to print
  what it had and build on with a short classpath. The resolver now exits 1
  with the missing artifacts named, the node fails and nothing is cached; a
  missing BOM file fails too.
- **`step()` together with an SDK setter is refused** in haskell, elixir,
  erlang, php and javascript blocks. One of the two used to be dropped
  without a word; the node now fails naming the setter before any tool runs.
- **`go_build` no longer runs `go mod tidy`.** A build does not rewrite
  `go.mod`; a stale one fails with the command to run.
- **`d.test` runs every test file** and reports each; it used to stop at
  the first failure.
- **`nim.build` with `test_file` runs `nim c`** per file, as its comment
  always said; `nimble build` remains the path without it.
- `AETHER_FETCH` 0.898.0 -> 0.931.0 (tracking only; the floor stays).

### Fixed

- **One aeb run builds with one Aether toolchain.** With `AETHER` unset and
  aeb's private toolchain (`AETHER_FETCH`, 0.898.0) already in its cache, the
  trampoline compiled the orchestrator with that private `aetherc` even when a
  newer `ae` was on `PATH`, while `aether.program` nodes used the `ae` on
  `PATH`; and an inherited `AETHER_HOME` naming the newer install made the
  private `aetherc` compile that install's stdlib, which aeb-link then linked
  against 0.898.0's `libaether.a` (selaenium: `undefined reference to
  dir_list_error`). The trampoline now chooses one toolchain: `AETHER` if set;
  `AEB_TOOLCHAIN=pinned` for the private copy; otherwise the `ae` on `PATH`
  when it meets `AETHER_PIN`, the private copy when it does not (fetched if
  needed, as before). It is handed to every process of the build as `AETHER`
  (absolute) and `AETHER_HOME` (its root); `lib/bldr` reads it in one place
  and takes the toolchain directory from the `aetherc` that `ae --version`
  names. An `ae` that `AETHER_HOME` steers to another release's `aetherc` is
  refused, exit 2, naming both versions. `aeb --toolchain` prints the choice.
  The helpers aeb builds for itself are stamped with the toolchain that built
  them (`tools/<name>.toolchain`, `tools/aebfresh`, the trampoline's
  `aeb_fresh`, `make install`) and rebuilt when it changes; a helper with no
  stamp, such as one from a release bundle, is rebuilt once. aeb's zig
  fallback now lives under `$AEB_CACHE_DIR` too. Tested by
  `itests/one-toolchain-per-build.sh` (two real releases, 0.898.0 and
  0.927.0; 9 of its 12 checks fail on the previous aeb).
- **A helper tool older than its source, or than a module it imports, is
  rebuilt.** In a development tree a stale prebuilt helper kept running
  after its source changed, and masked the change. `tools/aebfresh` decides
  for `aeb-main`'s lazy tools and for `aeb-link`; the trampoline does the
  same for the nine it builds. `itests/stale-helper-rebuilt.sh`.
- **Resolver reads poms as published**: one that starts with a byte-order
  mark, one with text before its first tag, and a version managed by the
  pom's own `dependencyManagement`. `javac` gets its annotation processors
  from the settled jars when nodes are kept (Lombok ran on no processor
  path).
- **`ts.tsc_files` is cached** through the same path as `ts.tsc`; it ran
  tsc on every build.
- **rust: the local-registry path is computed** from the module's real
  depth; it was right only three levels below the workspace root.
- **angular: a failed `ngc` or `ng_build` fails the node**; the exit code
  was dropped when another builder followed.

## v0.347 (2026-11-15)

### Fixed

- **`aeb .tests.ae` never reports PASS for tests that did not run.** A build
  file missing one block's closing `}` (aetherc accepts it at end of file)
  nested every later builder inside that block, where they failed quietly
  and the node printed `1/1 PASS`: nib-code's suite built 71 of 82 test
  programs. transform-ae now refuses an unclosed block, or a builder opened
  inside another builder's block, naming both lines (checked against all
  2128 dot-prefixed `.ae` files under the family's checkouts: only the
  broken file trips it), and aeb-link stops when transform-ae fails instead
  of compiling a stale file. `bldr.fail()` on a builder's config map exits 1
  instead of returning. A node's `.aeb_test_result` sums every test builder
  it ran (82 program tests read 82/82, not 1/1). Tested by
  `itests/nested-builder-not-silently-dropped.sh` (7 of 10 checks fail on
  v0.346); tests/run.sh 156/156 on macOS arm64 and ae-x64.

## v0.346 (2026-11-14)

### Changed

- **`aeb-link` compiles a fan-out's C in parallel, each object cached by
  content.** It compiled the orchestrator and every node entry file in one
  serial `gcc` call on every run, even when every node hit the cache (7:38
  for aether-ui's 171 nodes). `tools/aeb-cc.sh` now compiles each file to an
  object in parallel and caches it under `obj/` in the aeb cache directory,
  keyed on sha256 of the compiler id, flags and the preprocessed C, so a
  header or toolchain change misses and a checkout's location does not.
  `AEB_NO_OBJ_CACHE=1` and Windows keep the single invocation; a failing
  helper falls back to it for full diagnostics. aether-ui fresh clone: cold
  7:39 to 2:36, with a restored cache 7:37 to 0:31. Tested by
  `tests/test_aeb_cc.ae`; tests/run.sh 156/156 on macOS arm64, ae-x64 and
  cachyos.
## v0.345 (2026-11-14)

### Fixed

- **aeb compiles on Aether 0.914.0 and 0.915.0.** Those releases make a `ptr`
  passed where a `string` is expected a compile error (E0202, aether#3694 and
  #3696). aeb read strings out of lists and maps with `list.get` / `map.get`
  (a `ptr`) and passed them on as text in about 480 places across 80 files;
  they now use `list.get_string` / `map.get_string` (Aether 0.830.0 and
  later). No behaviour change; still built with Aether 0.898.0
  (`AETHER_PIN` == `AETHER_FETCH` unchanged). Verified: tests/run.sh 155/155 on
  macOS arm64, ae-x64 and cachyos (0.914.0), and on macOS with 0.915.0.
- **`get.sh`, the `aeb` toolchain fetch and the resolver-jar fetch survive
  GitHub's release-download endpoint failing.** `github.com/<repo>/releases/download/...`
  answered HTTP 504 for every aether asset on 2026-11-09 while the REST API
  served the same bytes. Each release-asset download (the ae and aeb bundles,
  the aeb `.sha256` sidecar, `aeb-resolve.jar`) now tries the plain URL, then
  looks the asset up in `api.github.com/.../releases/tags/<tag>` and fetches
  `/releases/assets/<id>` as `application/octet-stream`; `GITHUB_TOKEN` or
  `GH_TOKEN` is sent as a Bearer token to the API when set, and the sha256 the
  API lists is checked. POSIX sh, curl or wget, no jq. `get.sh` carries the
  function inline; the `aeb` trampoline and `lib/bldr` call
  `tools/gh-release-fetch.sh`. Tested by `itests/gh-release-fallback.sh`.

## v0.344 (2026-11-08)

### Changed

- **Aether floor and fetch raised to 0.898.0** (`AETHER_PIN` == `AETHER_FETCH`).
  On FreeBSD, aeb's own tools built with an older Aether spawned
  `sh -c -- CMD`, which FreeBSD's `/bin/sh` reads as a command named `--`, so a
  stock aeb failed at its first helper build ("`--: not found`"). Aether
  0.898.0 fixes the spawn (aether#3624); this release's binaries are built with
  it, and a source install now requires it.

## v0.343 (2026-11-07)

### Added

- **`lib/janet`: a Janet SDK.** `janet.test()`/`run()` run a script under
  `janet` (test() with no script runs `jpm test`); `deps()`/`install()` fill a
  project-local jpm tree (`tree(...)`, never the global modpath) and publish it
  on the `jpm_tree` edge; `jpm_build()`; `package()` stages `bundle(src, dest)`
  files (e.g. an FFI shared library) and publishes `package_dir`. `JANET_PATH`
  points at `<tree>/lib`; `env(K,V)` and `workdir` work as in other SDKs. A
  missing `janet`/`jpm` (or `janet-pm`) fails the node with an install hint.
  Covered by `tests/test_janet_cmd.ae`, `itests/janet-sdk.sh` and the SDK
  cold-compile smoke.

## v0.342 (2026-11-07)

### Fixed

- **aeb works on a source tree with no `.git`.** Root discovery walked up for
  `.aeb` or a VCS marker and, finding neither (a `git archive` or GitHub
  tarball extract), added no project root to the compiler's `--lib`, so a
  root-relative import such as `import core.phonenumber` failed to resolve
  (workaround was `git init`). With no marker the root now falls back to the
  directory aeb was invoked from. Behaviour with a marker is unchanged, and a
  `.git` file (worktree/submodule) was already a marker.
  `itests/markerless-root-import.sh` covers both and runs in CI.

## v0.341 (2026-11-06)

### Fixed

- **A symlinked `ae` is followed to its install.** aeb took the directory of
  `command -v ae` as the toolchain and looked for the runtime beside it, so
  with `~/.local/bin/ae -> ~/.aether/current/bin/ae` (what `ae version use`
  and get.sh leave) an older install's `~/.local/share/aether` and
  `~/.local/lib/libaether.a` beside the symlinks were compiled and linked
  against: after `ae upgrade` to 0.890.0, aeb's own build broke. Both places
  that derive the toolchain dir (`bldr._resolve_aether_dir` and aeb-main's
  handoff to aeb-link) now go through one helper that resolves the symlink
  (POSIX; Windows is unchanged). `itests/symlinked-ae-stale-sibling.sh`
  stages the layout and runs in CI.

### Changed

- **`tests/test_host_lua` uses the aether-guest-languages `lua` module.** The
  guest-language bridges left aether (`contrib.host.lua` is gone), so the
  test failed to build wherever no stale sibling aether checkout still had it.
  Its sidecar now builds against an aether-guest-languages checkout
  (`$AEB_GUEST_LANGUAGES`, a sibling, or `~/scm/...`; a clean skip without
  one) and runs the package's Lua probe first, so a host with Lua installed
  really runs it. `docs/design/guest-languages.md` and TODO.md say what
  in-process hosting from a `.build.ae` needs now (no linking: the package's
  bridge compiles in and `dlopen`s the interpreter).

## v0.340 (2026-10-30)

### Changed

- **aeb now needs Aether 0.860.0** (`AETHER_PIN` and `AETHER_FETCH`, up from
  0.855.0 and 0.856.0). An older `ae` on PATH makes aeb fetch 0.860.0 into its
  own cache.

### Fixed

- **Installing a prebuilt bundle over an older install now updates
  `AETHER_PIN` and `AETHER_FETCH`.** The bundle's `install.sh` copied neither,
  so upgrading kept the old pin: a v0.336 → v0.339 upgrade went on compiling
  build files with Aether 0.840 against a 0.860 std (294 parse errors at
  `@frees`). `make install` was unaffected. The release workflow now installs
  each bundle over a prefix with stale pins and fails if any survive. Existing
  bundle installs pick up the right pins on their next upgrade.

## v0.339 (2026-10-28)

### Changed

- **Release builds and bootstrap downloads use Aether 0.856.0**
  (`AETHER_FETCH`). 0.856.0 fixes the pure-Aether TLS client accepting a
  certificate it should reject. The minimum stays 0.855.0 (`AETHER_PIN`), so an
  `ae` 0.855 on PATH is still used as it is, with no download.

### Fixed

- **A helper tool that fails to build now stops aeb with the compiler's
  errors.** aeb builds `extract-deps`, `topo-sort` and its other helpers from
  source on first use, but sent that build's output to `/dev/null` and never
  checked for the binary. A failed build then showed up later as `topo-sort
  produced no build order for a non-empty graph`, which points at the graph.
  The usual cause is an `ae` using another Aether install's compiler or stdlib
  through an inherited `AETHER_HOME`, and the new message names it.
  `itests/helper-build-failure-visible.sh` covers this.

## v0.338 (2026-10-28)

### Changed

- **aeb now needs Aether 0.855.0** (`AETHER_PIN` and `AETHER_FETCH`). 0.855's
  std uses the new `@frees` / `@moves` extern-parameter attributes, which older
  compilers reject with `E0100 unknown extern-param attribute`, so aeb built
  against an older Aether failed whenever the project's toolchain was 0.855. An
  older `ae` on PATH makes aeb fetch 0.855.0 into its own cache, as before.

## v0.337 (2026-10-24)

### Added

- **`aether.program_test` accepts `env(K, V)`.** A test binary can be handed
  values such as a dependency's library path:
  `aether.program_test() { source("abi_tests.ae"); env("MY_LIB",
  dep_artifact("core/.build.ae", "shared_lib")) }` (with `import bldr (env)`).
  Before, such a test had to be built with `aether.program` and run by hand
  with `os.system`, which loses the test result in the summary. Without
  `env()` calls the test runs exactly as before.

## v0.336 (2026-10-24)

### Fixed

- **A program or test that links libaether keeps the system libraries
  libaether needs, `-lnghttp2` included.** They were lost when the module's
  link header was filtered, so selaenium's `aether/.tests.ae` failed to link
  on macOS and Linux. aeb now reads them from `ae cflags --libs`, as the
  orchestrator link already did, and the pkg-config fallback lists
  libnghttp2. Answered in `asks/REPLY-program-test-link-drops-nghttp2.md`.

## v0.335 (2026-10-23)

### Fixed

- **The sequential scheduler (`AEB_JOBS=1`, or no `make` on PATH) now runs a
  node's deps before the node.** It walked the edge list in its stored order,
  which starts from the requested target, so a node could run before the deps
  it builds on. A correct build could fail, or use the previous build's
  outputs.
- **Skip a node whose dep failed, under every scheduler.** `make -jN` already
  did this. The sequential loop and `AEB_SCHED=native` ran the node anyway, on
  missing or stale inputs. The skipped node's log now names the dep that
  failed. The exit code was already non-zero in every case.
- **Clear each node's result marker and log at the start of a run.** A node
  skipped this run could otherwise be reported with the previous run's
  result, or have the previous run's log printed in the failure report.

Covered by `itests/failed-dep-skips-dependents.sh` under all three
schedulers.

## v0.334 (2026-10-23)

### Fixed

- **Rename a node's own helper functions only where they appear in code.**
  aeb appends `_` to each top-level helper a node defines so two nodes can
  share a helper name. It also rewrote the name inside string literals (a
  `pin(i)` helper turned `"version pin(s)"` into `"version pin_(s)"`), in
  comments, and in other modules' calls (a node-local `trim` turned
  `string.trim(` into `string.trim_(`, which doesn't compile). The rename now
  follows Aether's lexer: strings and comments are left alone, code inside a
  string's `${…}` is still renamed, and `x.name` belongs to `x`. Covered by
  `itests/node-helper-rename-scope.sh`.

## v0.333 (2026-10-23)

### Changed

- **Use Aether 0.840.0 for bootstrap and release builds.** Both the minimum
  version (`AETHER_PIN`) and downloaded toolchain (`AETHER_FETCH`) now select
  0.840.0, including compatibility with std's retaining container stores.
- Format maintained SDK, tool, test and example sources with `ae fmt` from
  Aether 0.840.0.

### Fixed

- Keep the build session handle in node entrypoints and builder contexts,
  satisfying Aether 0.840.0's retaining container ownership checks.
- Close the build blocks in the target-set smoke test's guard fixtures so
  the checks exercise the intended guards.

## v0.332 (2026-10-22)

### Changed

- **Use Aether 0.839.0 for bootstrap and release builds.** Both the minimum
  version (`AETHER_PIN`) and downloaded toolchain (`AETHER_FETCH`) now select
  the release verified against the complete 153-test suite and all 27 tools.

## v0.331 (2026-10-22)

### Fixed

- **Compile Java packages and the build driver with Aether 0.839.0.**
  `aether.driver_test` uses distinct names for generated export strings and
  fixture list values, and the scheduler reads node names with typed string
  getters. This fixes E0200 branch-local type conflicts blocking Selaenium
  v0.12.0's release. The minimum and fetched Aether versions are unchanged.

## v0.330 (2026-10-21)

### Fixed

- **Build aeb with Aether 0.838.0.** SDKs and tools use typed string getters
  before interpolation and printing, and the agent uses the exported JSON
  constructors and encoder. `AETHER_FETCH` now selects 0.838.0 for bootstrap
  downloads and release builds; the compatible minimum remains 0.835.0.
  `make install` preserves both toolchain version files in the installed tree.

- **Linux musl binary-package assets retain their libc suffix.**
  `aether.emit_binary_package()` with `target("x86_64-linux-musl")` or
  `target("aarch64-linux-musl")` now emits `linux-x86_64-musl` /
  `linux-arm64-musl` library and checksum names. Glibc names remain unchanged,
  so publishing both variants cannot overwrite one with incompatible bytes.
  This matches Aether's `ae add` consumer fix in 0.838.0 (#17).

## v0.326 (2026-10-10)

### Added

- **`c.program` follows the modules its `aether_source()`s import.** It compiles
  the C they ship (`@source`), puts the directories of their `@c_include` headers
  on the include path, and links the libraries they declare (`@link`). It reads
  these from the generated C's `// aether-source:`, `// aether-include:` and
  `// aether-link:` lines, the way `ae build` and `aether.program` do. Toolchain-managed
  libraries are filtered, as in ae.c. Editing only a module's shipped C relinks.
  Before, a C program with an Aether half that imported such a module (sae, on
  `contrib.quickjs`) linked with undefined symbols unless its `.build.ae`
  restated the module's C with `sources()`.
  (`itests/c-program-module-source-smoke.sh`.)

### Fixed

- **`java.java_main` runs the class it is given.** Its parameter was named
  `main_class`, like lib/java's `main_class()` setter, and inside a builder body
  Aether resolves that name to the setter. Every `${main_class}` in the run
  command and its messages therefore named the setter's address, and since
  aether added its interpolation check a `.build.ae` that called
  `java.java_main` did not compile at all (E0200); 0.801 rejects lib/java for
  every importer. The parameter is now `main_cls` (and `shade()`'s too).
- **`bldr.install_launcher`'s `with_path()` reaches the wrapper.** The builder's
  local `with_path` resolved to the `with_path()` setter, so `if with_path == 1`
  compared the setter's address with 1 and the wrapper never exported BINDIR
  on PATH.
- **`fetch.git`'s `depth(N)` is honoured.** The local `depth` resolved to the
  `depth()` setter, so the clone got the setter's address, truncated to an
  int, as its depth: a C compile error under macOS clang, a meaningless
  `--depth` under gcc. (`tests/test_builder_local_shadow.ae` covers this and
  `with_path()`; `asks/builder-local-resolves-to-module-function.md` asks
  aether to scope builder locals like a plain function's.)
- **`bldr.prereq` and `bldr.publish_artifact` return 0 on every path**, and
  `aether.program`'s `@source` `.m` handling no longer re-binds a local from
  `list.get`'s pointer to a string: both broke compiles on Aether 0.801 (E0700
  missing return; E0200 re-bind, which failed aeb-agent's cold compile).
- **Editing a module imported through a `lib()` dir rebuilds the program.**
  `aether.program`'s link cache key walks the import closure, but it searched
  only the source dir and its ancestors. A module reached through a node's
  `lib()` dir, such as a sibling checkout behind a symlink (OpenDisk-ae's
  `aether-ui -> ../aether-ui`), was not hashed, and neither was anything it
  imported. After an edit to aether-ui's `ui/module.ae`, OpenDisk-ae got a
  cache hit and kept the old binary. The walk now also searches the `lib()`
  dirs, `<source_dir>/src` and the `AEB_COMPILE_LIB` entries that aetherc gets
  as `--lib`. It hashes every file an import could resolve to, so a module
  name found in two roots can cause an extra rebuild but never a stale hit.
  `std.*`/`contrib.*` are still covered by the toolchain hash.
  (`itests/import-closure-cache-smoke.sh`.)

### Changed

- **Aether floor and fetch 0.801.0.** A real floor: 0.801's missing-return
  (E0700) and stricter E0200 checks reject the aeb sources fixed above, so aeb
  now needs 0.801. See `AETHER_PIN` for what was verified.

## v0.325 (2026-10-03)

### Fixed

- **A module's `@source` `.m` compiles without the program's ARC flag.** The
  manual link is one compiler call with one flag set, and an aether-ui program
  passes `-fobjc-arc` there for its AppKit backend, so a module's `@source`
  Objective-C written for manual retain/release (macae's) failed to compile and
  OpenDisk-ae could not build. Each `@source` `.m` is now compiled on its own,
  without ARC, as `ae build` does, and its object linked. Plain C `@source`
  files are unchanged.
- **A `.build.ae` that stops compiling fails the build.** aeb-link ignored the
  exit code of each build file's aetherc compile, so after one good build a
  broken build file printed its error, linked the previous run's `.c` and
  exited 0 on the old graph. It now stops with a FATAL naming the file, and
  deletes the stale `.c`. (`itests/build-file-error-not-stale.sh`.)
- **Node functions return 0 by default.** transform-ae makes each node
  function int-typed, but Aether returns a body's last expression only for
  arrow functions, so a node without `return 0` fell off the end of an int
  function. Its status was the leftover return register: 0 on Linux x86-64,
  not on arm64 macOS, where green builds reported FAILED
  (`build-failure-visibility` and `failures-jsonl-capture` failed there).
  transform-ae now ends the node function with `return 0`; failures still
  arrive through `bldr.fail`.
- **`c.program` relinks when an imported module changes, and per output.**
  Its "not changed" check looked only at the declared sources, so editing a
  project module that an `aether_source` imports kept the old binary; it now
  walks the transitive import closure, as lib/aether's cache key already did.
  And the skip-stamp was one `.timestamp` per bin dir, so a node whose
  `output_file()` depends on the environment (sae builds `sae` and a
  driver-enabled `sae-driver` from one node) skipped whichever output it built
  second; the stamp is now `.timestamp-<output>`. Covered by
  `itests/c-program-rebuild-smoke.sh`, which fails on the old code.
- **`c.program` / `c.generated_header` give each `aether_source` its own
  object.** The generated `<stem>_gen.c/.o` was named from the source's
  basename. A builder listing several `<dir>/module.ae` files therefore wrote
  them all to one `module_gen.o`, each overwriting the last, and linked the
  survivor N times. mquickjs-port lists about 30 such modules. The stem is now
  the whole relative path (`ae/gc/module.ae` → `ae__gc__module_gen.o`;
  `../` → `up__`).

### Changed

- **Aether floor and fetch 0.766.0**, the floor shared by the whole Aether family.
- **aeb now builds on Aether 0.758+ (floor raised 0.706 -> 0.758; fetch 0.760).**
  Aether 0.758 (#2301) changed byte-payload std calls to take a `byte[]` slice
  with no separate length: `fs.write_atomic` / `write_binary`,
  `cryptography.sha256_hex` / `hmac_sha256_hex`, `encoding.base64_encode`,
  `zlib.deflate` / `inflate`, `zip.open` and the http client's `set_body`.
  `response_body_length` was removed. Every aeb call site (lib/, tools/,
  tests/, and the code gen-orchestrator emits) now passes `string.bytes(s)`.
  Separately, Aether 0.713 (#2172) enforces selective imports, so
  lib/container's narrow `import bldr (fail)` no longer resolved its
  qualified `bldr._sh*` calls; it is now a plain `import bldr`. Both
  failures stopped aeb from building at all on Aether 0.758+.

### Fixed

- **aeb compiles a module's `@source` C files (aether #2125).** A module can
  ship its own C — `@source("foo.c")` at the top of `module.ae` — and the
  compiler emits a `// aether-source: <path>` header line in the generated C,
  which `ae run`/`ae build` read and compile into the link. aeb read only the
  sibling `// aether-link:` line, so a program importing such a module linked
  with `undefined symbols` on aeb's two own-link paths (the manual
  `aether.program` path — `extra_source`/`link_flag`/`ui_backend` — and the
  fan-out orchestrator link) unless it restated the file with `extra_source()`.
  OpenDisk-ae carried exactly that workaround (two `extra_source` lines for its
  `od_stat`/`od_text` modules). Both paths now read `// aether-source:` next to
  `// aether-link:`, resolve each path (relative → the module's dir, as `ae`
  does), and compile it into the same link, deduped across TUs by canonical path
  so a source named by two modules — or spelled relative in one TU and absolute
  in another — compiles once. Transitive and `-D`-sensitive for free (codegen
  emits the header only for imports that survived). Objective-C `.m` files pass
  to the compiler as ObjC by extension (no forced `-x c`). Pinned by
  `tests/test_aether_source_files.ae` (the pure reader + resolve/dedup) and
  `itests/module-source-c-smoke.sh` (a real `@source` module built by aeb with
  no `extra_source`, cold and warm, on both link paths).

- **The fan-out orchestrator links on macOS with Homebrew libraries.**
  `_aether_published_libs` took the external libraries from `ae cflags
  --libs` but kept only the `-l` flags and dropped every `-L` directory.
  Homebrew's openssl, nghttp2 and pcre2 are keg-only, so on macOS the link
  failed with `ld: library 'ssl' not found` and the whole fan-out stopped
  (`aeb-link: FATAL — failed to link the fan-out orchestrator`). The `-L`
  directories are now kept alongside the `-l` flags.

- **aeb builds on Aether 0.713+: `file.mtime` → `fs.file_mtime`.** Aether
  0.713 (#2172) started enforcing standard-library export lists, and
  `std.file` never exported `mtime`: `file.mtime(p)` had only ever worked by
  falling through to the C symbol. On 0.713+ `tools/aeb-link.ae` failed with
  `E0303 'mtime' is not exported from module 'file'`, so `make` produced no
  `aeb-link` and every build died with `aeb-link: No such file or directory`.
  The same call sat in seven SDKs (aether, c, copy, dart, gleam, moonbit,
  python). All now call `fs.file_mtime`, the same C function exported from
  `std.fs`, with the same "0 when missing" result.

- **A fan-out with ~140 nodes could not build at all: the generated
  orchestrator blew aetherc's 50,000-token cap on a main file.**
  `gen-orchestrator` emitted the whole per-node bookkeeping (selector gate,
  rc capture, status, the telemetry record) INLINE for every node — ~360
  tokens each — so aether-ui's 138-node tree sat at 49,800 tokens and the
  next `.build.ae` anyone added failed with `source file exceeds maximum
  token limit (50000 tokens)` with no file named and nothing the author
  touched implicated (aether-ui #140). The bookkeeping is now two helpers
  emitted once (`_aeb_selected`, `_aeb_record`) and a node costs ~35 tokens:
  the same 138-node orchestrator is 7,227 tokens, headroom for well over a
  thousand nodes. Behaviour is unchanged — same selector semantics, same
  rc→`_mark_failed` marking, same record fields. Pinned by
  `tests/test_gen_orchestrator_budget.ae`, which generates a 500-node
  orchestrator (~180,000 tokens under the old scheme) and requires
  `ae check` to accept it against the real `lib/bldr`.

- **`make install` destroyed `tools/aeb-resolve.jar`, breaking every
  maven/java/scala/kotlin build.** The install does
  `rm -rf $(SHAREDIR)/tools` then `cp -R tools $(SHAREDIR)/tools`, but the
  resolver jar (and its co-located `bld-<v>.jar`) is built OUT OF BAND by
  `aeb tools/resolver/.dist.ae`, is gitignored, and does not exist in the dev
  `tools/` tree — so the copy put nothing back. The next Scala build died with
  `Unable to access jarfile .../aeb-resolve.jar` and
  `Could not find or load main class dotty.tools.dotc.Main`. This is the
  "make install keeps wiping aeb-resolve.jar" bug the surrounding comments warn
  about: the reclaim loop had been hardened, but the wholesale wipe still hit
  it. Install now stashes `tools/*.jar` across the wipe and restores them,
  preferring a freshly built `target/dist/tools/resolver/bin/*.jar`, and says
  which it did (or tells you how to build one when there is none).

### Changed

- **`scala.scalac_test` can scope test discovery with
  `source_layout("maven idiomatic")`**, rooting the search at `src/test/scala`
  the way `lib/kotlin` and `lib/groovy` already do. The default — `find` over
  the WHOLE module dir for `*Test.scala` / `*Tests.scala` / `*.test.scala` — is
  unchanged, so nobody's tests disappear; but that default sweeps in sources it
  should not own. In servirtium-vcr it compiled `scala/example`'s third-party
  CONSUMER test (which asserts it was loaded from the INSTALLED jar) into the
  in-tree suite, where it failed by design and reddened a binding that was
  fine. The root choice is the pure `_test_root_of`, covered in
  `tests/test_scala_cmd.ae`.

- **The groovyc cache key ignored source content, so edited Groovy never
  rebuilt.** `lib/groovy`'s `_write_argfile` reached into `string.split`'s
  result with `list.size`/`list.get` instead of `string.array_size`/
  `string.array_get`. That yielded size 0, so it wrote an EMPTY argfile — and
  `_cache_key_for_groovyc` hashes each source NAMED IN THAT FILE, so the key
  was computed over no sources at all. Both the prod and test argfiles were
  0 bytes. Once a class tree was cached, any later edit to a `.groovy` file was
  ignored and the stale tree was replayed: in servirtium-vcr a deliberately
  broken Groovy test kept reporting `1/1 PASS` from a class compiled minutes
  earlier, even after its node output was wiped. Only the groovy SDK has this
  helper; java/kotlin/scala were unaffected. Covered by
  `tests/test_groovy_cmd.ae`, which was itself checked by restoring the buggy
  form and watching it redden.

- **Nine test-runner builders across seven SDKs reported PASS on a failing
  suite.** `cpp.tests`, `d.test`, `swift.test`, `dart.test`, `gleam.test`,
  `jest.test`, `moonbit.test` and both JUnit runners in `java` ran the runner as
  `cmd 2>&1 | tee <log>` and took the PIPELINE's exit status as the verdict — and
  a pipeline exits with the status of its LAST command, which is `tee`, which is
  always `0`. A failing test binary, and a compiler that never produced one at
  all, both came back green. Found in the wild in the sibling servirtium-vcr
  repo: a C++ suite printed `FAILED: 1 cpp test(s)` while the leaf reported
  `1/1 PASS`, and a D binding that did not compile (an `extern(C)`
  function-pointer linkage error) also reported `1/1 PASS`, with dmd's errors
  sitting unread in the tee'd log.

  All nine now go through the new `bldr._sh_tee(cmd, out_path, rc_file)`, which
  keeps the tee'd log the summary parsers read (`swift`, `zig`, `java`, `dart`,
  `gleam` all parse counts out of it) but returns the COMMAND's status via an rc
  file. `set -o pipefail` is not available: `_sh` runs through `os.system` →
  `/bin/sh`, which is dash on Debian/Ubuntu. It **fails closed** — the rc file is
  deleted first so a stale `0` can't be inherited, and a missing or unparseable
  rc reports failure rather than inventing a pass. `java` already had this idiom
  hand-rolled inline; it now shares the helper so the two cannot drift. The pure
  string builder is covered by `tests/test_sh_tee_cmd.ae`, and the fix was
  verified end-to-end by making a real suite fail two ways (bad assertion,
  compile error) and confirming both now redden.

### Changed

- **The whole test suite propagates `std.spec`'s verdict:
  `return spec.run_summary(fw)`.** As of Aether 0.612.0, `spec.run_summary`
  *returns* its verdict (`0` all-green / `1` something failed) instead of
  `exit(1)`-ing on failure — so a bare `spec.run_summary(fw)` as `main()`'s
  last statement now silently turns a *failing* suite green (`main()`'s return
  value is the process exit status, and a dropped verdict exits `0`). All 132
  `tests/test_*.ae` were swept from the bare call to `return spec.run_summary(fw)`.
  Verified against the real 0.613.0 toolchain: a passing suite exits `0`, a
  failing one exits `1` (the returned verdict reddens), and the old bare form
  exits `0` on failure (the footgun this removes). This also fixes fan-out
  orchestration, where a node's return value is its result — an all-green suite
  used to hand back garbage. `AETHER_PIN`/`AETHER_FETCH` raised 0.609.0 → 0.613.0
  in lockstep (0.612 is the floor for the returned-verdict semantics; 0.613 adds
  the SIGPIPE-server-death and sleep-signal fixes). The `telemetry-json-smoke`
  `failtest` fixture keeps its own `return 0` — the telemetry driver judges it by
  the emitted report, not the exit code.

### Added

- **`kotlin.kotlinc_test` now does joint Java+Kotlin compilation** (`lib/kotlin`).
  For the maven-idiomatic layout it hands kotlinc the `src/test/java` sources
  alongside the `.kt` — kotlinc emits only the `.kt` classes but resolves
  symbols against the `.java`, so a module whose Kotlin fixtures reference Java
  test classes *and* whose Java tests reference the Kotlin fixtures (a true
  cycle) compiles; `javac_test` then compiles the `.java` against those `.kt`
  classes. This is what Maven's kotlin-maven-plugin does by feeding both source
  roots. Surfaced by the jooby-openapi itest (cyclic Java↔Kotlin fixtures);
  harmless when the sources don't cross-reference (jooby-test's independent
  Kotlin test still compiles). Gets jooby-openapi's mixed test set compiling
  (65/69, with `debug("all")` for its asm bytecode reader).

- **`aeb why-rebuilt <target> [ref]` — explain what would rebuild a target and
  why.** The VCS-facing complement to the existing graph queries (`aeb query
  'deps(t)'`/`'rdeps(t)'`, `owners`, `path`, `why`): it computes the changed
  inputs (`git diff` vs `ref`, default HEAD, plus untracked files) and, for
  each change that lands in the target's dependency closure, prints the changed
  file, its owning node, and the dependency path from the target down to it —
  so "why is this rebuilding when I touched *that*?" is one command, not a
  manual `owners` + `path` chase. Reports "up to date" when nothing in the
  closure changed. Pure graph + `git diff`, read-only, in `tools/aeb-query.ae`
  (new `whyrebuilt` mode) + `tools/aeb-main.ae` (`--why-rebuilt` / bare
  `why-rebuilt` subcommand). A future cache-key-diff version will also explain
  a bare `[miss]` once the cache records its key inputs.

- **`aether.csrc(b)` — distributable C-source packages (consumes aether 0.357's
  `ae build --emit=csrc`).** A new builder in `lib/aether` that emits
  `<name>.c` (portable generated C) + `<name>.h` (catalog header with the
  `aether_<fn>()` prototypes) under `target/<module>/` and stops — no gcc, no
  host `.so`. The consumer compiles it wherever (`cc -fPIC -shared <name>.c
  $(ae cflags)`, WASM, static link) — the compile-on-install / source-registry
  primitive the zsync packaging ask anticipated
  (`asks/aeb-build-fetch-and-emit-lib-for-zsync-so.md`). Setters: `source`
  (default `<moduledir>.ae`), `output` (default source minus `.ae`), new
  `caps(csv)` → `--with=<csv>`. Publishes `c_source` / `c_header` /
  `c_header_dirs` (the `c.generated_header` include-dir contract, so a
  dependent `c.program` -I's it for free) / `c_needs_aether_runtime` (so
  c.program's libaether link logic fires). Deliberately a SEPARATE builder,
  not an `emit()` mode on `aether.program` — a csrc node publishes no
  `program_binary`, and program's downstream consumers
  (`build.program_binary_of`) must never find a half-populated node; same
  reasoning that made `tinygo_lib` its own builder. Rides the shared
  `_shell_out_ae_build` (now takes an emit-flags param), so
  `AEB_COMPILE_CONTAINER` per-step delegation works unchanged; `--coverage`
  is suppressed on emit-mode builds (nothing to instrument — no gcc step).
  Pure helpers `ae_csrc_flags` / `csrc_default_output` tested in
  `tests/test_aether_csrc_cmd.ae`; smoke-proven end-to-end (emit → standalone
  `gcc -c $(ae cflags)` → `nm` shows the `aether_greet` catalog export).

- **`fetch.git(b)` — the go-get-alike (clone a pinned repo, build a target under
  it).** A new `lib/fetch` builder that `git clone --branch <ref>`s a repo into a
  pinned working tree, verifies `HEAD == commit(...)`, and **FAILS LOUD on drift**
  (the git analogue of `fetch`'s `sha256` pin). Shells out to `git` (no libgit
  dep), same as the agent's autoclone. Setters: `repo` (req), `into` (req),
  `ref` (branch/tag), `commit` (the reproducibility pin — strongly recommended;
  unpinned warns), `depth` (shallow). Idempotent re-run skips the re-clone when
  an existing tree's HEAD satisfies the pin; publishes `fetched_git_dir`. Proven
  end-to-end: pulls `../zsync` pinned → builds `cmd/zsync/.build.ae` under the
  fetched tree → runnable `zsync` binary; bad-pin path fails the build (exit 1).
  See `asks/aeb-build-fetch-and-emit-lib-for-zsync-so.md`.

- **`dep(b, "git:…")` + `build.pkg_dep` — a git coordinate as a first-class dep.**
  The go-get-alike inside `dep()`: `git:<repo>[@ref]#<dir:name>[=sha]`. The
  `git:` classifier branch fires BEFORE the maven `:` test (a coordinate is
  colon-heavy). Two surfaces, one resolver: `dep("git:…")` (terse, joins the
  `npm:`/maven: family) and `build.pkg_dep(b, "repo@ref", "dir:name")` (readable
  two-arg verb). Resolution is fetch-at-extract (model A): `tools/extract-deps`
  clones the pinned repo into `target/_pkg/<slug>/` and emits the root-relative
  `.name.ae` path, so the dep DAG points at a real on-disk target; the runtime
  `build._git_dep` does the same clone idempotently. The synonym resolves via the
  existing `.name.ae` literal-type rule (`cmd/zsync:zsync` →
  `cmd/zsync/.zsync.ae`) rooted at the fetched tree — so a repo's `.name.ae` files
  are its explicit buildable-target surface. **Supply-chain:** `=sha` is the
  contract (per the `tj-actions` March-2025 tag-repoint class); PIN MISMATCH is
  enforced at BOTH the extract and runtime layers and fails the build (exit 1).
  Slug uses `-` not `@` (aeb's `encode_name` symbol encoder handles `/ - .` but
  not `@`). Parser unit-tested (`tests/test_git_coord_parse.ae`, 26 assertions).
  Proven against `../zsync`. See `asks/dep-git-coordinate.md`,
  `asks/ae-add-implicating-an-aeb-target.md`.

- **Ladder Rung 3 — requester `--prereqs → image → dispatch` (RBE per-job-image,
  live-green).** `aeb-remote` (the `--use-remote-agents` requester) now runs
  `aeb --prereqs <target>`, picks the dominant toolchain token, and maps it to
  its image via the convention `<lang>:<ver>` → `aeb-tc:<lang>-<ver>`, passing
  that into the dispatch's `image` field (the agent gates it via
  `--allow-image`). Whole-target cut (one image per build; per-node fan-out is
  Rung 4). New pure helpers `prereq_to_image` + `dominant_prereq` in `lib/agent`
  (`tests/test_prereq_image_map.ae`, 13 assertions); `AEB_IMAGE` forces an image,
  `AEB_NO_IMAGE=1` disables derivation; the trampoline exports `AEB_SELF` so the
  `--prereqs` re-invocation hits the same aeb. Proven live end to end on bazzite:
  `prereq rust:1.75 → image aeb-tc:rust-1.75` → lease → dispatch → veto-pass →
  build in the `aeb-tc:rust-1.75` container → `remote build PASSED` rc=0. See
  `docs/design/agent-container-ladder.md`.

- **`aether.program` per-node `lib(dir)` setter — extra aetherc `--lib` search
  dir.** The Aether-side twin of `include_dir` (gcc `-I`). A node whose source
  `import`s sibling modules from a repo subdir OTHER than its source dir / root
  can now add that dir to aetherc's module search path:
  `lib("${root}/aevg")`. Works on BOTH compile paths — the default `ae build`
  shell-out and the manual `aetherc`+gcc path (the `no_closure_regen`/
  `extra_source` case) — appending repeated `--lib <dir>` AFTER the env-derived
  `AEB_COMPILE_LIB`, so a node only ADDS to the search path, never loses it.
  Relative → source_dir, absolute passthrough (include_dir's rule); folded into
  the link cache key (a changed sibling module on the lib path invalidates);
  container compile path rewrites the dirs `root/…→/work/…`. `program_test`/
  `driver_test` get it free (same `_build_binary` path). Unblocks moving a
  project's app *sources* into per-app dirs that import shared sibling modules
  (the aether-ui aevg migration). Pure helpers unit-tested
  (`tests/test_aether_lib_dirs.ae`, 9 assertions). See
  `asks/aether-program-per-node-lib-search-path.md`.

- **Agent-driven per-job container builds (`run_on=podman`
  `--all-in-container`) — Remote Build Execution (RBE).** To a developer this is
  RBE: a thin client dispatches a build, it runs on a remote executor with the
  right toolchain, the result returns — no local toolchain. One root-level
  `aeb-agent` on an immutable host now builds a node of a (polyglot) repo in a
  per-job toolchain container summoned for that dispatch and dropped (`--rm`)
  after — the host needs only podman, no toolchains. (aeb's executors are
  sovereign lease-gated agents, node-granular — same DX, different contract from
  hyperscale RBE; see `docs/comparisons/aeb-vs-bazel.md`.) A dispatch names the toolchain image (`"image"` field, gated by
  `--allow-image`); the agent verifies the lease, vetoes, then runs the build
  in that image. The existing compile-in-container/execute-on-host duality runs
  per-node steps on the host (right when the host has runtimes to execute
  against, e.g. host-Python); the new `--all-in-container` flag instead runs the
  WHOLE build in one `podman run` of the image — required for a toolchain that
  lives ONLY in the image (a rust `cargo` / go / javac build on a toolchain-less
  host). Proven end-to-end against `google-monorepo-sim` on bazzite: a dispatch
  for the rust node (`aeb-tc:rust-1.75`) returns `result:pass` with
  `libvowelbase.so` carrying its JNI symbol. See
  `docs/design/agent-container-ladder.md` for the climb and
  `docs/guides/aeb-agent-operating.md` for operation.
- **Cross-buildtype dep-artifact reads (`lib/build` `_read_dep_artifact`).** A
  dep whose producer wrote under a non-`build` buildtype (e.g. a vendored rust
  crate node `.<name>.crate.ae` → `target/<type>/<dir>`) is now found even after
  the orchestrator rewrites the dep list to bare dirs: when the exact-type path
  misses, fall back to `target/*/<dir>/<artifact>`. Fixes a clean build dropping
  a vendored crate's path-dep from the generated `Cargo.toml` (`cargo` then
  failing on the missing crate) — surfaced because an ephemeral container forces
  a clean build that a stale local `target/` had masked.
- **`aeb-keygen` on PATH via the remote-agent kit.** `aeb tools/remote-agent/.install.ae`
  now installs `aeb-keygen` alongside `aeb-agent` + `aeb-lease`, so the
  lease-secret generator is reachable (it produces the required
  `aeb-secret-v1:` envelope; a bare `openssl rand` is refused at agent startup).
- **Agent reaps dispatch-spawned processes (`keep_alive` opt-out).** The
  raw-command path (`run_on=host`/`vm`) now runs each dispatch command in its own
  process group and reaps survivors on return (TERM→grace→KILL) — a backgrounded
  server can no longer outlive its dispatch or wedge the build slot. A dispatch
  that needs a long-lived server (the driver-gate "serve then drive" case) sets
  `"keep_alive": true`; the verdict then reports `"kept_alive": true` so the
  caller owns teardown.
- **`make install` self-heals a tree poisoned by a prior `sudo make install`.**
  Before the rebuild loop, any root-owned `tools/*` binary (left by a past sudo
  run into the per-user `~/.local` prefix) is reclaimed, instead of the next
  non-sudo install dying cryptically at the linker (`ld: can't write output
  file`).
- **Remote build cache — shared filesystem backend.** `lib/cache` now
  consults a shared remote *behind* the local store, transparently (no
  SDK changes — every SDK already calls `cache.get`/`put`). On a local
  miss it pulls the blob from the remote into the local store and serves
  it; on a build it writes local and pushes the blob to the remote. Local
  and remote hold the same zlib-compressed, sha256-sharded blobs, so they
  are interchangeable CAS. Configure with `AEB_REMOTE_CACHE_URL`
  (`file:///abs/path` or a plain path — an NFS mount, a shared CI volume,
  a bind-mount; the equivalent of Bazel `--disk_cache` / Buck2 disk
  cache) and `AEB_REMOTE_CACHE_MODE` (`off`|`read`|`write`|`readwrite`,
  default `readwrite` when a URL is set — CI runners `write`, dev
  machines `read`). Every remote op is best-effort and never fails the
  build. `http(s)://` URLs are recognised but not yet wired (HTTP/S3
  backend is next). Covered by `tests/test_remote_cache.ae` and the
  two-machine end-to-end `tests/test_remote_cache_roundtrip.ae`.
- **Content-addressed cache wired into every artifact-producing SDK.**
  Previously only `lib/aether`, `lib/java`, and `lib/maven` participated
  in the `lib/cache` (sha256+zlib) store; now `lib/kotlin`, `lib/scala`,
  `lib/ts`, `lib/dotnet`, `lib/go`, `lib/rust`, and `lib/clojure` do too,
  so warm rebuilds restore the compiled artifact and skip the compiler,
  reporting `[hit]` in `[telemetry]`. Each follows the `lib/java`
  reference: a pure `_cache_key_for_<sdk>` (toolchain version + command
  string + sorted per-source hashes + dep-artifact content) gates
  `cache.get`/`cache.put`; cross-language metadata artifacts are always
  recomputed, never cached. SDK-specific guards: `lib/ts` excludes
  `*.tsbuildinfo` and only caches a non-empty out-dir (so a project
  tsconfig redirecting output never false-hits); `lib/dotnet` caches
  `bin/<config>` only (never the non-portable `obj/`) and skips test
  projects (`dotnet test --no-build` needs `obj/`); `lib/go` and
  `lib/rust` cache the single output binary/.so. `lib/python` is `n/a`
  by design (a venv isn't portably cacheable). Shared helpers
  (`_tar_dir`, `_untar_into`, `_read_argfile_lines`, `_dir_nonempty`)
  moved to `lib/build`; every key derivation has a
  `tests/test_<sdk>_cache.ae` unit test.
- **Supply-chain build veto + runtime sandbox (`aeb --vet` / `--sandbox`).**
  A layered defense that treats the build itself as an untrusted
  supply-chain surface (see `docs/design/build-veto-and-sandbox.md`). The veto runs
  in the trusted harness, never in the graph it inspects — a `.build.ae`
  cannot clear a verdict about itself.
  - **`aeb --vet [--veto-policy <f>]`** — static veto before any build.
    Resolves an operator policy (`--veto-policy` → `$AEB_HOME/veto/default.ae`
    → built-in deny `extern`/`exec`), refuses an in-tree policy path, runs
    `lib/veto`'s AST veto (consumes `aetherc --emit=ast`: deny extern/exec/
    net/import, a `banned` substring rule, and a positive
    `coord_verb`/`coord_allow` coordinate allowlist), and exits 3 on a veto.
    Fail-closed throughout (no-AST/indirect-call/computed-arg → veto).
  - **`aeb --vet-tool '<cmd>'`** (layer 1b, repeatable) — run an operator
    scanner (semgrep, a secret/CVE tool) before the build; non-zero exit
    vetoes. Fail-closed (command-not-found vetoes too). "aeb invokes a SAST
    engine rather than becoming one."
  - **`aeb --sandbox [--sandbox-profile <f>]`** (layer 3) — run the whole
    build under Aether's `spawn_sandboxed` with a deny-by-default grant
    profile (LD_PRELOAD propagates to gcc/cc1/javac/…); a denied syscall
    (connect to an un-granted host, write outside `target/`, exec off the
    allowlist) dies at the libc boundary regardless of how the build computed
    it. Profile resolves out-of-tree (`--sandbox-profile` →
    `$AEB_HOME/sandbox/default.ae` → conservative built-in, **no tcp**),
    in-tree profile refused. Linux-only; needs aether >= 0.230.0 (the
    `vfork`/`clone3` seccomp fence). `lib/sandbox` grant model +
    `default_profile` + `intersect` (operator-ceiling intersect maintainer-narrowing).
  - **Agent-side veto** — `aeb-agent`'s pre-build gate runs the Tier-A rule
    scan *then* the 2b AST veto on the prepared tree, returning `vetoed`/422.
    Tier-A now covers the June-2026 supply-chain install-script class:
    `binding.gyp` presence, `pre/postinstall` manifest hooks, `curl|sh`
    fetch-and-exec, a patch-introduced `extern`, a patch-touches-disallowed-
    path rule kind, and an opt-in tree-size cap (`AEB_AGENT_MAX_TREE_MB`).
  - **`aeb --resolve-only [--sbom-json <path>]`** (Tier B, dependency-CVE /
    SBOM) — resolve the target's dependency coordinates to their full
    **transitive closure** and emit it as JSON (`{"maven":["g:a:v",…]}`)
    **without building**. `tools/aeb-sbom` greps the coordinate `dep()`s
    statically (no build execution) and runs the resolver's new `--output sbom`
    mode. aeb emits the SBOM; the verdict is delegated to a scanner via
    `--vet-tool` (`grype sbom:out.json --fail-on high`) — catching the *which
    dependency versions* class (known-CVE, banned) the AST veto and sandbox
    can't see. Maven slice; cargo/npm to follow.
  - **`aeb --trace-intent [--intent-json <path>]`** (Tier C, doppelganger
    intent trace) — compile+run the leaf against a **doppelganger `std.os`**
    (`lib/veto_trace_os`) whose `os.system`/`os.exec`/`os.run*` **RECORD** the
    command instead of **EXECUTING** it, then emit the recorded intent as JSON
    (`{"system":[…],"exec":[…],"run":[…]}`). The Action!/`--lib` "interpret the
    same source into an alternate context" trick — `std.os` is the universal
    shell-out chokepoint, so one shadowed lib captures the whole build's intent
    with no SDK edits. You see what the build *would do* without running it; an
    evil `curl|sh` is recorded, not run. Limits by design: orchestration only,
    one path, opaque computation records `<computed>`. Records the `os.*`
    shell-out surface (dep/link_flag/net categories to follow).

- **`aeb(cap)` capability entrypoint for build files.** A `.build.ae`/
  `.tests.ae`/... may declare `aeb(cap)` instead of `main()`, where `cap` is
  the build context/capability handle the trusted aeb host injects — the build
  receives its authority, never constructs it. `transform-ae` lowers both
  spellings to the same context-receiving function, so it's a clean
  convention upgrade with no behavior change. Legacy `main()` still works.
  See `docs/design/capability-entrypoint.md`.

- **`aeb --scan '<glob>'` — explicit scan mode.** The scoped counterpart to
  the main `aeb path/to/.leaf.ae` target mode: walks the tree and builds every
  node whose basename matches the glob. A glob is **required** — a bare `aeb`
  with neither a target nor `--scan` is now an error (aeb never builds the
  whole tree implicitly). Replaces the former `--pattern` flag. `aeb --vet
  --scan '<glob>'` vets the whole discovered set.

- **Synonym target address `path/to:name`** (and bare `:name` in the cwd) —
  the secondary spelling of `path/to/.name.ae`. Resolves to that one file and
  echoes the canonical FQN (`aeb synonym match: <path>`) so the short form
  always teaches the long one. A 2+-colon token (a Maven coordinate) is
  rejected as not-a-target. aeb stays one-node-per-`.name.ae`.

- **aeb builds its own Java component (`aeb-resolve.jar`) with aeb.** The
  Maven coordinate resolver (`tools/resolver/`, the one JVM artifact aeb
  ships) was built by an unscripted `mvn package`. Now
  `aeb tools/resolver/.dist.ae` builds it with aeb's own Java SDK
  (`java.javac` + `java.shade`) — dogfooding the JVM toolchain on a real
  multi-dep program. `make` builds the *Aether* parts of aeb (the tools);
  aeb builds aeb's *Java* part. Bootstrap cycle handled honestly: the
  resolver's own Maven deps can't be resolved via `aeb-resolve.jar` (the
  artifact being built), so `mvn dependency:build-classpath` resolves them
  (Maven bootstrapping the Maven resolver — like a C compiler needing a C
  compiler) and the classpath is fed to javac via the new
  **`java.classpath_file(path)`** setter, which contributes a pre-resolved
  `:`-separated classpath WITHOUT invoking the resolver. Verified: the
  aeb-built jar resolves `junit-jupiter:5.10.0` to its full 8-jar
  transitive closure. `classpath_file` is generically useful (any
  pre-resolved/vendored classpath); `_read_classpath_files` +
  three assertions in `tests/test_javac_cmd.ae`.

- **Remote-aeb: `aeb-agent` + `agent.dispatch` (walking skeleton).** A
  sovereign build-agent server and the originator dispatch to it — the
  first running slice of the run-policy / cloud-leverage design
  (`docs/design/run-policy-class-and-cloud-leverage.md`). `aeb-agent` is a
  **standalone binary** (installed at `$PREFIX/bin/aeb-agent`), NOT an
  `aeb agent` subcommand — so a sysop probes "does this machine have the
  agent capability" by whether `aeb-agent` is on `PATH`.
  `aeb-agent --port N --accept '<glob>' --workdir DIR [--max-jobs N]
  --tokens <file>` listens over HTTP; on `POST /dispatch
  {guid,target,purpose}` it **authenticates** (see below), decides
  **accept / busy / reject** against its scope (purpose glob + job-slot
  cap), runs `aeb <target>` on the bare host, and returns a terse verdict.
  The agent's ability to refuse is what makes it a sovereign peer, not a
  worker — aeb is never a fleet control plane. The originator side is
  `agent.dispatch(b) { endpoint(...) target(...) purpose(...) token(...) }`
  in a fan-out `.ae` target: it fires the request, awaits the verdict, and
  folds pass/fail into `build.fail`/`any_failed` (trustworthy only because
  of the silent-green fix — the remote `aeb` actually reddens on failure).
  v1: synchronous request/response, scope from CLI flags, busy/reject/
  unreachable fail back to the user. Composable scope-tree data model
  (`run_on("host")` now; `podman`/`vm` kinds slot in later). Shared
  decision core in `lib/agent` (`_decision`, scope-glob match, slot cap,
  wire payloads, token parse/check), unit-tested offline in
  `tests/test_agent_scope.ae` (36 assertions).

  **Install is opt-in and aeb-native: `make` does NOT touch the agent.**
  The remote agent is a network-listening server, not core build
  machinery, and `make` must not recurse into `aeb` to build it. So
  `make install` builds aeb + tools but skips `aeb-agent`. The agent is
  built AND installed BY aeb, as two dep-linked nodes:
  `aeb tools/agent/.dist.ae` builds the binary (dogfood — `aether.program`
  on a real multi-import program), and `aeb tools/agent/.install.ae`
  (which `dep`s `.dist`) places the binary + writes the `~/.local/bin/
  aeb-agent` wrapper. There is no `make install-agent` — if aeb builds the
  agent, aeb installs it. A sysop probes the capability by whether
  `aeb-agent` is on PATH; absent unless deliberately installed. (Prefix is
  `~/.local` for now; a `PREFIX` knob is a later thickening.)

  **Naive `--tokens` auth (interim, fail-closed).** The agent takes
  `--tokens <file>` (one bearer token per line, `#` comments); a dispatch
  must present a token (`X-AEB-Token` or `Authorization: Bearer`) that is
  in the file. **No `--tokens` file → the agent refuses ALL dispatches**
  (fail-closed) with a clear startup line. This is shared-secret auth only
  — NO signing, expiry, embedded/verified scope, or per-principal
  issuance; the interim stand-in for the designed claim→verify→veto /
  purpose-in-the-token model, giving a sysop a real on/off today.
  Deliberately still NOT: cache partitioning, fire-async + webhook-back +
  `details_url` split, the `.ae` closure-DSL agent config (all designed,
  flagged as thickenings).

### Fixed

- **Agent lease transport + dispatch purpose (the Rung-3 live blockers).** Two
  requester-side bugs (NOT the std.http client, which a probe proved returns 200)
  blocked any live `aeb --use-remote-agents` dispatch: (1) the pool parser
  (`lib/agent` `_pool_url_of`/`_pool_token_of`) only accepted `" - "` as the
  url↔token separator, so a TAB-separated pool line (the natural `printf
  '%s\t%s'` form) returned the whole line as the URL and an empty token →
  `_ping_node` GET'd a garbage URL → silent "no leasable agent". Now accepts tab
  OR `" - "` (tab wins when both present; the hardcoded `+3` offset is
  length-driven). (2) `aeb-remote` dispatched a hardcoded bare `"preint"` purpose,
  but the leased token's purpose is `preint/phammant/rust` and the agent checks
  token-COVERS-request (a specific token can't cover a broader request) → 401;
  now dispatches with the token's OWN purpose (`_lease_field(tok, 1)`).
  Unit-tested in `tests/test_agent_scope.ae` (tab + mixed-separator cases).

- **Agent Tier-A veto scoped to the target's dep-closure subtree (no more
  whole-workdir false positives).** A stray `binding.gyp` in an unrelated sibling
  subtree (`libs/javascript/npm_vendored/`) used to veto a rust build that never
  touches it. `tree`/`file`-scope rules now scan `_veto_scan_root(repo, target)`
  — the target's containing-directory subtree — instead of the whole worktree
  (aeb deps are overwhelmingly co-located by subtree). Fail-safe: empty/non-`.ae`/
  bare/`.`/missing-dir targets fall back to the whole repo (never narrows to a
  path it can't resolve). Patch-scope + tree-size-cap rules unchanged. A
  `TODO(perfectionist)` in code notes the exact transitive-`.ae`-closure
  (extract-deps BFS) as the eventual replacement. This is what took Rung 3 from
  wire-green to **build-green**. Unit-tested (`_veto_scan_root`, 6 cases).

- **Silent-green follow-up: don't trust the node fn's implicit return.**
  The first cut of the silent-green fix captured `_rc = <node>(s)` and
  `record_status(_rc)`. But a `.build.ae main()` whose last statement is a
  bare trailing-block builder call with no explicit `return` (the common
  shape, e.g. `aether.program(b) { ... }`) yields that block-expression's
  value as the fn's implicit return — which is NOT the builder's rc and
  can be garbage-nonzero (verified: `aether.program` tail-call → garbage
  1, while `c.program` → 0 — builder-dependent and latent). That
  spuriously failed PASSING builds. Fixed: the orchestrator no longer
  reads/records the node return; failures redden solely via the EXPLICIT
  `build.fail()` channel (every SDK builder calls it on `os.system`
  failure — the sweep), which the `any_failed` exit gate reads. Verified:
  a passing trailing-block build exits 0, a real compile failure still
  exits 1, clean builds stay 0.

- **Silent-green eliminated: a failed build step now reddens the build.**
  Previously a failed `javac`/`gcc`/test exited 0 — `gen-orchestrator`
  discarded each node's outcome and never exited non-zero, and builders
  swallowed their own return code (a `.build.ae main()` calls
  `java.javac(b)` without `return`). A test target whose compile dep
  failed would run against no classes, report `0/0 PASS`, and the whole
  build went green. Fixed in two coordinated parts: (1) the orchestrator
  now captures each node's rc, calls `build.record_status`, and
  `exit(1)`s on `build.any_failed` (outside the per-node selector guard,
  so it fires in both per-node and `--in-process` modes); (2) every
  `os.system`-failure / missing-required-setter site inside a `builder`
  body across all 16 SDKs now calls `build.fail(ctx, reason)` — the
  channel that reaches the shared session, since the return path is
  swallowed. ~69 sites swept (java, python, ruby, c, kotlin, scala,
  clojure, jest, ts, pnpm, webpack, bash, copy, webhook, approval).
  Verified: a broken compile dep now exits non-zero in both modes, the
  driver prints `FAILED (see <log>)`, dependents are skipped, and a clean
  build still exits 0. Design: `asks/node-failure-propagation.md`.

### Added

- **`no_closure_regen()` setter for `aether.program(b)`** — opt out of
  the transitive import-closure regen pass for the "thin Aether over a C
  backend" shape, where a module's Aether bodies are `extern`
  declarations of a C ABI (e.g. a GUI toolkit's `ui.ae` over a
  GTK/AppKit/Win32 backend). Such modules can't be `--emit=lib`'d
  standalone — aetherc fails with a wall of `E0301 Undefined function`
  because the externs are only resolved once linked with the C backend.
  With this flag the manual path compiles the entry with plain
  `aetherc entry.ae entry.c` (tolerating unresolved externs, exactly as
  `ae build` does for a plain program) and links the declared
  `extra_source` C + `link_flag`s, without attempting `--emit=lib` on any
  import. The import closure still feeds the cache key (imported `.ae`
  content is hashed independently of the regen list), so staleness
  tracking is unaffected; explicit `regen(...)` / `regen_with(...)`
  entries still run. Counterpart opt-out to the
  transitive-regen-expansion auto-expansion. Ask:
  `asks/thin-aether-over-c-backend.md`.

- **`java.select_jdk("21")` — select among installed JDKs.** Pick which
  JDK compiles a module by major version (exact `"21"` or floor `"21+"`),
  independent of which `javac` is on `PATH`. Discover-select-or-fail: aeb
  probes `/usr/lib/jvm` (and macOS `/Library/Java/...`) for a matching
  JDK and runs `javac` from that home; if none matches it prints an
  actionable message naming what *is* installed. Never downloads — install
  the JDK yourself (sdkman/apt/setup-java). Orthogonal to `release(...)`
  (the bytecode/API level): `select_jdk` picks the compiler, `release`
  picks the target level. The selected JDK home + its probed version fold
  into the javac cache key. Generic version-match/selection core lives in
  `lib/build` (`_match_major_version`, `_select_jvm_home`,
  `_jvm_dir_major`, …), shared so other SDKs can reuse it. Also adds
  `build.lock_validate(...)` — the consume-side check for a future
  generated, hash-stamped lock node (a lock declares the hash of the BOM
  it was generated from and hard-fails if that BOM drifted). Design:
  `docs/design/toolchain-selection-and-locks.md`,
  `asks/versioned-bom-and-self-validating-lock.md`.

### Changed

- **End-of-build counts are verbatim per type — no more fixed
  compile/dist/test buckets.** The `aeb: N compile + N dist + N test` line and
  the pre-build listing hardcoded three spellings, relabelled `build`→`compile`,
  and silently dropped every other type (`.install.ae`, `.essais.ae`, `.構築.ae`
  counted nowhere — the same bug class d6340b4 fixed for `tests` vs `test`).
  Now one `<n> <type>` clause per DISTINCT verbatim type (infer_type), first-seen
  order: `aeb: 2 build + 1 dist + 2 tests + 1 構築`; absent types are omitted;
  empty input renders `aeb: 0 targets`. The summary speaks the repo's own
  filename vocabulary, completing `docs/design/filename-is-the-route.md`'s reach into
  the display layer. New pure `aeblabel.counts_line` (single canonical copy,
  next to `infer_type`), consumed by `tools/aeb-link.ae`; exact-string tests in
  `tests/test_counts_line.ae` including kanji, singular-vs-plural, and
  first-seen-order cases. Which nodes are *tests* for PASS/FAIL purposes is
  unchanged — that's marker-driven (test results present), not spelling-driven.

- **Per-node output is now the default; `aeb --in-process` opts out.**
  aeb runs each build node as its own subprocess and redirects that
  node's tool output (javac/junit/jest/…) into
  `target/.aeb/logs/<label>.log`, so aeb's own stdout carries only its
  framing + the telemetry summary instead of interleaving every tool's
  chatter. Same results/summary as before (validated on
  `google-monorepo-sim`: identical `32 compile + 2 dist + 22 test`, zero
  tool-noise on stdout). `--in-process` (or `AEB_IN_PROCESS=1`,
  `AEB_PER_NODE=0`) runs the older all-in-one in-process orchestrator —
  simplest to debug, fine for small builds. Design:
  `docs/design/nodes-as-subprocesses.md`.

- **Per-node builds run in parallel** (`make -jN` as the scheduler). aeb
  emits a Makefile (one target per node, prerequisites from the dep DAG)
  and lets make schedule dep-respecting concurrency; `AEB_JOBS=<n>` caps
  it (default `nproc`; `1` = sequential), and it falls back to a
  sequential loop if `make` isn't present. On `google-monorepo-sim` the
  build-execution phase dropped from 85.7s (all-in-one) / 114.6s
  (sequential per-node) to **40.4s** (~2× faster than the old default) —
  so per-node is now both cleaner *and* faster.

### Fixed

- **`lib/webhook`: `client.set_timeout` now takes a `Duration` literal.**
  A newer Aether type-checker rejects a bare int for the timeout arg;
  `set_timeout(req, 10)` → `set_timeout(req, 10s)`. Unblocks
  `tests/test_webhook_fire`.

- **Transitive-regen no longer shadows explicit `regen_with` caps**
  (`lib/aether` `_expand_transitive_regens`). An explicit
  `regen_with("../x/module.ae", caps)` (relative) was re-added by the
  import-closure walk as an absolute path with weaker auto-detected caps,
  because the dedup compared paths as raw strings; aetherc 0.190's
  `--emit=lib` cap-gate then rejected the duplicate. Now dedups by a
  canonical path (`_canonical_path`, collapsing `.`/`..`), so the
  explicit entry stands and its caps win
  (`asks/transitive-regen-caps-shadowed-by-duplicate.md`;
  `tests/test_aether_canonical_path.ae`).

### Added

- **`install.sh` + `docs/guides/bootstrap-from-source.md`** — a `curl … | sh`
  installer (`AEB_REF`/`PREFIX`/`AETHER` knobs; defaults to the latest tag
  and `~/.local`, no sudo) that fetches the GitHub source tarball for a
  pinned ref and `make install`s it, plus a consumer bootstrap guide
  (one-liner, clone, in-tree `./aeb`, pinning aeb in CI, tracking HEAD).
  README gains an Installing section.

- **Auto-tagging on push to `main`** (`.github/workflows/autotag.yml`).
  Every push gets the next sequential `v0.NNN` tag — a human-ordered,
  pinnable ref (GitHub serves a source tarball per tag), so a downstream
  repo can pin aeb to `AEB_REF=v0.042` rather than an anonymous SHA.
  Pinnable markers, not sem-ver promises (see CONTRIBUTING.md).

- **Build-level process-group reaping + `aeb --timeout`** (the `aeb`
  trampoline). The whole build now runs in its own process group and is
  group-reaped (`TERM` → grace → `KILL`) on completion, so a step that
  backgrounds a server or leaks a helper can't leave a process lingering
  into aeb's exit — which under a sandboxed agent/CI harness can poison
  the exit code. The
  reap is always on and a no-op when a build leaks nothing. `--timeout N`
  / `AEB_TIMEOUT=N` (seconds) caps total wall-clock and exits 124 on
  overrun. Bazel-style; per-step isolation is a deferred design
  (`docs/plans/lifecycle-plan.md` §9).

- **`fixture_server` teardown hardened** (`lib/build`): servers launch
  with stdin detached and tear down `TERM` → grace-poll → `KILL` → reap,
  so a server is gone before the step returns even if it ignores `TERM`.

- **`lib/copy`: file/directory-staging SDK** (`copy.file(b)`,
  `copy.tree(b)`) — Bazel `copy_file` / `copy_directory` analogue.
  Closure-DSL setters `from(...)` / `to(...)`; mtime-skip when the
  destination is fresher than the source. The canonical pre-build
  staging primitive (e.g. Selenium's Ruby gemspec needs LICENSE /
  NOTICE staged from the repo root before `gem build`). Pure helpers
  `cp_file_cmd` / `cp_tree_cmd` / `_resolve_path` + setter
  accumulation covered by 17 assertions in `tests/test_copy_cmd.ae`.
  Registered in `tools/aeb-init.ae` `shipped_modules()`.

- **`lib/scala`: `scala.assembly(b)` fat-jar builder**. The
  no-scala-cli / no-sbt analogue of sbt-assembly: stages compiled
  classes + scala-library + every transitive dep (unzips each
  classpath jar, copies each class dir) into a tree, writes a
  Main-Class manifest, and `jar cfM`s it. Setters `main_class(...)`
  (required) + `output_jar(...)`. Pure helpers
  (`assembly_unzip_jar_cmd` / `assembly_copy_classes_cmd` /
  `assembly_jar_cmd` / `_ends_with_jar`) covered in
  `tests/test_scala_cmd.ae` (4 → 18 assertions). Demo:
  `itests/scala-cli-multi-module-demo/module-1/.dist.ae`.

- **`lib/clojure`: `clojure.uberjar(b)` builder**. The no-leiningen
  analogue of `lein uberjar`: AOT-compiles `main_ns` (a `(:gen-class)`
  namespace), stages `src/` so non-AOT namespaces load at runtime,
  unzips clojure.jar + maven deps, writes a Main-Class manifest (with
  Clojure's dash→underscore munging), and packages it. Setters
  `main_ns(...)` + `output_jar(...)`. `tests/test_clojure_cmd.ae`
  4 → 16 assertions. Demo:
  `itests/clojure-multiproject-example/projects/example_app/.dist.ae`.

- **`lib/build`: public path accessors for inline build steps** —
  `build.target_dir(b)` / `build.source_dir(b)` / `build.root(b)` /
  `build.mkdirs(path)`. Lets inline Aether between SDK builders read
  the module's paths without reaching into the internal `_get`.

- **`docs/design/inline-build-steps.md` + runnable example**
  (`docs/examples/inline-git-changelog/`). Documents that a
  `.build.ae` is an Aether program: between idiomatic SDK builders you
  can run any Aether — shell out, parse stdout, transform, write
  artifacts — calling same-file or imported functions. Worked example:
  an inline step that runs `git log --oneline -10`, reformats it via
  an adjacent helper, and writes an artifact a sibling `.dist.ae`
  pulls in. Closes with the one-off-inline → repo-local-module →
  core-`lib/<name>` promotion path.

- **`itests/selenium/Aeb_vs_Bazel.md`** — polyglot-DAG musing
  (sibling to the PyTorch one), including the rationale for *not*
  bridging `maven_install.json`. Plus a hand-pinned
  `java/selenium-deps.bom.ae` and two more Java leaves (`io/`,
  `grid/jmx/`) demonstrating BOM-loaded dep resolution.

- **`itests/selenium/py/.api-listing-codegen.ae`** — closes the
  `generate_api_module_listing.py` gap via `python.codegen` with
  `codegen_input_dir`. `lib/python`'s `_codegen_can_skip` now walks
  declared input directories recursively (`_dir_newest_mtime`,
  Aether-native, no GNU-`find` dependency) so dir inputs participate
  in the staleness check.

### Changed

- **`lib/java`: `shade(b)` fat-jar rewritten to a staging-dir
  approach** (matching `scala.assembly` / `clojure.uberjar`). The old
  `jar -C <entry> .` per-classpath-entry form was broken for real dep
  sets — it can't `-C` into a `.jar` (only directories), and the
  per-entry echo emitted embedded newlines that split the jar command
  into separate shell lines (`sh: -C: not found`). Now extracts each
  dep jar, copies each class dir, drops native `.so` files at the jar
  root, writes the manifest, and packages the staging tree.

- **`lib/kotlin`: compiler and stdlib resolved from one install**.
  New `_kotlin_home()` (probe `KOTLIN_HOME` → snap → apt, first with a
  real `kotlin-stdlib.jar`) + `_kotlinc_bin()` (the home-local
  `kotlinc`, not bare PATH). Fixes "incompatible version of Kotlin"
  when a box has an old `/usr/bin/kotlinc` alongside a newer stdlib.
  Unifies the three builders (`kotlinc` / `kotlinc_test` /
  `kotlin_test`) onto one resolution path.

- **`lib/aether`: `aether.program(b)` auto-links shared-library
  deps**. A `build.dep` on a Rust cdylib (or any lib emitting a
  `shared_library_deps_including_transitive` artifact) the program
  FFIs into now takes the manual gcc path automatically (with
  `-L`/`-l` + `-Wl,-rpath`), even without an explicit
  `extra_source`/`link_flag`. Previously the default `ae build`
  shell-out left such externs unresolved (`undefined reference`).

- **SDK-lib resolution: fast-fail on a dangling `.aeb/lib`**
  (`tools/aeb-main`). An absent `.aeb/lib` still falls back to
  `$AEB_HOME/lib` (keeps `aeb --init` optional for a fresh clone), but
  a `.aeb/lib` whose symlinks are dangling now errors loudly instead
  of silently swapping in the global SDK — silent fallback on a broken
  pin can build against a different/stale SDK than the project
  declares. `aeb --init` re-points dangling links.

- **`make install` force-rebuilds every `tools/*.ae` binary** before
  copying the runtime tree. The lazy-built tool binaries (topo-sort,
  extract-deps, …) are gitignored and the pattern rule can't tell a
  binary is stale vs the *toolchain* (only vs its source mtime); a
  stale `topo-sort` built under an older aetherc shipped a wrong DAG
  order and cascaded into repo-wide build failures.

### Fixed

- **`tools/extract-deps`: same-directory deps now resolve**. A
  `dep(b, ".build.ae")` (no path prefix — e.g. a `.dist.ae` depending
  on its sibling `.build.ae`) was emitted as the bare string
  `.build.ae`, which never matched its node (`foo/.build.ae`): in
  target mode the sibling never built; in scan mode the ordering edge
  was silently dropped. Deps are now resolved relative to the
  depending file's directory when they aren't valid repo-root-relative
  paths, supporting both conventions. The dep DAG is aeb's core, so
  this was a real dropped-edge bug.

- **`tools/resolve-imports.sh`: selective imports no longer mask
  transitive bare imports**. A user's `import maven (load_bom_file)`
  suppressed the bare `import maven` that lib/java's internal
  `maven.classpath()` calls need at orchestrator-link time, producing
  repo-wide `E0301 Undefined function 'maven.classpath'`. Only bare
  `import X` lines now count as "already covered".

- **`tools/extract-deps` + `tools/scan-ae-files`: ae 0.180
  heap-string workaround**. A `rest = content; … rest = substring(…)`
  loop corrupts the aliased `content` heap string under ae 0.180
  (filed upstream as `180-regression.md`), making a freshly-built
  extract-deps return an empty `scan()` expansion. Defensive
  `string.concat(content, "")` copies dodge it.

- **`lib/scala`: `scalac`'s classpath artifact now includes
  transitive deps**. The `jvm_classpath_deps_including_transitive`
  artifact omitted the `build.dep` classpath, so a downstream fat jar
  lost cross-module classes (e.g. `common/SharedCode`).

- **`lib/ruby`: three fixes**. `bundle_install_cmd` uses
  `bundle config set --local path` then `bundle install` (Bundler 2.x
  removed `--path=`); `gem_build_cmd` runs from the gemspec's directory
  (so relative `s.files` resolve) then moves the `.gem` to dist;
  the `gem` *builder* renamed to `package` — it collided at C-mangle
  time with the `gem` *setter* (Gemfile-line append), silently routing
  `ruby.gem(b)` into the setter and skipping the build.

- **`lib/fetch` / `lib/dotnet`: pure helpers extracted** for
  unit-testability — `_format_to_flags` / `_format_is_zip` (fetch
  archive format override) and `_resolve_csproj_path` (dotnet csproj
  path). `tests/test_fetch_cmd.ae` 27 → 43, `tests/test_dotnet_cmd.ae`
  7 → 12, `tests/test_cargo_cmd.ae` 12 → 14,
  `tests/test_python_codegen_cmd.ae` 21 → 26,
  `tests/test_ruby_cmd.ae` 21 → 26.

- **`lib/rust`: `rust.cargo_test_existing(b)` builder**.
  Pair to `rust.cargo_project_existing(b)` — runs `cargo test`
  from source_dir against the upstream `Cargo.toml`, no
  regeneration. Optional `features` / `jobs` / `extra` setters
  pass through to the test command the same way they do for
  `cargo_build_cmd`. New pure helper `cargo_test_cmd(source_dir,
  opts)`. Test coverage in `tests/test_cargo_cmd.ae` extended
  from 6 to 9 assertions.

- **`itests/selenium/py/.bidi-codegen.ae`**: end-to-end
  demonstration of the `fetch.file` → `python.codegen` chain.
  Reads the CDDL spec fetched by `itests/selenium/py/.bidi-spec.ae`,
  runs `generate_bidi.py` against it with declared inputs (CDDL +
  manifest) and declared outputs (the BiDi command modules
  generated under `selenium/webdriver/common/bidi/`). This is the
  full integration Selenium's upstream Bazel needs `http_file` +
  a custom `generate_bidi.bzl` macro to express; aeb does it with
  two canonical `.ae` files (one per SDK) and a `build.dep` edge
  between them.

- **`lib/dotnet`: `dotnet.build_project_existing(b)` builder**.
  Non-destructive .NET packaging: runs `dotnet build` against the
  upstream `.csproj` as-is, never regenerates a
  `.{name}.generated.csproj`. The right choice for projects with
  hand-tuned upstream csprojs (Microsoft.NET.Sdk customisations,
  signing config, multi-targeting, paket-managed deps). Setter
  `csproj_path(path)` for non-default locations; single-csproj
  source_dirs auto-detect. Test coverage in
  `tests/test_dotnet_cmd.ae` extended to 7 assertions (was 4).
  Demo: `itests/selenium/dotnet/src/webdriver/.build.ae`.

- **`lib/rust`: `rust.cargo_project_existing(b)` builder**.
  Non-destructive cargo build: runs `cargo build --release` against
  the upstream `Cargo.toml` as-is, never regenerates. The right
  choice for porting real-world crates as aeb leaves (workspace
  links, dev-deps, platform-specific deps, [[bin]] declarations
  aeb's TOML generator doesn't model). Optional setter
  `binary_name(name)` writes a `cargo_binary` artifact for
  downstream consumers. Test coverage in `tests/test_cargo_cmd.ae`
  extended to 6 assertions (was 4). Demo:
  `itests/selenium/rust/.build.ae` for the Selenium Manager
  binary crate.

- **`lib/pnpm`: `pnpm.install(b)` + `pnpm.run(b, script)` builders**.
  The two missing core operations for Bazel-rules-js projects
  with an in-tree `package.json` + `pnpm-lock.yaml` +
  `pnpm-workspace.yaml`. `pnpm.install(b)` runs `pnpm install`
  from source_dir; optional `frozen_lockfile()` setter forces
  CI-mode (`--frozen-lockfile`). `pnpm.run(b, "script")` runs a
  `scripts:` entry from package.json; repeatable `script_arg(...)`
  appends args after the `--` separator. Two new pure command
  builders (`pnpm_install_cmd`, `pnpm_run_cmd`) plus the existing
  `pnpm_spec_from_dep` and `pnpm_add_cmd` are covered by 15
  assertions in `tests/test_pnpm_cmd.ae` (was 8). Demos:
  `itests/selenium/.build.ae` (workspace install) and
  `itests/selenium/javascript/selenium-webdriver/.build.ae`
  (pnpm run lint).

- **`lib/fetch`: external-resource SDK** (`fetch.file(b)`,
  `fetch.archive(b)`) — Bazel `http_file` / `http_archive`
  analogue. Closes the gap surfaced by Selenium's BiDi codegen
  (CDDL specs fetched as Bazel external repos). Setters:
  `url(...)`, `sha256(...)`, `output_to(...)` (file builder),
  `extract_to(...)`, `strip_components(N)`, `format(...)` (archive
  builder). Sha256 verified on every run; mismatch fails loud and
  removes the bad blob. Archive format inferred from URL suffix
  (`.tar.gz` / `.tgz` / `.tar.bz2` / `.tar.xz` / `.zip`); query
  strings tolerated. Cached archive lives in
  `target/<mod>/_fetch/` and skips re-download on subsequent
  invocations. Pure helpers (`fetch_curl_cmd`,
  `sha256_verify_cmd`, `tar_extract_cmd`, `zip_extract_cmd`,
  `_infer_archive_flags`, `_is_zip_url`, `_ends_with_p`) and
  setter accumulation covered by 27 assertions in
  `tests/test_fetch_cmd.ae`. Verified end-to-end against the
  Selenium upstream pinning:
  `itests/selenium/py/.bidi-spec.ae` fetches the 118 KB
  WebDriver BiDi CDDL from `raw.githubusercontent.com/w3c/webref`
  at the same commit Selenium's `common/webref_cddl.bzl` pins to.
  Registered in `tools/aeb-init.ae` `shipped_modules()`.

- **`lib/python`: `python.package_existing(b)` builder**.
  Non-destructive Python packaging: runs `python -m build` against
  the upstream `pyproject.toml` as-is, never regenerates or
  overwrites it. Pairs with the existing `python.package(b)`
  builder, which is the right choice when aeb owns the metadata;
  the new builder is the right choice when the upstream
  `pyproject.toml` is the source of truth (selenium ships
  `setuptools-rust` + classifiers + license-files that
  aeb-side regeneration would silently drop). Optional setter:
  `pyproject_path("alt/pyproject.toml")` for non-default locations.
  Test coverage in `tests/test_python_cmd.ae` extended with
  setter-accumulation assertions (9 total, was 7). The exec-string
  surface (`build_package_cmd`) is shared with the existing
  builder, so no new pure helper. Demo:
  `itests/selenium/py/.dist.ae`.

- **`lib/ruby`: Ruby SDK** for Bundler + RSpec + RuboCop + `gem`
  packaging. Closes the gap surfaced by Selenium (32 Ruby BUILD
  files unreachable without this). Project-local isolation via
  `.aeb/bundle/` (parallel to `lib/python`'s `.aeb/venv/`). Builders:
  `ruby.install(b)` (bundle install), `ruby.rspec(b)` (bundle exec
  rspec), `ruby.rubocop(b)` (bundle exec rubocop), `ruby.gem(b)`
  (gem build from a `.gemspec`). Setters: `gem(line)`, `gemfile`,
  `gemspec`, `bundle_path`, `rspec_arg`, `rubocop_config`,
  `ruby_version`. Pure command builders (`bundle_install_cmd`,
  `bundle_exec_cmd`, `rspec_cmd`, `rubocop_cmd`, `gem_build_cmd`) +
  the seven grammar setters are covered by 21 assertions in
  `tests/test_ruby_cmd.ae`. Registered in `tools/aeb-init.ae`'s
  `shipped_modules()` list so `aeb --init` symlinks it into
  consumer repos.

- **Selenium integration test scaffolding** (`itests/selenium/`).
  Adds `https://github.com/SeleniumHQ/selenium.git` to
  `itests/fetch-upstream.sh`. Per-file ignore overlay added to
  `itests/.gitignore` (5098 file entries, no bare-directory
  shadows). One Java leaf converted as the demonstration:
  `java/src/org/openqa/selenium/status/.build.ae` translates
  upstream's `java_library(srcs=glob(["*.java"]),
  deps=[artifact("org.jspecify:jspecify")])` into a 6-line aeb DSL
  call; verified compiles `HasReadyState.class` +
  `package-info.class` as real Java 17 bytecode after `lib/maven`
  resolves jspecify 1.0.0. `AEB_MIGRATION_STATUS.md` records the
  scope, the per-language status (Java / Python / Ruby / JS / .NET
  / Rust / C++), and four grammar gaps surfaced by Selenium that
  weren't visible from PyTorch alone:
    1. `python.package_existing_pyproject` builder missing —
       `lib/python.package` always regenerates pyproject.toml, which
       is destructive for projects with tuned upstream metadata.
    2. `lib/ruby` doesn't exist; Selenium's 32 Ruby BUILD files can't
       be converted.
    3. No grammar for "fetch external file at build time" — Selenium's
       BiDi codegen reads CDDL specs that Bazel fetches via
       `MODULE.bazel`'s `bazel_dep`/`http_file` rules.
    4. `rules_jvm_external`'s `maven_install.json` pinning isn't
       directly readable by `lib/maven`; selenium-scale Java
       conversion would benefit from a converter.

- **`lib/python`: `python.codegen` builder** for codegen-driver
  scripts (PyTorch's `torchgen.gen`, gRPC's `protoc-gen-py`, sqlalchemy
  migrations). DSL closure with explicit input declaration
  (`codegen_input` / `codegen_input_dir`), declared outputs
  (`codegen_output` — verified after the run), arg list
  (`codegen_arg`), and module-form / script-form drivers
  (`codegen_driver` / `codegen_script`). Skips when every declared
  output is newer than every declared input (mtime-driven, same
  shape as `aether.regen`). Fails the build if any declared output
  is missing after the run — catches CMake's silent-partial-
  generation trap. Pure command builder
  (`python_codegen_cmd`) AND the eight grammar setters
  (`codegen_driver` / `codegen_script` / `codegen_input` /
  `codegen_input_dir` / `codegen_arg` / `codegen_output` /
  `codegen_cwd` / `codegen_python`) are covered by 21 assertions in
  `tests/test_python_codegen_cmd.ae`. These are the canonical tests
  of record for the grammar; the `itests/pytorch/` end-to-end
  demonstration is a fringe experiment that requires fetching
  upstream source via `itests/fetch-upstream.sh` and is not part of
  the required test surface.

- **PyTorch integration test scaffolding** (`itests/pytorch/`,
  documented in `itests/pytorch/AEB_MIGRATION_STATUS.md`). Three
  overlay files on top of an upstream shallow clone:

  - `aten/src/ATen/.codegen.ae` — drives `python -m torchgen.gen`
    over `native_functions.yaml` + `tags.yaml` + templates with
    explicit `codegen_input` declarations. Replaces upstream's
    `cmake/Codegen.cmake` `add_custom_command` block plus the
    `file(GLOB_RECURSE all_python "torchgen/*.py")` CONFIGURE_DEPENDS
    backstop. Verified end-to-end: torchgen runs (15s), produces 102
    real C++ source/header files, second invocation is a 40ms
    mtime-skip.

  - `c10/util/.build.ae` — explicit 39-file source list (out of 42
    upstream `.cpp` files) compiled by `c.compile` with `g++
    -std=c++20`. Demonstrates the no-glob contract: upstream
    `file(GLOB C10_SRCS CONFIGURE_DEPENDS *.cpp …)` would silently
    rope in `env.cpp` / `signal_handler.cpp` / `tempfile.cpp` which
    pull in `<fmt/format.h>` that isn't wired yet. The explicit list
    makes those 3 omissions a visible TODO instead of a build
    failure. Produces 39 ELF `.o` objects.

  - `torchgen/.whl.ae` — declares torchgen as an installable Python
    package via `python.wheel_registry`, so downstream `.build.ae`
    consumers can `build.dep` on it.

  Plus `itests/.gitignore` adjustments to allow `.codegen.ae` and
  `*.whl.ae` overlay files through the gitignore allowlist.

- **`lib/aether`: extern link-failure diagnostic hint** (Option B from
  `asks/transitive-regen-extern-followup.md`). When gcc fails with
  `undefined reference to <sym>` during a manual aether.program link,
  aeb now scans every `module_generated.c` under the workspace root,
  groups any symbols that resolve to sibling Aether modules, and emits
  a `regen_with("<path>", "<caps>")` hint line per defining sibling.
  Symbols that don't resolve to a project module (libc, runtime libs)
  produce no hint — true C externs aren't false-flagged. Covered by
  `tests/test_aether_extern_diagnostics.ae`.
