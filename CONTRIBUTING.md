# Contributing

Bug reports and pull requests are welcome; open an issue before working on
a new feature. [CLAUDE.md](CLAUDE.md) holds the project's conventions and
checks; it is written for AI coding agents but serves people too.

## Building and testing

```sh
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune build @selftest        # about five minutes
opam exec -- dune build @selftest-full   # about 80 minutes
```

`dune runtest` is the check a change must pass. The tests
(`test/mockerface/*.t`, `test/otterface/*.t`, `test/ddmin`, `test/mockdir`,
`test/merge`, `test/unbound`, `test/self/mockerface.sh`) include checks
over whole libraries: every Stdlib interface, and every interface of
compiler-libs.common and unix, prints to source that recompiles and prints
again identically, equivalent to the real interface; failing stubs and
hooks for each compile. mockerface also runs on the tools' own interfaces and on cmdliner,
and both tools' sources type-check against the mocks of their dependencies
and link against the stubs.

The self-tests are not part of `runtest`, nor required: CI runs them on
every push and pull request without blocking a merge.
`dune build @selftest` runs `test/self/otterface.sh` on a library of three
of otterface's own units with its alias module, and on a two-unit library
over compiler-libs' `Path` and `Ident`, with the commands dune runs; each
library must build against mockerface's mocks of its outerface alone.
`dune build @selftest-full` also runs otterface on each unit of
`lib/` and `bin/`, each of which must compile against the mocks of its own
outerface, and on each library of `lib/` whole.

## Switch and formatting

The project has a local opam switch (`_opam/`, created with
`opam switch create . ocaml-base-compiler.5.5.2 --deps-only`) holding only
the compiler, dune and cmdliner. It has no `ocamlformat`: run `dune fmt`
from a switch that has ocamlformat 0.30.0.

## Releasing

1. Bump `lib/sig/version.ml` (what `--version` prints; the archive opam
   fetches is not run through `dune subst`) and the tag in the links of
   `doc/index.mld`, and add a `changelog.md` entry.
2. With `main` green on CI, tag and release:
   `git tag -a vX.Y.Z -m "otterface X.Y.Z"`, `git push origin vX.Y.Z`,
   `gh release create vX.Y.Z`.
3. Submit to opam-repository from the project root:
   `opam publish --tag vX.Y.Z otterface` (with `--dry-run` first).
