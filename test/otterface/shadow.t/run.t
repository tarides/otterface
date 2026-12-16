A module that shadows Stdlib with a submodule of its own, as compiler-libs'
Misc does: its mock must name Stdlib__Digest where the real interface says
Digest (through the alias Stdlib.Digest). The two paths name the same type,
so the unit resolves its names the same way.

  $ cat > bar.mli <<'EOF'
  > module Stdlib : sig val x : int end
  > type h = (string * Digest.t) list
  > val v : h
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let n = List.map snd Bar.v\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Stdlib__Digest : sig type t end
  module Bar : sig type h = (string * Stdlib__Digest.t) list val v : h end
  module Stdlib__List : sig val map : ('a -> 'b) -> 'a list -> 'b list end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles
