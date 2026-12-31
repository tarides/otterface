# Changelog

Completed work, most recent first.

## 2026-12-31: fixes from the review of the faster checks

`Unbound` read `S with module N = P` as `S`, so a name that only `P` gives
`N` looked unbound. With such an interface given by `--interface`, every
candidate was rejected, and otterface wrote unpruned mocks without an error.
It now takes such a module as unknown. When the search rejects the starting
mocks, which compile, otterface goes on without it and says so with `-v`
(with `OTTERFACE_VERIFY_UNBOUND`, it stops). `test/unbound` gains 15
candidates for rules that could be broken with every test passing.

A compiler that cannot be started, or that a signal kills, now stops the
run (`Ocamlc.Cannot_run`): it counted as refusing the candidate, which kept
items that could go. The compiler's version and `-where` are read from its
standard output alone: a warning on the other, as with an unknown key in
`OCAMLPARAM`, made mockerface refuse the right compiler (since #22) and
otterface look for `stdlib.cmi` in the wrong place. Since #22 a script given
as the compiler needs a `#!` line, which `ocamlc.mli` now says.

## 2026-12-30: pruning reaches its fixpoint a pass sooner (#24)

`Prune.run` repeats passes until one changes nothing, and each pass pruned
the mocks in the order of their list, alphabetical: on `lib/sig/deps.ml` it
took three passes. The second removed what the first could not yet:
`Asttypes`' items named by `Parsetree`, pruned after it; `Parsetree`'s items
named only by definitions the first pass made abstract; the mocks the first
pass emptied. The third only confirmed. A pass now prunes each mock after
the mocks that use it, prunes a mock's items again whenever its features
changed, and removes a mock as soon as no item is left. `deps.ml` and every
unit of `@selftest` reach the fixpoint in two passes instead of three, with
the same `.mlo`, as in every cram test. On `deps.ml`, 2192 checks instead of
2324, 9.4 s instead of 10.2 s; on the three-unit library of `@selftest`,
6572 checks instead of 7201, 48 s instead of 49 s. Since rejected checks
cost almost nothing (#21), the confirming pass was already cheap; each of
the three changes alone saved less, or added checks. With this and #21,
`@selftest` takes four minutes and `@selftest-full` 62 (77 before), every
rejected candidate compiled anyway (`OTTERFACE_VERIFY_UNBOUND`); the
documented durations say so.

## 2026-12-30: candidates that leave a name unbound are rejected before compiling (#21)

Most of otterface's checks started the compiler on a candidate that could
not compile: on `lib/sig/deps.ml`, 2201 of 2324 checks failed, 2191 of them
on a name the candidate no longer declared, such as a type of a mock that
another mock or the unit still named. A check now first looks for such a
name (new module `Unbound`), among the names the mocks use and those the
unit resolves into other units (`Walk.t.resolved`, new), and rejects the
candidate without starting the compiler. It rejects only what the compiler
would: every reading of a name is tried, and whatever it does not model
(an `include`, a functor, an abstract module type...) may bind it.
`OTTERFACE_VERIFY_UNBOUND=1` compiles the rejected candidates anyway and
stops otterface if one passes; the self-tests and `compiler-libs.t` set
it, and `test/unbound` checks each rule against the compiler. On
`deps.ml`, 2191 of the 2324 checks are rejected (every check that failed on
an unbound name), the compiler runs 634 times instead of 5770, and
otterface takes 9.9 s instead of 52.8 s, with the same `.mlo`. The search
itself takes 0.6 s of it. Following the unit's own module aliases
(`module SSet = Misc.Stdlib.String.Set`) matters: without it, 105 of the
unit's failures were not found. The units of `@selftest` take 53 s instead
of 278 s, with the same `.mlo` (without `OTTERFACE_VERIFY_UNBOUND`, which
`@selftest` sets). `-v` reports how many checks were rejected.

## 2026-12-30: the compiler starts without a shell (#22)

Both tools started every compilation with `Sys.command`, that is through
`/bin/sh` (`cmd.exe` on Windows), and read the compiler's output from a
temporary file created and removed each time. otterface compiles thousands
of times per unit, 5770 times on `lib/sig/deps.ml`, so the shell's start
cost about 1 ms each time. `Ocamlc` now starts the compiler with
`Unix.create_process` and reads its output from a pipe, and
`Ocamlc.check_version` does the same; a compiler that cannot be started
still gives an error that names it. otterface on `deps.ml` took 52.8 s
instead of 59.0 s (medians of three runs), with the same `.mlo`. Tests now
pass paths holding a space to the compiler, through both tools.

## 2026-12-29: the self-tests' durations as measured

The documented durations of the self-tests were stale. `@selftest` took
244 s on `main` before this work and 278 s after it, against the three
minutes given; `@selftest-full` took 77 minutes after it, against 50.
`CONTRIBUTING.md`, `CLAUDE.md`, `test/self/dune`, `test/self/otterface.sh`
and the workflow's comment now say about five and about 80 minutes.

## 2026-12-29: errors name the dependency and say how to get past it

When the unpruned mocks failed, otterface printed its diagnosis followed by
"please report it", and a `.cmi` it could not print gave `Printer`'s reason
without naming the unit. Each error now names the dependency: a `.cmi` that
cannot be printed (`cannot print the interface of Hr (hr.cmi): ...`), a mock
that does not stand in for its real interface, or the units that the names
resolving differently come from, marked when their interface was given with
`--interface`; and it says how to write that interface by hand. A failure
due to an interface given with `--interface` names that file and is no
longer reported as a bug of otterface.

## 2026-12-29: `--interface UNIT=FILE`, a dependency's interface written by hand

When otterface cannot print a dependency's interface (`Printer.Unprintable`,
a name no source can spell) or its mock does not behave like the real one,
nothing could be done. `--interface UNIT=FILE` now gives a `.mli` written
by hand, under any file name (`dep-by-hand.mli`), that stands in for the
one printed from UNIT's `.cmi`: it is checked like any mock (the real
interface must match it, the unit must resolve every name as before) and
shrunk like one, and in the `.mlo` its signature starts with
`[@@@otterface.supplied]`, which `--source-names` and a library's merge
keep, as the merge keeps an `include` or an `open` of the file. A file
that is not a `.mli`, two files for one unit, a unit no unit depends on,
and `Stdlib` or `CamlinternalFormatBasics` without `--mock-stdlib` (not
mocked then) are refused.

