# Contributing

Bug reports and pull requests are welcome; open an issue before working on
a new feature. [CLAUDE.md](CLAUDE.md) holds the project's conventions and
checks; it is written for AI coding agents but serves people too.

## Building and testing

```sh
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune build @selftest        # about five minutes
opam exec -- dune build @selftest-full   # about 45 minutes
```

The tests (`test/mockerface/*.t`, `test/otterface/*.t`, `test/ddmin`,
`test/mockdir`, `test/merge`) include two checks over the whole standard library: every
Stdlib interface prints to source that recompiles identically, and failing
stubs for every Stdlib interface compile.

`dune build @selftest` (not part of `runtest`) runs `test/self/run.sh`:
mockerface on itself and on its dependencies (compiler-libs.common,
cmdliner, unix: 134 interfaces). Their stubs compile, mockerface's own
sources type-check against the mocks alone, and it links against the stubs.
Then otterface runs on three of its own units, compiled as dune does, and
each unit must compile against mockerface's mocks of its outerface alone;
then on the same three units and their library's alias module as a
library, which must build against the mocks of its outerface alone.
`dune build @selftest-full` does the same for all 16 units, and for each
library of `lib/`.

## Switch and formatting

The project has a local opam switch (`_opam/`, created with
`opam switch create . ocaml-base-compiler.5.5.2 --deps-only`) holding only
the compiler, dune and cmdliner. It has no `ocamlformat`: run `dune fmt`
from a switch that has ocamlformat 0.30.0.
