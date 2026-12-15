# otterface

Otterface infers the *outerface* of an OCaml compilation unit: a cut-down
signature of everything the unit uses from other modules, written to a `.mlo`
file. It is the counterpart of `ocamlc -i`, which infers what a unit
provides. This repository holds two tools sharing one library:
**otterface**, which infers outerfaces, and **mockerface**, which turns
signatures into mock modules.

## otterface

```sh
otterface [-o FILE] [-v] [--mock-stdlib] -- COMPILE-COMMAND...
```

Give it the command that compiles the unit, after `--`, as dune runs it
(`dune rules` prints it) or as you would type it:

```sh
otterface -o foo.mlo -- ocamlc -c -I lib foo.ml
mockerface foo.mlo -o mocks
ocamlc -c -nocwd -I mocks foo.ml   # compiles = the outerface is sound
```

Check with the flags of the compile command, its `-I` directories replaced
by the mocks. A unit with an interface: compile `foo.mli` against the mocks
first (`ocamlc -c -nocwd -I mocks -o out/foo.cmi foo.mli`), then `foo.ml`
with `-cmi-file out/foo.cmi`.

The `.mlo` holds one `module X : sig ... end` per compilation unit the unit
depends on, under the unit's real name (`Stdlib__List`, `Mylib__Helper`), so
that the mocks mockerface makes from it stand in for the real interfaces.

How it works: otterface compiles the unit as given (its `.mli` first, if
there is one next to the source) and records, from the typed trees of both,
what every name resolves to. It mocks each interface the unit imports, then
shrinks the mocks, by hierarchical delta debugging, for as long as two
things hold: the unit compiles against the mocks alone with every name
resolving to the same item at the same type, and each real interface still
matches its mock. What the `.mlo` promises:

- **sound**: the unit compiles against it, with the same meaning;
- **faithful**: the real interfaces satisfy it. Otterface only deletes and
  abstracts; it never invents a type. Functor parameters and module type
  definitions are left whole, since shrinking them would demand more;
- **1-minimal** for its operations: removing any one module or item, making
  any one type or module type abstract, dropping any one manifest, variance
  or injectivity annotation breaks soundness or faithfulness. A minimum may
  not exist: OCaml signatures cannot say "x and f agree on some type"
  without naming it.

Variants and records are kept whole or made abstract, never cut down: the
real definition would no longer match. Constructors and fields the unit
never builds, matches, reads or writes are marked `[@otterface.unused]`.

Options and limits:

- `-v` reports progress and the number of checks. Each check compiles the
  mocks that changed and the unit, in about 0.1 s for a unit using
  compiler-libs, which takes a few thousand checks: the 16 units of this
  repository take from a few seconds to a few minutes each.
- By default `Stdlib` and `CamlinternalFormatBasics` stay real and the
  `Stdlib__X` modules the unit imports are mocked. `--mock-stdlib` mocks
  them too; check the result with `ocamlc -nostdlib -nocwd -I mocks`.
- The command runs from the current directory, which stays on its load
  path unless it has `-nocwd`. It must not run a preprocessor (`-pp`,
  `-ppx`): give the command that compiles dune's preprocessed `foo.pp.ml`
  instead. `-args` files are read; output, warning, debugging and dump
  flags are dropped; flags that change typing are kept.
- Units the command reaches only through `-H` are mocked apart and seen
  through `-H`, as in the real build: such a unit does not shadow a Stdlib
  module of the same name. Mockerface writes every mock into one directory,
  where it would: check such an outerface with that mock moved into a
  directory passed with `-H`.
- OCaml 5.5 only: the typed tree otterface reads changes between versions,
  and the compiler in the command must be the version otterface was built
  with.
- Exit status as for mockerface, and 130 when interrupted.

## mockerface

Mockerface turns signatures into mock modules.

```sh
mockerface [--stubs] [-I DIR]... [--open MODULE]... [--ocamlc PATH] -o DIR INPUT...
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
ocamlc -c -nocwd -I mocks foo.ml   # compiles = the outerface is sound
```

