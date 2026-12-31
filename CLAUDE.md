# CLAUDE.md

Guidance for AI coding agents, and the people driving them, working on
otterface. Machine- or person-specific notes go in `CLAUDE.local.md`
(gitignored), never here.

## What this is

Two tools. **otterface** infers the *outerface* of an OCaml compilation unit
(a minimized `.mlo` signature of what it uses from other modules).
**mockerface** turns signatures (`.mlo` / `.mli` / `.cmi`) into mock
modules, either type-check-only (`.mli` + `.cmi`), or with `--stubs` failing
stubs (`.ml` + `.cmo`), or with `--hooks` implementations that a test
configures and that record their calls. README.md is the front page; `doc/otterface.md` and
`doc/mockerface.md` state each tool's user-facing behaviour and promises;
CONTRIBUTING.md covers building and testing.

## Contributing

AI-assisted contributions are welcome. Whoever opens the pull request
answers for it: understand the change, and run the checks below before
asking for review.

- **Direction belongs to the maintainer.** The roadmap is not in the
  repository; `backlog.md` is gitignored and the maintainer's own. Do not
  create one. Bug fixes, tests and documentation can go straight to a pull
  request; open an issue first for a new feature, a new option, or anything
  that changes a promise stated in `doc/otterface.md` or
  `doc/mockerface.md`.
- **Record the change in `changelog.md`.** Add an entry at the top, most
  recent first, in the existing form: `## YYYY-MM-DD: <title>`, then a short
  paragraph in the past tense saying what changed and why.
- **Checks:** `dune build` with no warnings and `dune runtest`; `dune fmt`
  before committing (see Commands). The self-tests (`@selftest`,
  `@selftest-full`) are not required: CI runs them without blocking a
  merge, and a failure there is a bug like any other.
- **Licence:** ISC (`LICENSE.md`); contributions are accepted under it. Do
  not copy code from the OCaml compiler's sources: they are LGPL-2.1, and a
  copied file would have to keep that licence. Calling `compiler-libs` is
  fine.
- **Commits:** one topic per commit, with a message that says why. Credit an
  AI assistant with a `Co-Authored-By:` trailer.

## Commands

Run commands from the project root, through `opam exec --` (not
`eval $(opam env)`), so that a local switch in `_opam/` is picked up. The
switch needs OCaml 5.5, dune and cmdliner; CONTRIBUTING.md gives the
command to create a local one (5.5.2). The cram tests' expected output holds
for any OCaml 5.5.x (checked on 5.5.0 and 5.5.2; the opam package runs them
on every version its constraint allows), and another minor version fails
them.

```sh
opam exec -- dune build
opam exec -- dune runtest                              # all cram tests
opam exec -- dune runtest test/mockerface/stubs.t     # one cram test
opam exec -- dune promote                              # accept new cram output
opam exec -- dune build @selftest                      # ~4 min, not in runtest
opam exec -- dune build @selftest-full                 # ~60 min: every unit, library
opam exec -- dune exec -- mockerface --help
opam exec -- dune exec -- otterface --help
```

Formatting uses ocamlformat 0.30.0 (`.ocamlformat`), which is not a
dependency. Run `dune fmt` from a switch that has it, e.g.
`opam exec --switch=<that switch> -- dune fmt`.

`runtest` includes `test/self/mockerface.sh` (about 35 s): mockerface on
the tools' own interfaces and on their dependencies (compiler-libs.common
and unix, closed; cmdliner); those mocks print again identically and are
equivalent to their real interfaces (`test/faithful`); both tools' sources
type-check against them and link against the stubs; hooks of the same
dependencies compile. Its output, with the values with no dummy counted by
module and the items with no hook by reason, is compared with
`test/self/mockerface.expected`.

`@selftest` and `@selftest-full` run `test/self/otterface.sh`, with the
commands dune runs. `@selftest`: otterface on three units of `lib/sig` plus
the alias module as a library, and on a two-unit library over `Path` and
`Ident`, each checked by building the library against mockerface's mocks of
its outerface alone. `@selftest-full` adds every unit of `lib/` and `bin/`,
each checked by compiling it against the mocks of its own outerface, and
each library of `lib/` whole: it is the only run of otterface on units
using `Types`, `Typedtree`, `Includemod` or Cmdliner, and of merges at
scale. Run it after changing pruning, checks, `Walk`, `Mock.merge` or
`Mockdir`.

If `_build` looks inconsistent (a target that dune will not rebuild), run
`opam exec -- dune clean`: dune trusts its own record of `_build`.

