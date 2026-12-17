# mockerface

Mockerface turns signatures into mock modules.

```sh
mockerface [--stubs | --hooks] [-I DIR]... [--open MODULE]... [--ocamlc PATH] -o DIR INPUT...
```

Inputs:

- a `.mlo`: one mock per top-level `module X : sig ... end` item;
- a `.mli`: one mock, named after the file;
- a `.cmi`: one mock, its signature printed back to source.

For each module it writes `x.mli` and compiles it to `x.cmi`, in dependency
order. That is enough to type-check a unit against the mocks, which is how
an outerface is checked:

```sh
mockerface foo.mlo -o mocks
ocamlc -c -nocwd -I mocks foo.ml   # compiles = the outerface is sound
```

(`-nocwd`: the compiler searches the current directory first, where the
real `.cmi` files may be.) `mockerface --help` lists the options.

## Options and behaviour worth knowing

- `-I DIR` makes other libraries visible to the mocks (the current
  directory is not: mocks are compiled with `-nocwd`); `--open MODULE` opens
  a module in every mock, as `ocamlc -open` does (e.g. the alias module of a
  dune wrapped library, for `.mli` files that name their siblings `Helper`
  rather than `Mylib__Helper`).
- The files written by the previous run into `DIR` are listed in
  `DIR/.mockerface` and removed first, so a module dropped from the input
  does not linger in `DIR`. An input is never overwritten by its mock.
- An `external` of a C function is mocked as a `val`, so that mocks never
  need the C library; `%` builtins (such as `%identity`) stay externals.
- A `.cmi` whose signature has no source form (a recursive type referring
  both to itself and to a shadowed outer type of the same name) is refused
  with an error naming the type.
- The `ocamlc` used must be the OCaml version mockerface was built with.
- Exit status: 0 on success, 1 on an error reported on standard error, 124
  on a command-line error, 125 on an internal error (a bug).

## Failing stubs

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
or hang there. In practice: 70 values in 12 of the 133 modules of
compiler-libs.common and unix, and 9 values in 7 of the 71 Stdlib modules.

## Hooks

With `--hooks`, mockerface writes implementations whose functions a test
configures and whose calls they record. For each module `Bar` it writes,
besides `bar.mli` and `bar.cmi`:

- `mockerface_hooks__Bar.ml`, `.cmi` and `.cmo`: the companion, which owns
  Bar's types and holds a *hook* for each function and value of Bar;
- `bar.ml` and `bar.cmo`: Bar's implementation, made of the companion's
  types and functions, and of the values Bar reads from their hooks;

