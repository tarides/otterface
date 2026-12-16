Pruning enters a functor's result but not its parameter: a parameter with
fewer items would accept more arguments, and the real functor would no
longer match. compare stays although the unit never calls it.

  $ cat > bar.mli <<'EOF'
  > module type S = sig
  >   type t
  >   val compare : t -> t -> int
  > end
  > module Make (X : S) : sig
  >   type elt = X.t
  >   val empty : elt list
  >   val add : elt -> elt list -> elt list
  >   val unused : int
  > end
  > val unused : int
  > EOF
  $ ocamlc -c bar.mli
  $ cat > foo.ml <<'EOF'
  > let l =
  >   let module M = Bar.Make (struct
  >     type t = int
  >     let compare = compare
  >   end) in
  >   M.add 1 M.empty
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Bar :
  sig
    module type S  = sig type t val compare : t -> t -> int end
    module Make :
    (X : S) ->
      sig
        type elt = X.t
        val empty : elt list
        val add : elt -> elt list -> elt list
      end
  end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

A unit that exports the functor's result keeps all of it: removing an item
would change the unit's own interface.

  $ cat > exported.ml <<'EOF'
  > module M = Bar.Make (struct
  >   type t = int
  >   let compare = compare
  > end)
  > EOF
  $ otterface -- ocamlc -c -I . exported.ml
  module Bar :
  sig
    module type S  = sig type t val compare : t -> t -> int end
    module Make :
    (X : S) ->
      sig
        type elt = X.t
        val empty : elt list
        val add : elt -> elt list -> elt list
        val unused : int
      end
  end

A module type the unit only re-exports becomes abstract; one it seals a
structure with stays whole.

  $ cat > sig.mli <<'EOF'
  > module type S = sig val x : int end
  > val unused : int
  > EOF
  $ ocamlc -c sig.mli
  $ printf 'module type T = Sig.S\n' > reexport.ml
  $ otterface -- ocamlc -c -I . reexport.ml
  module Sig : sig module type S end
  $ printf 'module M : Sig.S = struct let x = 1 end\n' > seal.ml
  $ otterface -- ocamlc -c -I . seal.ml
  module Sig : sig module type S  = sig val x : int end end