## 2026-12-29: a mock whose real interface did not match it fails every check that keeps it

A check matched each real interface only against the mocks it had just
recompiled. A mock is not recompiled when the next check leaves its text as
it was, so a mock whose match had failed passed the next check that kept
it: a pruning candidate could pass wrongly, and an interface written by
hand that the real one does not match got past the match. The same held
for a mock compiled in a call that then failed on another mock, which the
next call does not report as recompiled. The verdict is now kept per
compilation of the mock (`Mockdir.compilation`, new), failures included,
and every mock of a check is matched unless its verdict still holds.

## 2026-12-29: type sharing in an inferred signature is printed as an alias (#19)

otterface stopped on a unit whose dependency has an inferred signature in
which typing made two places of a value's type one node (`List.mem x xs`
makes `?x` and the list's elements one `string`): a unit naming one of them
through an abbreviation names the other so too against the real interface,
but not against a mock printed as text, so the very first check compared
`String.t` with `string`. Mocks now print such a node as an alias,
`val f : ?x:(string as 'a) -> 'a list -> bool` (new module `Sharing`, used
by otterface only), and dropping an alias is a pruning operation, so the
`.mlo` keeps only the aliases the unit observes; `Mock.merge` keeps those
either mock keeps.

## 2026-12-29: a printed path never goes through a main module the interface does not import (#17)

Both tools printed a wrapped library's `.cmi` with paths through its main
module (`Lib__S.call` as `Lib.S.call`), which Printtyp rewrites whenever
`Lib.S` is an alias of `Lib__S` on the load path: inside `Lib`, a path to
the unit being defined; inside a sibling, a dependency its real interface
does not have, and a cycle when `Lib` depends on that sibling (cohttp-lwt's
`Cohttp_lwt`, whose main module applies `Client.Make`). A `.cmi` is now
printed with the unit's own name, and every `Foo` such that it imports some
`Foo__bar` but not `Foo`, hidden by an empty local module.

## 2026-12-29: a value no source can name is dropped from its mock (#16)

Both tools refused a `.cmi` holding a value no source can name, and so
otterface stopped on every unit using a module that derives yojson without
an `.mli`: ppx_deriving_yojson binds its functions again under a variable
named `_`, which the inferred signature keeps as `val _`. Such a value is
now dropped before printing (a value is kept when, printed alone, it parses
back), since no unit can use it and the real interface still satisfies the
mock. Other items no source can name are still refused; `binary_ast` makes
such a type name for the test.

## 2026-12-29: an alias leading to another alias module is followed (#15)

otterface stopped on a dependency naming a type through an alias that
leads to another alias module (`Lib.Template.Row_type.t`, with dune's
nested alias modules; `Y.Basic.t`, with a main module written by hand and
compiled with `-open Y__`): `Deps.module_map` built each unit's alias map
in an empty environment, so the chain stopped at the first alias module and
the unit at its end was never mocked. Each unit's map is now built with the
maps of the units its aliases start from, a cycle cut where it closes.

## 2026-12-29: the check memo no longer holds the mocks' text (#18)