## Architecture

The compiler is used in two ways: in-process through `compiler-libs` (parse,
print, build typing environments) and as a subprocess (`ocamlc -c`) to
compile and thereby check every generated file. The subprocess `ocamlc` must
be the version the tool was built with (`Ocamlc.check_version`). Both tools
compile every file through `Ocamlc.compile`, with `-nocwd`, `-no-alias-deps`
and `-no-keep-locs`: a `.cmi` holding locations has a digest that depends on
how its path was spelled, so a directory made with `-I d1` would stop
matching `d1` written again as `./d1`.

Pipeline (`bin/mockerface/main.ml`):

1. `Source.load` (lib/sig) turns every input into `(module name, Parsetree
   signature)`. A `.cmi` is printed with `Printer` and parsed back, after
   dropping the values no source can name (ppx_deriving_yojson's `val _`:
   one that, printed alone, does not parse back). Externals
   of C functions are demoted to `val` here, for both levels; otterface's
   mocks keep them (`~keep_externals`), since its checks never link and
   `include` copies an external into the unit's signature.
2. `Deps.order` sorts the mocks the way `ocamldep -map` would: every source,
   the real `Stdlib` and `--open` modules are alias maps for `Depend`, so
   `Seq.t` means a dependency on `Stdlib__Seq`. Mocks are compiled with
   `-no-alias-deps`, so aliases alone are not dependencies.
3. Level 1: each signature is written with `Pprintast` to `x.mli` and
   compiled. Previous outputs listed in `DIR/.mockerface` are removed first;
   inputs are never overwritten.
4. Level 2 (`--stubs`): each `x.cmi` is read back, an `Env` is built from the
   load path, `Stubs.structure` (lib/mock) walks the `Types.signature` and
   writes `x.ml`, which is compiled against `x.cmi`.
