Under dune, two directories of hooks are two (wrapped false) libraries, the
second depending on the first. The first is compiled with -no-keep-locs, so
that its runtime has the digest mockerface expects; the rule that makes the
second passes -I on the directory of the first's compiled runtime.

  $ mkdir src d1 d2 test
  $ cat > dune-project <<'EOF'
  > (lang dune 3.17)
  > EOF
  $ cat > src/baz.mli <<'EOF'
  > type handle
  > val open_ : string -> handle
  > EOF
  $ cat > src/bar.mli <<'EOF'
  > val use : Baz.handle -> int
  > EOF
  $ cat > d1/dune <<'EOF'
  > (library
  >  (name d1)
  >  (wrapped false)
  >  (flags (:standard -no-keep-locs)))
  > (rule
  >  (targets baz.ml baz.mli mockerface_hooks__Baz.ml mockerface_runtime.ml)
  >  (deps ../src/baz.mli)
  >  (action (run mockerface --hooks %{deps} -o .)))
  > EOF
  $ cat > d2/dune <<'EOF'
  > (library
  >  (name d2)
  >  (wrapped false)
  >  (libraries d1))
  > (rule
  >  (targets bar.ml bar.mli mockerface_hooks__Bar.ml)
  >  (deps ../src/bar.mli %{cmi:../d1/mockerface_runtime} %{cmi:../d1/baz})
  >  (action
  >   (system
  >    "mockerface --hooks -I $(dirname %{cmi:../d1/mockerface_runtime}) ../src/bar.mli -o .")))
  > EOF
  $ cat > test/dune <<'EOF'
  > (executable
  >  (name test)
  >  (libraries d1 d2)
  >  (flags (:standard -w -8)))
  > EOF
  $ cat > test/test.ml <<'EOF'
  > let () =
  >   Mockerface_hooks__Baz.Open_.returns (Mockerface_hooks__Baz.mock_handle 1);
  >   Mockerface_hooks__Bar.Use.returns 2;
  >   let use = Bar.use (Baz.open_ "x") in
  >   let [ call ] = Mockerface_hooks__Bar.Use.calls () in
  >   Printf.printf "use = %d, seq = %d\n" use call.seq
  > EOF
  $ dune build --root . ./test/test.exe 2>&1
  $ ./_build/default/test/test.exe
  use = 2, seq = 2

Without -no-keep-locs, dune compiles the runtime with locations, and
mockerface refuses it.

  $ cat > d1/dune <<'EOF'
  > (library
  >  (name d1)
  >  (wrapped false))
  > (rule
  >  (targets baz.ml baz.mli mockerface_hooks__Baz.ml mockerface_runtime.ml)
  >  (deps ../src/baz.mli)
  >  (action (run mockerface --hooks %{deps} -o .)))
  > EOF
  $ dune build --root . ./test/test.exe 2>&1 | grep error
  mockerface: error: `../d1/.d1.objs/byte/mockerface_runtime.cmi` is not this mockerface's runtime (another version, edited, or compiled without -no-keep-locs); regenerate `../d1/.d1.objs/byte` or drop `-I ../d1/.d1.objs/byte`
