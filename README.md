# otterface

Otterface infers the *outerface* of an OCaml compilation unit: a cut-down
signature of everything the unit uses from other modules, written to a `.mlo`
file. It is the counterpart of `ocamlc -i`, which infers what a unit
provides. This repository will hold two tools sharing one library; only
**mockerface** exists so far.

## mockerface

Mockerface turns signatures into mock modules.

```sh
mockerface [--stubs] [-I DIR]... [--ocamlc PATH] -o DIR INPUT...
```

Inputs:

- a `.mlo`: one mock per top-level `module X : sig ... end` item;
- a `.mli`: one mock, named after the file;
- a `.cmi`: one mock, its signature printed back to source.

For each module it writes `x.mli` and compiles it to `x.cmi`, in dependency
order. That is enough to type-check a unit against the mocks, which is how an
outerface is checked:

```sh
mockerface foo.mlo -o mocks
ocamlc -c -I mocks foo.ml   # compiles = the outerface is sound
```

With `--stubs`, it also writes and compiles `x.ml`, an implementation made of
failing stubs. What it promises:

- **the program always links** against the stubs;
- **it starts unless a linked module holds a value no stub can build**, and
  mockerface names each such value in a warning;
- **it fails at the first call to a stub** (`Assert_failure`).

How the stubs are made:

- types are copied, and abstract types get a constant constructor;
- functions raise `Assert_failure` when called;
- other values get a dummy value built from their type (`0`, `[]`, a
  constant constructor, a record...);
- submodules, functors, exceptions and module aliases are supported; classes
  are not.

A value gets no dummy when its type is an abstract type owned by another
unit (`Predef.path_int : Path.t` needs an `Ident.t`, which only `Ident` can
create), a GADT, a type variable, an object type or `bytes`. It is bound to
`assert false`, which type-checks at any type but raises while its module is
initialised, so a program linking that module stops at startup. No
well-typed stub can do better: OCaml initialises every linked module before
the program's own code runs, so a value that cannot be built can only fail
or hang there. In practice: 70 values in 12 of the 134 modules of
compiler-libs.common, cmdliner and unix, and 25 values in 8 of the 71 Stdlib
modules.

The `ocamlc` used must be the OCaml version mockerface was built with.

## Building and testing

```sh
opam exec -- dune build
opam exec -- dune runtest
```

The tests (`test/mockerface/*.t`) include two checks over the whole standard
library: every Stdlib interface prints to source that recompiles identically,
and failing stubs for every Stdlib interface compile.

`test/self/run.sh` runs mockerface on itself and on its dependencies
(compiler-libs.common, cmdliner, unix: 134 interfaces). Their stubs compile,
mockerface's own sources type-check against the mocks alone, and it links
against the stubs. Run it from the project root:

```sh
opam exec -- test/self/run.sh
```

The project has a local opam switch (`_opam/`, created with
`opam switch create . ocaml-base-compiler.5.5.2 --deps-only`) holding only
the compiler, dune and cmdliner.
