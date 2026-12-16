A unit of the library named like a Stdlib module shadows it, as the
compiler adds the units of every directory but the standard library's after
opening Stdlib: here Option is the sibling, not Stdlib.Option.

  $ cat > option.mli <<'EOF'
  > type t = int
  > val unused : int
  > EOF
  $ printf 'val f : Option.t -> unit\n' > a.mli
  $ ocamlc -c option.mli a.mli
  $ printf 'let g = A.f\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles

The same with Stdlib mocked: its mock sits apart from the others, as the
real one does.

  $ otterface --mock-stdlib -- ocamlc -c -I . foo.ml | grep -A1 '^module Option'
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end

A unit only -H provides does not shadow Stdlib: Option.some is Stdlib's,
while A's signature still means the hidden Option.

  $ mkdir h lib
  $ mv option.mli option.cmi h/ && rm a.cmi && mv a.mli lib/
  $ (cd lib && ocamlc -c -I ../h a.mli)
  $ printf 'let g = A.f\nlet o = Option.some 1\n' > hfoo.ml
  $ otterface -- ocamlc -c -I lib -H h hfoo.ml
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  module Stdlib__Option : sig val some : 'a -> 'a option end
