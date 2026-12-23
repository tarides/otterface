The commands of a library, taken from dune's trace as doc/otterface.md
shows: a build from clean without the cache, then the ocamlc commands that
compile an implementation into the library's object directory, run from
_build/default.

  $ mkdir ext src
  $ cat > dune-project <<'EOF'
  > (lang dune 3.21)
  > EOF
  $ cat > ext/dune <<'EOF'
  > (library (name ext))
  > EOF
  $ cat > ext/ext.mli <<'EOF'
  > type t = A | B
  > val f : t -> int
  > val unused : int
  > EOF
  $ cat > ext/ext.ml <<'EOF'
  > type t = A | B
  > let f = function A -> 0 | B -> 1
  > let unused = 0
  > EOF
  $ cat > src/dune <<'EOF'
  > (library (name mylib) (libraries ext))
  > EOF
  $ echo 'let x = Ext.f Ext.A' > src/a.ml
  $ echo 'val y : int' > src/b.mli
  $ echo 'let y = A.x + 1' > src/b.ml
  $ dune build --root . --cache=disabled 2>&1
  $ dune trace commands --trace-file=_build/trace.csexp \
  >   | grep -e ' -c -impl ' | grep -e ' -o src/\.mylib\.objs/byte/' \
  >   | sed -e 's/^(cd _build\/default && //' -e 's/)$//' > commands

The alias module comes first; the interface of B is not among them, since
otterface compiles it itself.

  $ sed 's/.* -o \([^ ]*\) .*/\1/' commands
  src/.mylib.objs/byte/mylib.cmo
  src/.mylib.objs/byte/mylib__A.cmo
  src/.mylib.objs/byte/mylib__B.cmo
  $ (cd _build/default && otterface -o ../../mylib.mlo $(sed 's/^/-- /' ../../commands))
  $ cat mylib.mlo
  module Ext : sig type t =
                     | A 
                     | B [@otterface.unused ] val f : t -> int end
