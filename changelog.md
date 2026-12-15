# Changelog

Completed work, most recent first.

## 2026-12-15: Design of mockerface level 3 (test doubles)

Explored the opam package `mock` and rejected it as a runtime (no computed
results, no polymorphic functions); designed companion modules owning the
unit's types, per-function handles, existential calls for polymorphic
functions, and a global call sequence. A hand-written prototype compiled and
ran on OCaml 5.5.2. Decisions recorded in the design document.

## 2026-12-15: Logo and its provenance (branch `logo`, not merged)

A watercolour logo generated with Gemini from a CC0 StockSnap photo, with the
source photo, a screenshot of its CC0 licence, and `logo/README.md`
recording provenance and the open rights decisions.

## 2026-12-15: CLAUDE.md

Commands, mockerface's pipeline, the printer's scoping rules, how stubs are
made, and the documents that state the `--stubs` promise.

## 2026-12-15: mockerface review fixes

A Fable review's 16 findings and 4 decisions: inputs never overwritten,
stale mocks removed (`DIR/.mockerface`), C externals mocked as values,
`--open`, unprintable types refused, GADT dummies, private re-exports kept,
`dune build @selftest`. Self-test: mockerface on itself and on
compiler-libs.common, cmdliner and unix (134 interfaces).

## 2026-12-15: mockerface MVP

Level 1 (`.mli` + `.cmi` mocks in dependency order) and level 2
(`--stubs`: failing stubs that always link), from `.mlo`, `.mli` and `.cmi`
inputs; every Stdlib interface prints back identically and gets compiling
stubs.

## 2026-12-15: Project set-up

Design document reviewed and amended, research paper (Shao & Appel,
*Smartest Recompilation*) ingested into `local/papers/`, local opam switch,
git repository.
