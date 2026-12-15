# CLAUDE.md

Guidance for AI coding agents, and the people driving them, working on
otterface. Machine- or person-specific notes go in `CLAUDE.local.md`
(gitignored), never here.

## What this is

Otterface will infer the *outerface* of an OCaml compilation unit (a minimal
`.mlo` signature of what it uses from other modules). Only **mockerface**
exists so far: it turns signatures (`.mlo` / `.mli` / `.cmi`) into mock
modules, either type-check-only (`.mli` + `.cmi`) or, with `--stubs`, failing
stubs (`.ml` + `.cmo`). README.md states the user-facing behaviour and
promises.

## Contributing

AI-assisted contributions are welcome. Whoever opens the pull request
answers for it: understand the change, and run the checks below before
asking for review.

- **Direction belongs to the maintainer.** The roadmap is not in the
  repository; `backlog.md` is gitignored and the maintainer's own. Do not
  create one. Bug fixes, tests and documentation can go straight to a pull
  request; open an issue first for a new feature, a new option, or anything
  that changes a promise stated in README.md.
- **Record the change in `changelog.md`.** Add an entry at the top, most
  recent first, in the existing form: `## YYYY-MM-DD: <title>`, then a short
  paragraph in the past tense saying what changed and why.
- **Checks:** `dune build` with no warnings, `dune runtest`, and
  `dune build @selftest` when `lib/` or `bin/` changed; `dune fmt` before
  committing (see Commands).
- **Licence:** ISC (`LICENSE.md`); contributions are accepted under it. Do
  not copy code from the OCaml compiler's sources: they are LGPL-2.1, and a
  copied file would have to keep that licence. Calling `compiler-libs` is
  fine.
- **Commits:** one topic per commit, with a message that says why. Credit an
  AI assistant with a `Co-Authored-By:` trailer.

## Commands

Run commands from the project root, through `opam exec --` (not
`eval $(opam env)`), so that a local switch in `_opam/` is picked up. The
switch needs OCaml 5.5.2, dune and cmdliner; README.md gives the command to
create a local one. The cram tests' expected output was recorded with OCaml
5.5.2 and names that version, so another compiler version fails them.

```sh
opam exec -- dune build
opam exec -- dune runtest                              # all cram tests
opam exec -- dune runtest test/mockerface/stubs.t     # one cram test
opam exec -- dune promote                              # accept new cram output
opam exec -- dune build @selftest                      # ~15 s, not in runtest
opam exec -- dune exec -- mockerface --help
```

Formatting uses ocamlformat 0.30.0 (`.ocamlformat`), which is not a
dependency. Run `dune fmt` from a switch that has it, e.g.
`opam exec --switch=<that switch> -- dune fmt`.

`@selftest` runs `test/self/run.sh`: mockerface on its own interfaces and on
its dependencies (compiler-libs.common, cmdliner, unix), then type-checks its
own sources against those mocks and links against the stubs.

If `_build` looks inconsistent (a target that dune will not rebuild), run
`opam exec -- dune clean`: dune trusts its own record of `_build`.

## Architecture

The compiler is used in two ways: in-process through `compiler-libs` (parse,
print, build typing environments) and as a subprocess (`ocamlc -c`) to
compile and thereby check every generated file. The subprocess `ocamlc` must
be the version mockerface was built with (`Ocamlc.check_version`).

Pipeline (`bin/mockerface/main.ml`):

1. `Source.load` (lib/sig) turns every input into `(module name, Parsetree
   signature)`. A `.cmi` is printed with `Printer` and parsed back. Externals
   of C functions are demoted to `val` here, for both levels.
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

### Printer (lib/sig/printer.ml)

Turning a `Types.signature` back into source that recompiles is the
fragile part; `Printtyp` alone does not. The rules, each from a real failure:

- each syntactic group is printed in an environment with the groups before
  it, and itself only if it is recursive (OCaml's own scoping);
- a recursive-marked type group that only refers to an outer namesake prints
  as `type nonrec`; one that refers to both itself and an outer namesake has
  no source form and raises `Printer.Unprintable`;
- nested signatures are printed by `Printer` itself, not by `Printtyp`;
- top-level module aliases print their raw target (`Stdlib__Arg`, never the
  `Stdlib.Arg` that `Printtyp` would produce, which is circular inside
  `Stdlib`);
- `unshadow` rewrites aliases of a global unit shadowed by a local module
  (`Misc.Stdlib`) to their unit name (`Stdlib__Format`).

`test/mockerface/stdlib-roundtrip.t` is the gate: every Stdlib `.cmi` must
print, recompile and reprint identically.

### Stubs (lib/mock)

- Types are copied; abstract types defined here get a constant constructor
  `Mock_<name>` and lose `private` (a re-export of a private type keeps it).
- Functions become `fun` with the labels and arity of the expanded type,
  body `assert false`. `module rec M : S = M` is used only for recursive
  modules: it needs `CamlinternalMod` at run time, which depends on `Stdlib`,
  so mocks of Stdlib units could not use it.
- Other values get a dummy from `Dummy.value` (GADT constructors via
  `Ctype.unify` inside `Btype.snapshot`/`backtrack`; mutable dummies are
  annotated with their type so weak variables cannot escape). When no dummy
  exists the value is `assert false` (it type-checks at any type) and a
  warning names it.
- Never use `Obj.magic`: a value of another unit's abstract type cannot be
  built, and that limit is documented, not worked around.

The promise of `--stubs` (always links; starts unless a linked module holds a
value no stub can build; fails at the first call to a stub) is stated in
README.md, `lib/mock/stubs.mli` and the `--stubs` help. Keep them in sync,
along with the counts of values with no dummy that README quotes (from
`stdlib-stubs.t` and `@selftest`).

## Gotchas

- cmdliner long options take two dashes: the option is `--open`; `-open`
  parses as `-o pen`.
- `Compmisc.init_path` is called with `Load_path.no_auto_include`, so lookups
  never silently add `+str` and the like.
- Cram tests list every `.cmi` of `ocamlc -where`; their expected output
  depends on the OCaml version.
- Gitignored: `backlog.md` (the maintainer's), `CLAUDE.local.md` (each
  person's own notes) and `local/`.