and, once, `mockerface_runtime.ml`, `.cmi` and `.cmo`: the counter that
numbers calls and the state of every hook (see [Several
directories](#several-directories)).

A program links the runtime first, then each module's companion followed by
the module, in dependency order:

```sh
mockerface --hooks baz.mli bar.mli -o h
ocamlc -I h h/mockerface_runtime.cmo h/mockerface_hooks__Baz.cmo h/baz.cmo \
  h/mockerface_hooks__Bar.cmo h/bar.cmo test.ml -o test.byte
```

### The hook of a function

For `val f : ?verbose:bool -> name:string -> int -> int`, the companion
holds:

```ocaml
module F : sig
  type call = { seq : int; verbose : bool option; name : string; arg3 : int }
  val set : (call -> int) -> unit   (* the result, computed from the call *)
  val returns : int -> unit
  val raises : exn -> unit
  val calls : unit -> call list     (* in order, configured or not *)
  val reset : unit -> unit          (* no behaviour, no calls *)
end
```

The arguments become the fields of `call`: a labelled argument under its
label, an optional one as an option, a positional one as `arg<i>`, `i`
being its position among all the arguments. The arguments are those of
the type expanded through its abbreviations (with `type cb = int -> int`,
`val mk : unit -> cb` takes two), and a call is recorded when the last one
is applied. `seq` numbers every call to a
hooked function in the program, so that a test can check the order of
calls to different functions. A function no test configured raises
`Mockerface_runtime.Unconfigured "Bar.f"`; its call is recorded first.

```ocaml
module H = Mockerface_hooks__Bar

let () =
  H.F.returns 3;
  assert (Bar.f ~name:"a" 1 = 3);
  H.F.set (fun c -> c.arg3 * 10);
  assert (Bar.f ~name:"b" 2 = 20);
  assert (List.map (fun (c : H.F.call) -> c.name) (H.F.calls ()) = [ "a"; "b" ])
```

The hook of `Bar.Sub.g` is `H.Sub.G`. Hooks also hold what Bar itself
uses (`hook`, `run`, `record`, `behaviour`); a test needs only the
functions above.

A polymorphic function gets a polymorphic behaviour and existential calls.
For `val id : 'a -> 'a`:

```ocaml
module Id : sig
  type call = Call : { seq : int; arg1 : 'a } -> call
  type behaviour = { run : 'a. 'a -> 'a }
  val set : behaviour -> unit
  val raises : exn -> unit
  val calls : unit -> call list
  val reset : unit -> unit
end
```

`returns` exists only when the result type has no type variable (it does
for `val length : 'a list -> int`).

A hook is named after its value, capitalised. While that name is taken, by
a module of the same signature (`val safe` next to `module Safe`), by a
module that a type of the unit mentions (`val format` with
`Format.formatter`), or by an earlier hook, `_` is appended: `Safe_`,
`Format_`.

### Types and values

The companion owns Bar's types; `bar.ml` re-exports them, and Bar's
exceptions and extension constructors. An abstract type `t` gets a
representation, `Mock_t of int`, and `H.mock_t : int -> H.t` makes values of
it. To a test, `Bar.t` stays abstract: it gets `Bar.t` values from Bar's
functions, and sees them as `H.t` in the calls they record.

```ocaml
H.Make.returns (H.mock_t 5);           (* Bar.make () gives "5" *)
H.Use.returns ();
Code_under_test.run ();                (* calls Bar.use (Bar.make ()) *)
assert (List.map (fun (c : H.Use.call) -> c.arg1) (H.Use.calls ()) = [ H.mock_t 5 ])
```

A value is computed when its module is initialised, before any test runs.
Its hook holds `value : ty option ref`, initialised with the dummy that
`--stubs` would use; Bar reads it when it is initialised. A *fixture*
module, linked between the companion and Bar, may set it. When no dummy
exists, the hook holds `None` and a warning names the value: unless a
fixture sets it, Bar raises `Assert_failure` when it is initialised. A
value of another unit's abstract type comes from that unit's functions:

```ocaml
(* fixture.ml, linked after mockerface_hooks__Bar.cmo, before bar.cmo *)
let () =
  Mockerface_hooks__Baz.Open_.returns (Mockerface_hooks__Baz.mock_handle 9);
  Mockerface_hooks__Bar.Handle.value := Some (Baz.open_ "fixture")
```

### Items with no hook

These are stubbed as with `--stubs`, in the companion, and each is named in
a warning:

- operators, and values whose name starts with `_`;
- polymorphic values (a reference cannot be polymorphic): they keep their
  dummy;
- functions with a polymorphic parameter, an argument labelled `seq` or
  named like another field of `call`, or a type named `call` (or
  `behaviour`, for a polymorphic function) that the hook's own type would
  hide;
- functions and values whose type names a type the unit hides, such as the
  predefined `option` of an optional argument in a unit that defines its own
  `option`;
- the values of a submodule that a type of the unit applies to a functor
  (`Set.Make(Key).t`): the submodule must be the companion's, which
  computes them before any fixture runs;
- functors and recursive modules, which Bar takes from the companion.

`Stdlib` and `CamlinternalFormatBasics`, which the hooks depend on, cannot
be given hooks, nor can modules named `Mockerface_runtime` (at any level)
or `Mockerface_hooks__X`.

The promise: **the program always links**; **it starts unless a linked
module holds a value with neither a dummy nor a fixture**; a hooked
function does what its hook was told, or raises `Unconfigured`; a function
with no hook fails at its first call, as a stub does.

### Several directories

Directories of hooks that link into one program share one runtime, and one
`seq`. A run writes `mockerface_runtime.ml` unless it finds
`mockerface_runtime.cmi` in `-o DIR` (once the previous run's files are
removed) or in a `-I` directory, in that order; the hooks are then compiled
against the one found:

```sh
mockerface --hooks baz.mli -o d1           # writes the runtime
mockerface --hooks -I d1 bar.mli -o d2     # uses d1's
ocamlc -I d1 -I d2 d1/mockerface_runtime.cmo d1/mockerface_hooks__Baz.cmo d1/baz.cmo \
  d2/mockerface_hooks__Bar.cmo d2/bar.cmo test.ml -o test.byte
```

The runtime is compiled with `-no-keep-locs`, so that its digest depends
only on its text and the compiler, not on where it was written. A runtime
found with another digest (another mockerface, edited, or compiled again
with locations, as `ocamlopt d1/mockerface_runtime.ml` does) is refused
before anything is written:

```
mockerface: error: `d1/mockerface_runtime.cmi` is not this mockerface's runtime (another version, edited, or compiled without -no-keep-locs); regenerate `d1` or drop `-I d1`
```

Under dune, the directories are `(wrapped false)` libraries, the second
depending on the first. The first is compiled with `-no-keep-locs`; the
rule that makes the second passes `-I` on the directory of the first's
compiled runtime:

```
; d1/dune
(library
 (name d1)
 (wrapped false)
 (flags (:standard -no-keep-locs)))
(rule
 (targets baz.ml baz.mli mockerface_hooks__Baz.ml mockerface_runtime.ml)
 (deps ../src/baz.mli)
 (action (run mockerface --hooks %{deps} -o .)))

; d2/dune
(library
 (name d2)
 (wrapped false)
 (libraries d1))
(rule
 (targets bar.ml bar.mli mockerface_hooks__Bar.ml)
 (deps ../src/bar.mli %{cmi:../d1/mockerface_runtime} %{cmi:../d1/baz})
 (action
  (system
   "mockerface --hooks -I $(dirname %{cmi:../d1/mockerface_runtime}) ../src/bar.mli -o .")))
```

What goes wrong:

- Two directories made without `-I` each hold a runtime: linking both fails
  with "Multiple definitions of module Mockerface_runtime".
- A later run into `d1` without `--hooks`, or one that finds another
  runtime, removes `d1`'s: `d2` then links only once regenerated.
- Two directories that mock the same unit cannot be linked together.
