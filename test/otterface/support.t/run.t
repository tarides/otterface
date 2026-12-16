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
  $ grep '^module' foo.mlo
  module CamlinternalLazy : sig val force_lazy_block : 'a lazy_t -> 'a end
  module CamlinternalOO :
  module Stdlib__Obj : sig type t end
  module CamlinternalMod :
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles
