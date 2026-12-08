# build SDK — authoring notes

Surfaced by `ae help <script>.build.ae --lib .aeb/lib` when a name
below appears. See docs/cic-help.md for the mechanism.

## `dep` is a static edge, not a runtime call

`dep("path/to")` does nothing at execution time. It
is a DAG edge, extracted *statically* by a text scan (`tools/extract-deps`)
before any `.ae` file runs — the same shape as a Bazel `BUILD` dep.
The path must be a literal string (it is grepped, not evaluated), and
it points at the dependency's directory. If you
expected `dep(...)` to trigger a build action inline, it does not — it
only orders the graph.

Pattern: literal-name `dep`

## `build` vs `begin`

`bldr.build() { ... }` opens a build session and runs its block — the SDK
verbs (`java.javac()`, `rust.cargo_project()`, …) and `dep(...)` edges go
*inside* the block as bare calls, with no handle to thread. Call it once at
the top of `aeb(cap)`. `bldr.begin()` is the lower-level per-module entry the
orchestrator uses; a hand-written `.build.ae` almost always wants `build`.

Pattern: literal-name `begin`

## `skip` says "nothing tested here"; a println does not

When a node cannot test anything on this box (a toolchain, an extension or a
runtime it needs is absent), call `bldr.skip("why")` inside the
`bldr.build() { ... }` block and `return 0`. It prints
`<dir>: SKIPPED — <why>`, the telemetry row reads SKIPPED and the block
names the node, and `aeb --strict-skips` (or `AEB_STRICT_SKIPS=1`) makes the
run fail. A hand-rolled `println("x: SKIPPED ...")` + `return 0` is a plain
pass to aeb: a presubmit goes green having tested nothing.

Pattern: literal-name `skip`
