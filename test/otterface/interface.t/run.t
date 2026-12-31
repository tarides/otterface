The unit's interface is part of it: here only foo.mli names Int, a sibling
that shadows Stdlib.Int. Without its mock, Int.t would be Stdlib's.

  $ printf 'type t = int\nval unused : int\n' > int.mli
  $ ocamlc -c int.mli
  $ printf 'val x : Int.t\n' > foo.mli
  $ printf 'let x = 1\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Int : sig type t = int end

A module that a "with module" constraint replaces has the components of the
new one, which its module type does not list: the search for unbound names
does not reject the mocks that rely on it.

  $ mkdir with && cd with
  $ cat > b.mli <<'EOF'
  > module P : sig val v : int val unused : int end
  > module type S = sig module N : sig end end
  > module X : S with module N = P
  > val other : int
  > EOF
  $ ocamlc -c b.mli
  $ printf 'let n = B.X.N.v\n' > foo.ml
  $ OTTERFACE_VERIFY_UNBOUND=1 otterface --interface B=b.mli -- ocamlc -c -I . foo.ml
  module B :
  sig
    [@@@otterface.supplied ]
    module P : sig val v : int end
    module type S  = sig module N : sig  end end
    module X : S with module N = P
  end