`Check.check` memoized each check's verdict on the text of all the mocks,
concatenated, and a library kept every unit's memo until its merge was
pruned: on the ocaml.org server (18 units, up to 336 mocks each) otterface
reached 6.6 GB by the seventh unit and a second run was killed for lack of
memory. The memo is now keyed by a digest of that text.

## 2026-12-25: 0.1.3, tests pass on AFL-instrumented compilers

0.1.3 replaced 0.1.2 before 0.1.2 reached opam: opam-repository's CI
failed 0.1.2's tests on an AFL-instrumented compiler (entry below). The
tools are the same as in 0.1.2.

## 2026-12-25: support.t passes on an AFL-instrumented compiler

opam-repository's CI failed 0.1.2's tests on its AFL-instrumented 5.5
compiler. `support.t` printed a `.mlo` without its `CamlinternalLazy`
module by dropping the line that starts it, and with AFL that module names
`force_gen : only_val:bool -> 'a lazy_t -> 'a`, which no longer fits on one
line: its `sig ... end` line was left in the output. The test now drops the
module whole, whatever its line breaks.

## 2026-12-25: 0.1.2, the fixes for issues #2 to #14

0.1.2 released the fixes made since 0.1.1, each described in an entry
below. Interfaces that printed as text that does not parse or reads back as
another type (`t/2`, an alias in an arrow's result) now print as source
that recompiles (#3, #6). otterface no longer stops on units using keyword
operators (#2), on submodules named like Stdlib modules (#4), on signatures
copying a C external of a dependency (#5), on dependencies named like a
Stdlib module (#11), on imports copied from a dependency's interface (#13),
or under `--mock-stdlib` on units compiled with `-nostdlib` or
`-nopervasives` (#10, #12, #14). Every mock is compiled without locations,
so a directory of mocks links with mocks written again under another path.
doc/otterface.md shows how to take a library's commands from dune's trace
(#7) and where to find a unit's own C functions (#8); for the trace recipe
and its test, the package now requires dune 3.22. The command-line options
did not change.

## 2026-12-25: Compile every mock without locations

Only the hooks' runtime was compiled with `-no-keep-locs`. Every other
`.cmi` kept its source locations, so its digest depended on how its path was
spelled. A directory made with `-I d1` records the digests of the `d1` mocks
it mentions, and after `d1` was written again as `./d1` it no longer linked
with it ("inconsistent assumptions over interface Baz"). `Ocamlc.compile`,
through which both tools compile every file, now passes `-no-keep-locs`
itself, and its `?flags` parameter, used only for that, is gone.
`hooks-runtime.t` checks that every `.cmi` of a directory is the same when
written under another path, and that the result links with a directory made
against the first. The flag changes only the `.cmi`. `OTTERFACE_DEBUG` and
compiler errors no longer give the location of a declaration read from a
mock's `.cmi`, but `OTTERFACE_DEBUG` prints every mock anyway.

## 2026-12-25: Test the message for a .cmi printed as unparseable text

The error raised when a `.cmi` prints as text that does not parse had no
test, since no input was known to trigger it. A ppx or `-pp` hands the
compiler an AST whose names need not be identifiers, and the compiler checks
none of them: a value named `a b` compiles, then prints as `val ( a b ) :
int`. `errors.t` now builds such a `.cmi` with a new helper,
`test/binary_ast`, which writes an interface as a binary AST. The message
named mockerface although otterface reaches it too, and blamed mockerface
alone; it no longer names a tool and says that a name with no source form
is the likely cause.

## 2026-12-24: -nopervasives units naming nothing of Stdlib under --mock-stdlib (#14)

With `--mock-stdlib`, otterface stopped with "cannot find the interface of
Obj" on a unit compiled with `-nopervasives` that names nothing of Stdlib,
whether the standard library was visible or reached through `-H` (the case
reported, whose cause is not `-H`). The mocks of the compiler's support
units name `Obj` for `Stdlib__Obj`, as the compiler's printer writes it
whenever `Stdlib.Obj` can be found, and with Stdlib mocked only Stdlib's
mock resolves it; such a unit does not import Stdlib, so otterface looked
for a unit `Obj`. A missing Stdlib is now mocked before any other missing
unit.

## 2026-12-24: Imports copied from a dependency's interface (#13)

otterface stopped with "cannot find the interface of Other" on a unit whose
dependency's interface names a unit `Other` that the unit's own command
cannot see, and with "cannot find the interface of
CamlinternalFormatBasics" on a `-nopervasives -nostdlib` unit whose
dependency was compiled against Stdlib, under `--mock-stdlib`. The compiler
records the imports of every interface it reads as the unit's, with their
CRCs, without reading them, and otterface mocked every import with a CRC.
An import whose interface is not on the load path is no longer mocked: the
compiler never read it, so nothing in it reached the unit.

## 2026-12-24: -nopervasives units with dependencies under --mock-stdlib (#12)

With `--mock-stdlib`, otterface stopped with "cannot find the interface of
Stdlib" on a unit compiled with `-nopervasives -nostdlib` that imports
another unit compiled the same way: whether a mock opened Stdlib depended
only on its unit's name, so the mock of the dependency needed a Stdlib that
the command cannot see. When no Stdlib is on the commands' load path, the
mocks are now read for their dependencies and compiled without opening it.
Neither this rule nor the one added for #10 keys on `-nopervasives` alone:
printed text assumes Stdlib open, since the compiler's printer drops
`Stdlib.` from a path whose last name is unbound.

## 2026-12-24: Units compiled with -nostdlib under --mock-stdlib (#10)

With `--mock-stdlib`, otterface stopped on any unit compiled with
`-nostdlib`, such as the alias module dune compiles for every library, with
"cannot find the interface of Obj". It looked units up on a load path that
always held the standard library directory, so it mocked the compiler's
support units (`CamlinternalOO`, `CamlinternalMod`) for a unit that cannot
see them, and their mocks name `Obj`. It now leaves that directory out when
every command has `-nostdlib`, and no longer opens Stdlib to read and check
interfaces when none is left on that load path: without the directory, a
`-nopervasives -nostdlib` unit with a dependency would otherwise have failed
with "Unbound module Stdlib", even without `--mock-stdlib`.

## 2026-12-24: A dependency named like a Stdlib module (#11)

otterface stopped on any unit importing a unit named like a Stdlib module
that refers to its namesake, such as the either library's `Either`
(`type ('a, 'b) t = ('a, 'b) Stdlib.Either.t`): `Stdlib__Either` was never
mocked, and the mock of `Either` failed to compile. `Deps` bound every
source again after opening Stdlib, the source analysed included, so inside
`either.mli` the name `Either` resolved to the source itself and was dropped
as a reference to itself. A source is no longer bound under its own name,
since a unit does not see itself.

## 2026-12-24: Stubs and hooks rename hidden items too (#3)

Stubs and hooks renamed a hidden item only inside one run of types they
printed together, so what they printed themselves still said `M/2`: a
module alias to the hidden module (`module A = M`) or a re-export through
it (`type u = M.t = A`) failed to compile, an annotated dummy
(`(y : M/2.r)`) crashed mockerface with a syntax error, and a function
whose type named a hidden item got no hook. They now insert the renaming
aliases as items (`module M_0 = M`, `type t_0 = t`) before walking each
signature, so that everything after names the new item. A dummy may now
name its constructor through a type that re-exports it (`A` for
`type u = M.t = A | B`), which the check added for #3 had refused. Two
hidden types have no source form and are now refused with an error naming
them, instead of a mock that `ocamlc` rejected: one with a constraint,
whose destructive substitution the compiler refuses, and one re-exported
with its definition after the declaration that hides it. A hidden item is
looked up only when a later path starts with its name, since looking a
module up can load an unrelated `.cmi` from the load path.

## 2026-12-23: A library's commands from dune's trace (#7)

doc/otterface.md now shows how to take the commands of a library from
dune's trace (dune 3.22 and later): a build from clean with the cache
disabled, since the trace holds only the processes the build ran, then the
`ocamlc -c -impl` commands writing into the library's object directory,
run from `_build/default`. `dune-trace.t` runs the recipe on a small
library, so the package now requires dune 3.22 (`lang dune 3.22`).

## 2026-12-23: Hidden items print as substitutions (#3)

When a declaration hides an item that a later one still refers to (re's
`type s := t` then `type t`, ppx_deriving's `type nonrec exn = exn` before
an `include`), the printed interface kept Printtyp's `t/2`, which does not
parse: mockerface stopped, and otterface stopped on every unit importing
such an interface (11 of re's 29 units). Modules (`M/2.t`), module types
and class types had the same failure. The hidden item is now renamed just
before the declaration that hides it, with a destructive substitution
(`type t_0 := t`, `module M_0 := M`, `module type T_0 := T`) that leaves no
trace in the compiled mock, or an alias in the text of stubs and hooks. A
recursive type referring to both itself and its hidden namesake, refused
until now, prints the same way. A class, a class type or a `#c` cannot be
renamed and is still refused, with an error naming it. A dummy of stubs
whose constructor or field is no longer reachable by its name (`M.A` after
another `module M`) is no longer built: the value fails instead.

## 2026-12-23: The `.mlo` and a unit's own C functions (#8)

doc/otterface.md now says that a unit's own `external` declarations are not
part of its outerface, which only says what it uses from other modules, and
that `ocamlobjinfo` lists the C functions a unit declares. With the
externals of dependencies kept in the `.mlo`, the two together answer which
C functions a library can call, as a security advisory against a C
function asks.

## 2026-12-23: otterface keeps the C externals of dependencies (#5)

A unit whose signature copies a C external of a dependency (`include A`,
`module type S = module type of A`, `include Bytes`) made otterface stop:
its mocks demoted every C external to a `val`, as mockerface's do so that
they link without the C function, and the copy in the unit's signature
changed with it. Otterface's checks stop after translation and never link,
so its mocks, and the `.mlo`, now keep the externals; mockerface still
demotes them when it mocks the `.mlo`. The `.mlo` thereby shows the C
functions a unit can reach through its dependencies' interfaces.

## 2026-12-23: Nested signatures print item by item in the facts (#4)

A submodule named like a Stdlib module, before an item naming that
module's type (`module Set = struct module Set = Set.Make (Int) include Set
end`, as in re's `Pmark`), made otterface stop. The facts printed a nested
signature whole, and Printtyp, once the environment held its first item,
rewrote `Stdlib__Set` as `Stdlib.Set` whenever the process could load
`stdlib.cmi`: in the checks, not in the reference. Submodules, functors and
module types are now printed down to their items, each without an
environment, as the top level already was.

## 2026-12-23: Aliases in an arrow's result keep their parentheses (#6)

The compiler's `Pprintast` prints `'a -> (< m : 'b > as 'b)` without its
parentheses, as a type that reads back as `('a -> < m : 'b >) as 'b`:
mockerface wrote a mock of another type without a word, and otterface
stopped on any unit using such a value (batteries' `BatEnum.to_object`).
The mocks, the `.mlo` and the type annotations of stubs now put such an
alias in a tuple of one component, which Pprintast prints in parentheses.

## 2026-12-23: Keyword names print the same in every fact (#2)

A unit using `lsl`, `land`, `mod` or another keyword operator made
otterface stop when it was compiled alone or first in a library: the
compiler escapes a keyword in a path (`Stdlib.\#lsl`) only once the lexer's
keyword table is filled, which the first mock read back did, so the
reference facts said `Stdlib.lsl` and every check `Stdlib.\#lsl`.
`Walk.read` now fills the table first. The keys of the constructors and
fields used stay unescaped, since the `.mlo` marks them by their Parsetree
names: a dependency's `type \#match = A` keeps `A` marked as used.

## 2026-12-19: 0.1.1, portable to macOS, FreeBSD, Windows and AFL compilers

opam-repository's CI failed 0.1.0's tests on four kinds of machine. On
Windows, otterface could not find the compiler: it split `PATH` on `:` and
looked for `ocamlc`, not `ocamlc.exe`. It now splits on `;` and tries the
`.exe` name. The tests failed there too: a native compiler's answers end in
CRLF, which the Cygwin shell keeps in `$(...)`, so the tests read them from
`test/env.sh` (dune 3.21's `setup_scripts`); paths print with `\`; a fake
compiler written as a shell script does not run. The dune recipe of
`doc/mockerface.md` runs `-I $(dirname ...)` through `system`, which dune
runs with `cmd.exe` on Windows: its test is disabled there, and the
document says so. On macOS and FreeBSD the tests expected GNU output (`ls`
errors, `wc` and `uniq -c` padding), and macOS's bash 3.2 could not parse
the self-test script. On a compiler built for AFL instrumentation,
`Lazy.force` translates to `CamlinternalLazy.force_gen`, so the outerface
names that function: the tests now expect the one the compiler calls. CI
now runs on macOS and Windows too. The opam-2.4 job's segfault was opam's
own, before otterface's build started.

## 2026-12-18: Ready for opam

Preparing the 0.1.0 release for opam-repository. The package now requires
OCaml `>= 5.5.0 & < 5.6`: the tools read the typed tree and print
signatures with compiler-libs, which change between minor versions, and
5.6.0~alpha1 is already in opam-repository. The opam file gained a
description and `x-maintenance-intent` (dune 3.18), and the package
installs `doc/index.mld` so that ocaml.org shows a page instead of "No
Docs". Two cram tests no longer print the patch version the tools were
built with, which failed them under any other OCaml 5.5.x; CI now also runs
on 5.5.0, the lower bound (checked locally with cmdliner 2.0.0, its lower
bound). CONTRIBUTING.md says how to release.

## 2026-12-18: --version

Neither tool said which release it was, so a bug report could not either.
Both now take `--version`, which prints `Otterface_sig.Version.v` (0.1.0).
The version is written in the source and bumped at each release: the
archive opam fetches is not run through `dune subst`.

## 2026-12-18: One mock unit tried, not merged

The design planned an option compiling every mock as a member of one unit,
`Otterface_mocks`, opened by each check, in place of recompiling each
changed mock and its dependents. It was built as `otterface
--one-mock-unit`, with a cram test, and kept on the branch `one-mock-unit`
(do not delete). The mocks of the standard library, those only `-H`
provides and those they mention had to stay units of their own (the
compiler finds `Stdlib__X` and `Camlinternal*` by unit name). A wrapped
library's mocks form a cycle in one signature (`Mylib__Other` names
`Mylib.Helper.t` while `Mylib` aliases `Mylib__Other`), broken by writing a
path through a sibling's alias by its target (`Mylib__Helper.t`). It gave
the same outerfaces after as many checks, but on `@selftest` took 161.6 s
instead of 166.7 s for a library of four units of `lib/sig` (4871 checks),
and 8.9 s instead of 8.8 s for the library over `Path` and `Ident` (354
checks), one run each. A check also compiles the unit, and most checks
change one mock with few dependents: the gain did not pay for the code. One
fix made along the way stays: a mock that fails to compile during a check is
now reported with the compiler's message, not its exit status alone.

## 2026-12-17: Hooks of functors

`--hooks` stubbed functors, so no test could configure `Bar.Make(X).add`.
Each application runs a functor's body again, so a hook made there is not
the one a test reaches. The hooks of a functor `Make` now live outside it,
in `Make_`, shared by every application. A behaviour is a first-class
functor over `Make`'s parameters, so it can use their functions and make
values of the result's types through `Make_types(X).mock_*`. `Make_types` is
an applicative functor holding the result's types, so that `Make_types(X).t`
is one type everywhere. A call records `seq`, `instance` (the application's
number) and the arguments; an argument whose type depends on the functor is
existential. A value of the result is read from its hook at each
application. A functor whose result applies its own submodule to a functor
(compiler-libs' `Identifiable.Make`), and a functor inside a functor's
result, are still stubbed, with a warning. The body binds its wrappers
before any item of the result can hide a parameter (`CamlinternalMenhirLib`
names one `T`), since a parameter cannot be aliased. Stdlib's,
compiler-libs', unix's and cmdliner's functors now get hooks, which compile.
A review found ten problems, each fixed: a submodule of a result holding
only an exception was aliased to the types' functor, which lacks it, and no
longer matched the interface; recursive modules, said to be named in a
warning, never were, and now are; a parameter's module type, printed in
every hook, is now declared once, so a result's `module Map` no longer costs
a `Map.OrderedType` functor its hooks; a closed object type now gets
`returns`; the promise of `--hooks` now says the same in all three places;
and the functor code now shares its item handling and `no_hook` with the
unit's.

## 2026-12-17: Hooks: mocks a test configures (`--hooks`)

`mockerface --hooks` writes, for each unit `Bar`, a companion
`Mockerface_hooks__Bar` and `bar.ml`. The companion owns Bar's types (an
abstract type gets `Mock_t of int [@@unboxed]` and `mock_t`, so that a test
can make distinct values) and holds a hook per function: `set`, `returns`,
`raises`, `calls` and `reset`, with call records numbered by a global `seq`,
existential for a polymorphic function. A value's hook holds
`value : ty option ref`, which a fixture linked before Bar may set. The
functions and the stubs live in the companion and Bar re-exports them; Bar's
submodules are the companion's unless their values must be set, so that
`F(X).t` stays one type. Operators, polymorphic values, functors and a few
shadowing cases get no hook: they are stubbed as with `--stubs` and named in
a warning. `mockerface_runtime.ml`, compiled with `-no-keep-locs`, is
written once: a run that finds one in an `-I` directory checks its digest
and uses it, so that directories link into one program. The names replace
the design's "level 3" and "double", which told a user nothing. Tests cover
the hooks, the shared runtime, the dune recipe (dune run inside the test),
every Stdlib interface and, in the self-test, compiler-libs.common, unix and
cmdliner. A Fable review found eleven problems, each fixed with a test, and
the design document now matches the implementation.

## 2026-12-17: Stubs of functions with a polymorphic parameter type-check

A function such as `val apply : ('a. 'a -> 'a) -> int -> int` got the stub
`let apply _ _ = assert false`, which does not match its declaration: a
polymorphic parameter type-checks only against the declared type.
`--stubs` now annotates such a stub with its type
(`Dummy.polymorphic_parameter`), as it already did for dummies holding
mutable state. Found while writing hooks, which stub such functions too.

## 2026-12-17: Design: directories of mocks share one runtime

Level 3 was designed with a `mockerface_runtime.ml` in every output
directory, so two directories could not be linked into one program. The
design now writes the runtime only when no `mockerface_runtime.cmi` is
already on the load path the mocks are compiled with: a run given `-I` on
a directory that has one compiles its mocks against it. Directories then
link together and `seq` stays global, with no library to install. The
runtime is compiled with `-no-keep-locs`, so its digest depends only on the
mockerface version (with locations, `e1/` and `./e1/` give different
digests), and a found runtime with another digest is refused before
anything is written. Two directories that mock the same unit still clash.
A Fable review checked the design by linking hand-written stand-ins with
ocamlc and dune. Not implemented yet.

## 2026-12-17: Source names in the .mlo (--source-names)

The `.mlo` names modules by compilation unit (`Stdlib__List`,
`Mylib__Helper`) so that mockerface's mocks shadow the real interfaces.
For reading, `otterface --source-names` names them as sources do instead
(`Names.sources`, after marking). A unit that a top-level module alias of
another names is printed in place of that alias, so `Mylib__Helper` reads
`Mylib.Helper` and, with `--mock-stdlib`, `List` sits inside `Stdlib`. A
Stdlib unit takes its name in the real Stdlib (`Check.stdlib_aliases`)
unless another module has it (an `-H` `Option` keeps `Stdlib__Option`).
Paths are rewritten with their scope, so each keeps its meaning: a name
bound in the unit's own signature is left alone, and a path that the new
place would capture is written `Stdlib.X`. When it cannot be, the unit
keeps its unit name. Top-level modules are sorted so that each mentions
only earlier ones. The help and `doc/otterface.md` say that mockerface's
mocks of such a `.mlo` do not stand in for the real interfaces. The
default output is unchanged. `test/otterface/source-names.t` covers each
rule.

## 2026-12-16: runtest is the gate; the self-tests run in CI

`@selftest` and `@selftest-full` were required checks, a gate of minutes to
most of an hour on every change. What they caught that small tests can
moved into `runtest`, which is now the only gate (21 s from clean, against
15 s before):

- `test/self/mockerface.sh`, the former steps 1-4b, extended to otterface's
  own sources: mockerface on both tools' interfaces and on compiler-libs,
  unix and cmdliner; both tools type-check against the mocks, link against
  the stubs, and start against the real compiler-libs. Its output is pinned
  (`mockerface.expected`), so the values with no dummy (70 in 12 modules)
  are now checked, not just printed; the mocks of compiler-libs and unix
  must print again identically. It takes library paths from dune instead
  of assuming opam's layout, and derives the alias modules from the
  sources.
- `test/faithful`: every mock of Stdlib, compiler-libs and unix is
  equivalent to its real interface (`Includemod` both ways, externals of C
  functions demoted). No difference was found.
- `test/otterface/compiler-libs.t`: otterface on a unit over `Path` and
  `Ident` with dune's exact command; it pins the start line, which shows
  F3 (a failing seeded mock taken whole, alone): with that disabled in
  `Prune.start`, the test fails.
- `library.t`: the alias module with dune's flags from its `.ml-gen`,
  commands out of build order with an `.mli` naming a sibling's type, and a
  compiled sibling left out of the commands.

The self-tests (`test/self/otterface.sh`) now run dune's exact commands.
`@selftest` (about 3 min) is step 6 quick plus a two-unit library over
`Path` and `Ident` whose mocks of Path's recursive group are merged; step 5
quick, which ran the same three units, was dropped. `@selftest-full`
(49 min measured: 26 for the units alone, 23 for the libraries) keeps every
unit and library. A GitHub Actions workflow runs both on pushes and pull
requests without being a required check, beside one for the build and
`runtest`; CLAUDE.md and CONTRIBUTING.md no longer require the self-tests.

## 2026-12-16: Strict soundness checks

The check that an outerface is sound, as the manual and README gave it and
as step 5 of the self-test and the otterface cram tests ran it, compiled
the unit with the standard library directory on the load path: a
`Stdlib__X` missing from the mocks was found there, and the check passed
(removing `Stdlib__List` from an outerface still compiled). The check now
runs with `-nostdlib` and a directory holding only `stdlib.cmi` and
`camlinternalFormatBasics.cmi`, as otterface's own checks do; every test
still passes.

## 2026-12-16: Library outerfaces

`otterface -- CMD1 -- CMD2 ...` infers the outerface of a library from the
commands of all its units, alias module included: what the library needs
from other libraries, its own units left out. Each unit's outerface is
inferred as before; `Mock.merge` merges them item by item in the real
interface's order, keeping the more concrete of two declarations; the merge
is then shrunk again under a check that compiles every unit in build order
against the mocks (`Check.library`), so a library's `.mlo` keeps the
promises of a unit's: sound, faithful, 1-minimal. `test/merge` and
`library.t` test it; `@selftest` runs it on three units of `lib/sig`,
`@selftest-full` on each library of `lib/`, which takes them to about five
minutes and about 45 minutes.

Two faults kept otterface from inferring a dune alias module (tested in
`library.t`): the fingerprint printed the unit's signature in an
environment that grew item by item, so the compiler rewrote `Mylib__B` as
`Mylib.B` depending on this process's load path, and the alias module never
matched its reference; and the units an alias module only aliases (imports
without a CRC) were mocked, needing their interfaces, which dune has not
compiled yet, and the units these mention, which the alias module's command
cannot see. The signature is now printed item by item, and such units are
no longer mocked. An outerface with nothing in it is now an empty file, as
an empty `.mli` would be, rather than a blank line.

## 2026-12-15: Cram tests out of GitHub's language statistics

GitHub's linguist counted the cram tests (`*.t`) as Raku and reported
about a fifth of the repository in that language. `.gitattributes` now
marks `*.t` as not detectable, so the statistics show the OCaml code.

## 2026-12-15: README split into manuals

README.md is now a front page (what the tools are, install, a quick
start). Each tool's manual moved to `doc/otterface.md` and
`doc/mockerface.md`, building and testing to CONTRIBUTING.md; CLAUDE.md
points to them, including for the `--stubs` promise it keeps in sync.

## 2026-12-15: otterface MVP

`otterface -- COMPILE-COMMAND` infers a unit's outerface: it mocks every
interface the unit imports (seeded with what the unit names; the units only
the mocks mention, outlined), shrinks the mocks by HDD* while the unit
compiles against them alone with an unchanged `.cmt` fingerprint and each
real interface still matches its mock, and prints the `.mlo` under unit
names with `[@otterface.unused]` markers. `--mock-stdlib` mocks Stdlib too.
Shared groundwork went into `lib/sig` (`Mockdir`, `Deps.graph`,
`Deps.externals`). `@selftest` runs otterface on three of its own units,
`@selftest-full` on all 16 (about half an hour).

Faults found on real units, each fixed with a test:

- a removed `Stdlib__X` mock fell back to the real interface: checks now run
  with `-nostdlib`;
- a removed declaration let `Types.signature_item` refer to the predefined
  `extension_constructor`: each real interface is now matched against its
  mock on every check;
- seeding broke `Hashtbl.Make(T)` inside `Ident`: a failing mock is now
  taken whole, alone;
- after a mock failed to compile, the mocks after it kept `.cmi` files
  compiled against an older version of what was recompiled before it;
- the `.mlo` of a unit using `lazy` type-checked but did not compile, as
  translation needs `CamlinternalLazy.force_lazy_block`: checks now go up to
  translation;
- a unit using compiler-libs' `Misc`, which shadows `Stdlib` with a
  submodule, failed even against unpruned mocks: the mock spells
  `Stdlib__Digest.t` what the real interface spells `Digest.t`;
- mockerface compiled mocks with the current directory first on the load
  path, so a real `.cmi` there shadowed a mock: it now uses `-nocwd`.

Faults found by review, each fixed with a test:

- `Deps` let the initial `open Stdlib` shadow a unit named like a Stdlib
  module (a sibling `Option`); the compiler does the opposite. This also
  affected mockerface's compilation order;
- the mocks of `Stdlib` (with `--mock-stdlib`) and of units only `-H`
  provides sat with the others, so they shadowed what the real ones do not:
  each now sits in a directory of its own;
- a name only the unit's `.mli` used was unchecked: its `.cmti` is walked
  too;
- binding operators (`let*`) and rebound exceptions were not fingerprinted,
  so pruning could make them resolve elsewhere; nor were `with module`
  constraints, class paths and `#t` or `M.(...)` patterns;
- `CamlinternalLazy`, `CamlinternalOO` and `CamlinternalMod`, which only
  translation loads, were never mocked: a lazy pattern, an object or a
  recursive module made otterface fail;
- the reference build added `-nocwd`, so a command that compiles as given,
  with a `.cmi` in the current directory, was refused;
- constructors and fields were marked unused by type name only, so a
  namesake type's uses hid them;
- `-args` files were not read, dump flags (`-dsource`, ...) were kept;
- an interrupt left the work directory behind;
- the final error hid why the unpruned mocks failed.

Each check no longer reads the real Stdlib map, computes the dependency
graph twice, or reprints unchanged mocks.

The design document's corrections (mock layout, unit names, functor
parameters and module types left whole, Stdlib isolation, matching on every
check, checking up to translation) await review there as suggestions.

## 2026-12-15: Ready for publication as tarides/otterface

ISC licence, copyright Tarides; opam metadata pointing to
github.com/tarides/otterface; CLAUDE.md rewritten for any contributor
(contributing rules, setup that assumes no particular machine) with a
Contributing section in README.md; the backlog kept out of the repository.

## 2026-12-15: Design of mockerface level 3 (mocks a test configures)

Explored the opam package `mock` and rejected it as a runtime (no computed
results, no polymorphic functions); designed companion modules owning the
unit's types, per-function handles, existential calls for polymorphic
functions, and a global call sequence. A hand-written prototype compiled and
ran on OCaml 5.5.2. Not implemented yet.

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

Design reviewed and amended against the literature (Shao & Appel,
*Smartest Recompilation*), local opam switch, git repository.
