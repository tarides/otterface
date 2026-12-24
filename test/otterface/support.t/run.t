Translation loads units that typing does not: CamlinternalLazy for a lazy
pattern, CamlinternalOO for an object, CamlinternalMod for recursive
modules that call each other. They are mocked when the unit needs them.

  $ cat > foo.ml <<'EOF'
  > let f = function lazy x -> x
  > let o = object method m = 1 end
  > module rec A : sig val f : int -> int end = struct
  >   let f n = if n = 0 then 0 else B.g (n - 1)
  > end
  > and B : sig val g : int -> int end = struct
  >   let g n = A.f n
  > end
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c foo.ml
  $ sed -n 's/^module \([A-Za-z_]*\) .*/\1/p' foo.mlo
  CamlinternalLazy
  CamlinternalOO
  Stdlib__Obj
  CamlinternalMod
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles

A unit compiled with -nostdlib, as dune compiles a library's alias module,
does not see the support units of the standard library: none is mocked,
with Stdlib mocked or not.

  $ cd ..
  $ mkdir nostd && cd nostd
  $ touch empty.ml
  $ otterface --mock-stdlib -- ocamlc -nopervasives -nostdlib -c empty.ml
  $ otterface -- ocamlc -nopervasives -nostdlib -c empty.ml

A unit compiled with -nopervasives does not open Stdlib, which otterface
must not open either to read the interfaces it uses: here no Stdlib can be
found.

  $ printf 'type t = A | B\nlet a = A\n' > base.ml
  $ printf 'let x = Base.a\n' > user.ml
  $ ocamlc -nopervasives -nostdlib -c base.ml
  $ otterface -- ocamlc -nopervasives -nostdlib -c -I . user.ml
  module Base : sig type t val a : t end
