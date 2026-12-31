# otterface

Otterface infers the *outerface* of an OCaml compilation unit, or of a
library: a cut-down signature of everything it uses from other modules,
written to a `.mlo` file.

```sh
otterface [-o FILE] [-v] [--mock-stdlib] [--source-names] [--interface UNIT=FILE]... -- COMPILE-COMMAND... [-- COMPILE-COMMAND...]...
```

Give it the command that compiles the unit, after `--`, as dune runs it
(see [commands from dune](#commands-from-dune)) or as you would type it;
several commands give [a library's outerface](#a-librarys-outerface).
`otterface --help` lists the options.

## Checking an outerface

```sh
otterface -o foo.mlo -- ocamlc -c -I lib foo.ml
mockerface foo.mlo -o mocks
mkdir real
cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml   # compiles = sound
```

Check with the flags of the compile command, its `-I` directories replaced
by the mocks, and only `Stdlib` itself real (`real/`, with `-nostdlib`):
with the standard library directory on the load path, a `Stdlib__X` missing
from the mocks would be found there. A unit with an interface: compile
`foo.mli` against the mocks first (`ocamlc -c -nostdlib -nocwd -I real -I
mocks -o out/foo.cmi foo.mli`), then `foo.ml` with `-cmi-file
out/foo.cmi`. (`-nocwd`: the compiler searches the current directory
first, where the real `.cmi` files may be.)

## A library's outerface

```sh
otterface -o mylib.mlo \
  -- ocamlc -c -I . -no-alias-deps -w -49 -o mylib.cmo mylib.ml \
  -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__A.cmo a.ml \
  -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__B.cmo b.ml
```

Several commands, separated by `--`, make a library: give every command
that compiles one of its units, its alias module included (dune's
`mylib.ml-gen`), all running the same compiler. The `.mlo` then holds what
the library needs from other libraries; its own units (the units of the
commands) are left out. Otterface infers each unit's outerface, merges them
module by module and item by item, and shrinks the merge again for as long
as the library builds against it with every name resolving as before.

Check it by building the library against the mocks: the alias module
first, then each unit after those it uses, with the flags of its command,
its `-I` directories replaced by the mocks and by the directory the units
are compiled into, and only `Stdlib` itself real, as for a unit.

```sh
mockerface mylib.mlo -o mocks
mkdir real out
cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -w -49 -o out/mylib.cmo mylib.ml
ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__A.cmo a.ml
ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__B.cmo b.ml
```

A unit the alias module is not given for is a dependency like any other,
mocked. A unit is mocked apart and seen through `-H` (see below) when some
command reaches it through `-H` and none through `-I`.

## Commands from dune

Since dune 3.22, every build records the processes it runs in
`_build/trace.csexp`, and `dune trace commands` prints them as shell
commands. The commands of a library are the `ocamlc` commands that compile
an implementation (`-c -impl`) into its object directory,
`.<library>.objs/byte/`, the alias module (`<library>.ml-gen`) first and
preprocessed units (`foo.pp.ml`) included. Its interfaces (`-c -intf`) are
left out: otterface compiles the `.mli` next to each source itself. The
commands run from `_build/default`, and so does otterface:

```sh
dune clean
dune build -p mypkg --cache=disabled
dune trace commands --trace-file=_build/trace.csexp \
  | grep -e ' -c -impl ' | grep -e ' -o src/\.mylib\.objs/byte/' \
  | sed -e 's/^(cd _build\/default && //' -e 's/)$//' > commands
(cd _build/default && otterface -o ../../mylib.mlo $(sed 's/^/-- /' ../../commands))
```

The trace holds only the processes the build ran: a unit that was up to
date, or restored from dune's cache, has no command there. Hence a build
from clean, with the cache disabled.

## A dependency's interface written by hand

Otterface prints each dependency's interface from its `.cmi`. A few cannot
be printed (otterface says which item, and why), or their mock does not
behave like the real interface; the error then names the dependency.
Write that interface yourself, as a `.mli`, and give it with
`--interface UNIT=FILE`:

```sh
otterface -o foo.mlo --interface Dep=dep-by-hand.mli -- ocamlc -c -I lib foo.ml
```

`UNIT` is the dependency's compilation unit name (`Dep`, `Mylib__Helper`).
The file stands in for the printed interface: it is checked like any mock
(the real interface must match it, and the unit must compile against it
with every name resolving as before), then shrunk like one. In the `.mlo`,
that dependency's signature starts with `[@@@otterface.supplied]`. A file
the real interface does not match is refused, and so is a `UNIT` the unit
does not depend on, or `Stdlib` and `CamlinternalFormatBasics` without
`--mock-stdlib` (they are not mocked then).

## The `.mlo`

It holds one `module X : sig ... end` per compilation unit the unit depends
on, under the unit's real name (`Stdlib__List`, `Mylib__Helper`), so that
the mocks [mockerface](mockerface.md) makes from it stand in for the real
interfaces.

For reading, `--source-names` names modules as sources do instead. A unit
that a module alias of another names is printed in place of that alias:
`module Mylib : sig module Helper : sig ... end end` for `Mylib__Helper`,
or, with `--mock-stdlib`, `Stdlib__List` inside `Stdlib`. A unit of the
standard library is printed under its name in `Stdlib` (`List`), unless
another module has that name. Every path keeps its meaning. A path that the
new place of a unit would capture (in `Mylib.Helper`, a `Seq` meaning
Stdlib's, after Mylib's own `Seq`) is written `Stdlib.Seq`, or, when it
cannot be qualified, the unit stays under its unit name. The mocks that
mockerface makes of such a `.mlo` do not stand in for the real interfaces.

A dependency without an interface has an inferred signature, where typing
may have made two places of a value's type one type: `List.mem x xs` makes
`?x` and the list's elements one `string` in
`val f : ?x:string -> string list -> bool`. A unit that names one of them
through an abbreviation (`Import.String.t`) names the other so too. An
alias says so: `val f : ?x:(string as 'a) -> 'a list -> bool`. The `.mlo`
keeps such an alias only where the unit's types depend on it.

Variants and records are kept whole or made abstract, never cut down: the
real definition would no longer match. Constructors and fields the unit
never builds, matches, reads or writes are marked `[@otterface.unused]`.

An `external` of a dependency stays an `external`, with its C function's
name: `include` and `module type of` copy it into the unit's signature, and
the `.mlo` shows which C functions the unit can reach through its
dependencies. Mockerface turns it into a `val` when it mocks the `.mlo`, so
the mocks never need the C function.

The unit's own `external` declarations are not part of its outerface,
which only says what it uses from other modules. The C functions a unit
declares are listed by `ocamlobjinfo foo.cmo`, under "Primitives declared
in this module".

## How it works

Otterface compiles the unit as given (its `.mli` first, if there is one next
to the source) and records, from the typed trees of both, what every name
resolves to. It mocks each interface the unit imports, then shrinks the
mocks, by hierarchical delta debugging, for as long as two things hold: the
unit compiles against the mocks alone with every name resolving to the same
item at the same type, and each real interface still matches its mock.

## What the `.mlo` promises

- **sound**: the unit compiles against it, with the same meaning;
- **faithful**: the real interfaces satisfy it. Otterface only deletes and
  abstracts; it never invents a type. Functor parameters and module type
  definitions are left whole, since shrinking them would demand more;
- **1-minimal** for its operations: removing any one module or item, making
  any one type or module type abstract, dropping any one manifest, variance
  or injectivity annotation, or any one alias in a value's type (see
  [the `.mlo`](#the-mlo)) breaks soundness or faithfulness. A minimum may
  not exist: OCaml signatures cannot say "x and f agree on some type"
  without naming it.

A library's `.mlo` promises the same of the library: it builds against it
with every unit's names resolving as before, the real interfaces satisfy
it, and no single operation applies without breaking either.

## Options and limits

- `-v` reports progress, the number of checks, and how many of them were
  rejected before compiling. Most candidates remove a declaration that the
  unit or a kept item still names: such a candidate is rejected on that
  unbound name, without starting the compiler. Any other check compiles the
  mocks that changed and the unit, in about 0.06 s for a unit using
  compiler-libs. `lib/sig/deps.ml`, a unit of this repository over
  compiler-libs, takes about 2200 checks, more than nine in ten of them
  rejected, in about ten seconds.
- By default `Stdlib` and `CamlinternalFormatBasics` stay real and the
  `Stdlib__X` modules the unit imports are mocked. `--mock-stdlib` mocks
  them too; check the result with `ocamlc -nostdlib -nocwd -I mocks`.
- `--source-names` names modules as sources do, for reading (see
  [the `.mlo`](#the-mlo)).
- `--interface UNIT=FILE` uses an interface written by hand for a
  dependency (see [above](#a-dependencys-interface-written-by-hand)).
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
- Exit status: 0 on success, 1 on an error reported on standard error, 124
  on a command-line error, 125 on an internal error (a bug), 130 when
  interrupted.