5. Hooks (`--hooks`): `mockerface_runtime.ml` (`Runtime`, lib/mock) is
   written and compiled unless a `mockerface_runtime.cmi` is found on
   `out :: includes` (out without the previous run's files); a found one is
   checked against `Runtime.expected_crc` before anything is written. Then
   for each unit `Hooks.generate` gives the companion
   `mockerface_hooks__X.ml` and `x.ml`, compiled in that order.

### Printer (lib/sig/printer.ml)

Turning a `Types.signature` back into source that recompiles is the
fragile part; `Printtyp` alone does not. The rules, each from a real failure:

- each syntactic group is printed in an environment with the groups before
  it, and itself only if it is recursive (OCaml's own scoping);
- a recursive-marked type group that only refers to an outer namesake prints
  as `type nonrec`;
- an item hidden by a later declaration but still referred to (Printtyp's
  `t/2`, `M/2.t`, `T/2`; re's `type s := t` then `type t`, ppx_deriving's
  `type nonrec exn = exn`) is renamed just before that declaration with a
  destructive substitution (`type t_0 := t`, `module M_0 := M`,
  `module type T_0 := T`); a recursive group referring to both itself and
  the hidden namesake is renamed too. Stubs and hooks run `Printer.aliases`
  on each signature before walking it: it inserts aliases as items
  (`type t_0 = t`, `module M_0 = M`), so that what they print themselves
  (modules, module aliases, dummies and their annotations) names the new
  name too. The new name has no `__`: Printtyp looks `c__0`'s prefix up as
  a unit (`c.cmi` holding `C` then fails). A name is looked up only when a
  later path starts with it: looking a module up may load an unrelated
  `.cmi` from the load path. A class, a class type, a `#c`, a type with a
  constraint (no destructive substitution of it compiles) and a type
  re-exported with its definition (`type u = t_0 = A | B` does not compile)
  cannot be renamed and raise `Printer.Unprintable`;
- nested signatures are printed by `Printer` itself, not by `Printtyp`;
- top-level module aliases print their raw target (`Stdlib__Arg`, never the
  `Stdlib.Arg` that `Printtyp` would produce, which is circular inside
  `Stdlib`);
- `unshadow` rewrites aliases of a global unit shadowed by a local module
  (`Misc.Stdlib`) to their unit name (`Stdlib__Format`);
- `Source.of_cmi` prints in an environment where the unit's own name, and
  every `Foo` such that the interface imports a `Foo__bar` but not `Foo`,
  are empty local modules: Printtyp writes `Foo__bar` as `Foo.Bar` whenever
  that resolves (`Out_type.rewrite_double_underscore_paths`), a path to the
  unit itself or to a unit the real interface does not import (cohttp-lwt's
  `Cohttp_lwt.S.call` inside `Cohttp_lwt__Client`, a cycle).

`test/mockerface/stdlib-roundtrip.t` is the gate: every Stdlib `.cmi` must
print, recompile and reprint identically, and the result must be equivalent
to the real interface (`test/faithful`, `Includemod` both ways, externals of
C functions demoted). `test/self/mockerface.sh` does the same for
compiler-libs.common and unix.

Parsetree text goes through `Source.print_signature` (mocks, `.mlo`) or
`Source.parenthesize_aliases` (stub annotations), never `Pprintast` alone:
Pprintast drops the parentheses of an alias that is the result of an arrow
(`'a -> (< m : 'b > as 'b)`), which then reads back as another type
(`test/mockerface/arrow-alias.t`).

### Stubs (lib/mock)

- Types are copied; abstract types defined here get a constant constructor
  `Mock_<name>` and lose `private` (a re-export of a private type keeps it).
- Functions become `fun` with the labels and arity of the expanded type,
  body `assert false`. `module rec M : S = M` is used only for recursive
  modules: it needs `CamlinternalMod` at run time, which depends on `Stdlib`,
  so mocks of Stdlib units could not use it.
- Other values get a dummy from `Dummy.value` (GADT constructors via
  `Ctype.unify` inside `Btype.snapshot`/`backtrack`; mutable dummies are
  annotated with their type so weak variables cannot escape, and so are
  functions with a polymorphic parameter, whose `fun` type-checks only
  against the declared type). When no dummy
  exists the value is `assert false` (it type-checks at any type) and a
  warning names it.
- Never use `Obj.magic`: a value of another unit's abstract type cannot be
  built, and that limit is documented, not worked around.

The promise of `--stubs` (always links; starts unless a linked module holds a
value no stub can build; fails at the first call to a stub) is stated in
`doc/mockerface.md`, `lib/mock/stubs.mli` and the `--stubs` help. Keep them
in sync, along with the counts of values with no dummy that
`doc/mockerface.md` quotes (from `stdlib-stubs.t` and
`test/self/mockerface.expected`).

### Hooks (lib/mock/hooks.ml, lib/mock/runtime.ml)

The design is in the design document's "Hooks" section. The rules,
each from a real failure:

- the companion owns the types (abstract ones get `Mock_t of int
  [@@unboxed]`, which keeps `[@@immediate]` types immediate); a companion
  naming `Bar.t` would see `bar.cmi`'s abstract type and `bar.ml` would stop
  matching `bar.mli`;
- the wrappers of functions and every stub live in the companion, and `bar.ml`
  re-exports them; a submodule is an alias of the companion's unless it holds
  values a fixture must set, and even then when a type applies it to a
  functor: `F(X).t` is a different type when Bar's `X` is a `struct` of its
  own;
- a hook avoids every module name of its signature (a structure cannot hold
  two modules of one name) and every module a printed path goes through
  (`val format` would hide `Format`); a submodule applied to a functor is
  found in the printed text, after an identifier or a `)` (`F(X)(Y).t`);
- generated code names only `Mockerface_runtime.*`, the hook's own items and
  the unit's types: a unit may define `ref`, `Some` or `raise`; a type that
  prints with a `/` has no source form there, and its function gets no hook
  (a hidden item is renamed first: the predefined `option` of an optional
  argument, in a unit that defines its own `option`, is `option_0`); no
  hook or submodule may be named `Mockerface_runtime`;
- a function whose type names `call` (or `behaviour`) unqualified gets no
  hook: the GADT `call` of a polymorphic function cannot be `nonrec`;
- the behaviour of a polymorphic function quantifies every variable, row
  variables included (`Tpoly` over `Ctype.free_variables`): an anonymous row
  variable in a polymorphic field is unbound;
- the runtime is compiled without `-open` or `-I`, and like every file
  without locations: its digest must be `Runtime.expected_crc` whatever
  directory it is written into and whatever the run's options;
- the hooks of a functor `Make` live outside its body, in `Make_`: each
  application runs the body again, so state made there is not the state a
  test reaches. A behaviour is a first-class functor over the parameters,
  applied at each call, and the result's types live in an applicative
  `Make_types`, so that `Make_types(X).t` is one type in the body, in a
  behaviour and in a test;
- the body starts with a module `K` holding the wrappers, and must: a later
  item of the result may hide a parameter (`module X`), and a parameter
  cannot be aliased (`module XA = X` makes `Make_types(XA).t` a different
  type). `K`'s own names avoid the parameters' (`CamlinternalMenhirLib`
  has a parameter `T`);
- the body re-exports `K`'s types by manifest: a structure cannot define a
  module twice, so it cannot `include Make_types (X)` and then define `Sub`;
- a functor whose result applies its own submodule (`Set.Make(K).t`) is
  stubbed: `Set.Make(K.T.K)` and `Set.Make(Make_types(X).K)` are different
  types (compiler-libs' `Identifiable.Make`);
- a submodule of the result is a `struct` in the body, never an alias of
  `K.T`'s: the types' functor holds no exception or external;
- a parameter's module type is declared once before the functor
  (`Make_param1`): printed in every hook, it would be captured by a
  submodule of `Make_` named after one of the result's (`X : Map.OrderedType`
  next to a result's `module Map`).

`test/mockerface/hooks.t` covers the hooks (functors included), `hooks-runtime.t` the shared
runtime, `hooks-dune.t` the dune recipe of `doc/mockerface.md` (dune run
inside the cram test), `stdlib-hooks.t` every Stdlib interface, and step 2d
of `test/self/mockerface.sh` compiler-libs.common, unix and cmdliner. The
promise of `--hooks` is stated in `doc/mockerface.md`,
`lib/mock/hooks.mli` and the `--hooks` help: keep them in sync.

## otterface (lib/outer, bin/otterface)

Pipeline (`bin/otterface/main.ml`):

1. `Command.parse` reads the compile command after `--` (unit name from
   `-o`, the `.mli` next to the source, `-I`/`-H`/`-open`; output and warning
   flags dropped; `-pp`/`-ppx` refused).
2. `Check.create` compiles the unit as given with `-bin-annot -stop-after
   lambda` into a scratch directory; `Walk.read` on its `.cmt` and `.cmti`
   is the reference: a fingerprint of every resolved path (with its type),
   every constructor and field used, and the inferred signatures.
3. `Prune.start`: one `Mock.t` per imported interface (printed from the real
   `.cmi`, or parsed from the `.mli` that `--interface UNIT=FILE` gives for
   it, `Mock.t.supplied`, which `Check.whole` and `Mock.merge` reload; real
   `Types.signature` kept for variance and the contract),
   seeded (values/exceptions the unit names, types reachable from what is
   kept), plus the units these mention, outlined (types abstract). A mock
   that then fails is taken whole, one at a time.
4. `Prune.run`: HDD* over the signature tree with `Ddmin`, each candidate
   judged by `Check.check`. A pass removes whole mocks, then shrinks each
   mock after the mocks that use it (`Check.order` reversed): its items, the
   mock itself if none is left, its features, its items again whenever the
   features changed (a definition made abstract frees what only it named),
   its submodules; so the first pass usually reaches the fixpoint (on every
   unit of `@selftest`) and the second only confirms it.
5. `Check.contract`, then `Mlo.print` with `[@otterface.unused]` markers
   (and `[@@@otterface.supplied]` first in a supplied unit's signature);
   with `--source-names`, `Names.sources` then prints a unit in place of
   the alias that names it and a Stdlib unit under its name in `Stdlib`
   (`Check.stdlib_aliases`), rewriting paths with their scope: a captured
   path is written `Stdlib.X`, or else the unit keeps its unit name.

Several commands (separated by `--`) make a library: steps 1-4 run for each
unit, then `Check.merge` merges the mocks of each dependency
(`Mock.merge`: item by item in the real interface's order, the more
concrete of two declarations) and drops the library's own units;
`Check.library` checks the whole library, compiling its units in build
order into `work/check` against the mocks; `Prune.start_merged` and
`Prune.run` shrink the merge again under that check; then step 5, with the
`used` of every unit.

A check (`Check.check`, memoized on a digest of the mock texts):
`Unbound.find` first looks for a name the candidate leaves unbound, used by a
mock (a type, class type or module type, or a module on its path) or
resolved by the unit (`Walk.t.resolved`), that no binding the compiler could
use declares, and such a candidate fails without compiling: most candidates
do. Otherwise `Mockdir.compile` recompiles the changed mocks and their
dependents (old and new); each mock must be matched by its real interface
(`Includemod`), the verdict kept for as long as the mock's compilation
(`Mockdir.compilation`) is the same, failures included: a mock is not
recompiled when the next check leaves it as it was, nor when a call that
failed compiled it before failing; the unit (each unit of a library, in
build order) is compiled against the mocks alone and its fingerprint
compared.

`test/ddmin` checks `Ddmin` (1-minimality, order, removing everything
first); `test/mockdir` checks that after a mock fails to compile, the mocks
it made stale are recompiled by the next call, and that
`Mockdir.compilation` changes exactly when a mock is compiled again;
`test/merge` checks `Mock.merge`; `test/unbound` checks `Unbound`'s
verdicts against the compiler's, one candidate per rule of scope. All run
in `runtest`.

Rules, each from a real failure:

- `Unbound` rejects only what the compiler would: every item of an
  enclosing signature counts, before or after the name; every reading of a
  module name is tried (a local module, a unit, a component of Stdlib); and
  what it does not model (`include`, `open`, functors, `module type of`,
  `with module` constraints, whose module has the components of the one it
  is given, abstract module types, units whose interface is not at hand) may
  bind the name. The target of a module alias is not a use: `-no-alias-deps`
  compiles `module X = Missing`. A false rejection keeps an item that could
  go, and breaks 1-minimality: `OTTERFACE_VERIFY_UNBOUND=1` compiles every
  rejected candidate anyway and stops otterface if one passes; the
  self-tests and `test/otterface/compiler-libs.t` set it. Without it,
  `Check.diagnose` stops using `Unbound` for the run when it rejects the
  starting mocks, which compile;
- only `Ocamlc.Error` means that the compiler refused a candidate. One that
  could not be started, or that a signal killed, raises `Ocamlc.Cannot_run`
  and ends the run: counted as a refusal, it would keep an item that could
  go. An answer of the compiler (`-version`, `-where`) is read from its
  standard output alone: a warning may come before it on the other;
- the check runs with `-nostdlib` plus a directory holding only the real
  `stdlib.cmi` and `camlinternalFormatBasics.cmi` (their mocks with
  `--mock-stdlib`): with the standard library directory on the load path, a
  removed `Stdlib__X` mock is silently replaced by the real one;
- a mock sits where its real unit was: the compiler adds the units of the
  directory of `stdlib.cmi` before opening Stdlib and the others after, so
  that a sibling named `Option` shadows `Stdlib.Option`
  (`Typemod.initial_env`; `Deps` does the same). Units only `-H` provides
  get a mock directory that the unit sees through `-H`;
- every check matches the real interfaces against the recompiled mocks:
  removing `Types.extension_constructor` left `Types.signature_item`
  referring to the *predefined* `extension_constructor`, which compiles;
- pruning enters submodules and functor results only. Functor parameters
  are contravariant and module type definitions invariant: shrinking them
  makes the real interface stop matching;
- a variance or injectivity annotation can only be dropped from an abstract
  type; abstracting adds the real declaration's (from `Types`), since
  `Printer` prints variance only on abstract types;
- compiler commands run with `-nocwd`: the compiler searches the current
  directory first, before any `-I`;
- otterface looks units up and prints them as the commands see them
  (`Check.init_load_path`): without the standard library directory when
  every command has `-nostdlib` (dune's alias modules), or the support
  units below were mocked and their mocks named an `Obj` that nothing
  provides with `--mock-stdlib`; and without opening Stdlib when none is on
  that load path, or building an environment failed;
- the mocks are compiled and read by `Deps` without opening Stdlib only
  when the commands see none (`Check.t.nopervasives`, `Ocamlc.t`), never
  merely because every command has `-nopervasives`: printed text assumes
  Stdlib open, since Printtyp drops `Stdlib.` from a path whose last name
  is unbound (`Out_type.non_shadowed_stdlib`), so `Stdlib.Obj.t` prints
  `Obj.t` either way;
- with `--mock-stdlib`, `Check.close` loads Stdlib alone before any other
  missing unit: a mock writes `Obj.t` for `Stdlib__Obj.t` whenever
  `Stdlib.Obj` can be found, and with no real Stdlib map only Stdlib's mock
  resolves it; a `-nopervasives` unit naming nothing of Stdlib does not
  import it, yet the support units' mocks name `Obj`;
- the unit is checked up to translation (`-stop-after lambda`), and
  `Camlinternal*` units are never seeded: compiling `Lazy.force` needs
  `CamlinternalLazy.force_lazy_block`, which typing alone never asks for;
  `CamlinternalLazy`, `CamlinternalOO` and `CamlinternalMod`, which only
  translation loads, are always among the starting mocks;
- the unit's `.mli` is walked too: a name only the interface uses must
  resolve as before;
- the fingerprint prints every fact without an environment, the unit's
  signature item by item at every depth (submodules, functors, module
  types): printing a whole signature extends the environment, and the
  compiler then rewrites `Mylib__B` as `Mylib.B` whenever this process's
  load path holds a `Mylib`, and `Stdlib__Set` as `Stdlib.Set` (printed
  `Set` unless a module `Set` came before), which differs between the
  reference and a check;
- an import without a CRC (`Walk.aliases`) is a module alias that
  `-no-alias-deps` never loaded: it is not mocked, since nothing in it
  reached the unit, a dune alias module's siblings can mention units its own
  command cannot see, and dune compiles the alias module before them;
- nor is an import whose interface is not on the load path: the compiler
  records the imports of every interface it reads as the unit's, with their
  CRCs, without reading them (`Persistent_env.import_crcs`), so a
  dependency's own imports, or the Stdlib a dependency was compiled
  against, can be imports the unit's command cannot see;
- the fingerprint prints types on one line and reads `Stdlib__X` as `X`
  (`Walk.normalize`): the mock of compiler-libs' `Misc`, which shadows
  `Stdlib` with a submodule, must spell `Stdlib__Digest.t` what the real
  interface spells `Digest.t`;
- `Walk.read` fills the lexer's keyword table first (`Lexer.init`):
  `Path.name` and `Printtyp` write `Stdlib.\#lsl` only once it is filled,
  which parsing a mock does, so the reference was printed `Stdlib.lsl` and
  every check `Stdlib.\#lsl`; the keys of `used` are not escaped, since
  `Mlo` compares them with Parsetree names;
- a mock prints as an alias each node a value's type shares
  (`Source.load ~sharing`, `Sharing`; only otterface asks for it): typing
  an implementation links the types it unifies, so an inferred `.cmi`
  holds `?x:string -> string list -> bool` with one `string` node, and a
  unit naming the list's elements `Import.String.t` names `?x` so too
  against the real interface, `string` against a mock without the alias
  (#19). The walk descends a `.cmi`'s argument types through their
  `Tpoly (t, [])`. Each alias is a pruning feature (`Prune.Sharing`), so
  the `.mlo` keeps only those the unit observes; `Mock.merge` keeps the
  aliases either mock keeps.

`OTTERFACE_DEBUG=1` prints every check's mocks and why it failed (a
candidate rejected on an unbound name: `check rejected:` and the name), and
keeps the scratch directory. A mock's `.cmi` holds no locations, so an
error about a declaration of a mock (an `Includemod` report's "Actual
declaration") does not say where it is: find it in the printed mock.

## Gotchas

- cmdliner long options take two dashes: the option is `--open`; `-open`
  parses as `-o pen`.
- `Compmisc.init_path` is called with `Load_path.no_auto_include`, so lookups
  never silently add `+str` and the like.
- Cram tests list every `.cmi` of `ocamlc -where`; their expected output
  depends on the OCaml minor version. A test must not print the patch
  version: print it as `VERSION`, as `options.t` and `errors.t` do.
- The tests run on Linux, macOS, FreeBSD and Windows (opam-repository's CI
  runs them all; this repository's CI runs Linux, macOS and Windows), and
  on compilers configured otherwise (AFL instrumentation calls
  `CamlinternalLazy.force_gen`, not `force_lazy_block`). So a test:
  - reads the compiler's answers from `test/env.sh` (`$OCAML_WHERE`,
    `$OCAML_VERSION`, `$OCAML_AFL`), never `$(ocamlc -where)`: on Windows,
    a native program ends its lines with CRLF and the Cygwin shell keeps
    the CR in `$(...)`;
  - strips `\r` (`tr -d '\r'`) before a `sed` or `grep` anchored at the end
    of a line of a tool's output, and turns `\` into `/` (`tr '\\' /`) in
    output naming a path the tool or a stub built (`h\bar.ml` on Windows);
  - keeps a command's exit status through a pipe with
    `{ cmd; echo "exit $?"; } 2>&1 | ...`;
  - runs no shell script as a program (Windows cannot): a fake compiler is
    an OCaml program compiled with `ocamlc`;
  - expects no GNU-only output (`ls` errors, `wc -l` and `uniq -c` padding):
    `test/self/mockerface.sh` formats counts itself, and macOS's `sh` is
    bash 3.2, which cannot parse a `case` pattern's unbalanced `)` inside
    `$(...)` (write `(pattern)`).
- Gitignored: `backlog.md` (the maintainer's), `CLAUDE.local.md` (each
  person's own notes) and `local/`.