(`-nocwd`: the compiler searches the current directory first, where the
real `.cmi` files may be.)

Options and behaviour worth knowing:

- `-I DIR` makes other libraries visible to the mocks (the current
  directory is not: mocks are compiled with `-nocwd`); `--open MODULE` opens
  a module in every mock, as `ocamlc -open` does (e.g. the alias module of a
  dune wrapped library, for `.mli` files that name their siblings
  `Helper` rather than `Mylib__Helper`).
- The files written by the previous run into `DIR` are listed in
  `DIR/.mockerface` and removed first, so a module dropped from the input
  does not linger in `DIR`. An input is never overwritten by its mock.
- An `external` of a C function is mocked as a `val`, so that mocks never
  need the C library; `%` builtins (such as `%identity`) stay externals.
- A `.cmi` whose signature has no source form (a recursive type referring
  both to itself and to a shadowed outer type of the same name) is refused
  with an error naming the type.
- The `ocamlc` used must be the OCaml version mockerface was built with.
- Exit status: 0 on success, 1 on an error reported on standard error,
  124 on a command-line error, 125 on an internal error (a bug).

### Failing stubs

With `--stubs`, mockerface also writes and compiles `x.ml`, an
implementation made of failing stubs. What it promises:

- **the program always links** against the stubs;
- **it starts unless a linked module holds a value no stub can build**, and
  mockerface names each such value in a warning;
- **it fails at the first call to a stub**, with `Assert_failure`, or
  `Undefined_recursive_module` for a function of a recursive module.

How the stubs are made:

- types are copied; abstract types get a constant constructor, and types
  defined here lose `private`;
- functions raise `Assert_failure` when called;
- other values get a dummy value built from their type (`0`, `[]`, a
  constant constructor, a GADT constructor that fits, a record...);
- submodules, functors, exceptions and module aliases are supported; classes
  are not. Recursive modules made only of functions use `module rec`, which
  needs `CamlinternalMod` at run time.

A value gets no dummy when its type is an abstract type owned by another
unit (`Predef.path_int : Path.t` needs an `Ident.t`, which only `Ident` can
create), a type variable, an object type, a GADT whose constructors do not
fit, a type reached through a functor application (`F(X).t`) or `bytes`. It
is bound to `assert false`, which type-checks at any type but raises while
its module is initialised, so a program linking that module stops at
startup; inside a functor, it raises when the functor is applied. No
well-typed stub can do better: OCaml initialises every linked module before
the program's own code runs, so a value that cannot be built can only fail
or hang there. In practice: 70 values in 12 of the 134 modules of
compiler-libs.common, cmdliner and unix, and 9 values in 7 of the 71 Stdlib
modules.

## Building and testing

```sh
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune build @selftest        # a few minutes
opam exec -- dune build @selftest-full   # about half an hour
```

The tests (`test/mockerface/*.t`, `test/otterface/*.t`, `test/ddmin`,
`test/mockdir`) include two checks
over the whole standard library: every Stdlib interface prints to source
that recompiles identically, and failing stubs for every Stdlib interface
compile.

`dune build @selftest` (not part of `runtest`) runs `test/self/run.sh`:
mockerface on itself and on its dependencies (compiler-libs.common,
cmdliner, unix: 134 interfaces). Their stubs compile, mockerface's own
sources type-check against the mocks alone, and it links against the stubs.
Then otterface runs on three of its own units, compiled as dune does, and
each unit must compile against mockerface's mocks of its outerface alone.
`dune build @selftest-full` does the same for all 16 units.

The project has a local opam switch (`_opam/`, created with
`opam switch create . ocaml-base-compiler.5.5.2 --deps-only`) holding only
the compiler, dune and cmdliner. It has no `ocamlformat`: run `dune fmt`
from a switch that has ocamlformat 0.30.0.

## Contributing

Bug reports and pull requests are welcome; open an issue before working on a
new feature. [CLAUDE.md](CLAUDE.md) holds the project's conventions and
checks; it is written for AI coding agents but serves people too.

## License

ISC, copyright Tarides; see [LICENSE.md](LICENSE.md).
