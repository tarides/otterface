The unit's interface is part of it: here only foo.mli names Int, a sibling
that shadows Stdlib.Int. Without its mock, Int.t would be Stdlib's.

  $ printf 'type t = int\nval unused : int\n' > int.mli
  $ ocamlc -c int.mli
  $ printf 'val x : Int.t\n' > foo.mli
  $ printf 'let x = 1\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Int : sig type t = int end
