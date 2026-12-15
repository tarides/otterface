A mock from a .mli, then from the .cmi compiled from it.

  $ cat > bar.mli <<'EOF'
  > type t = private int
  > type 'a tree = Leaf | Node of 'a tree * 'a * 'a tree
  > exception Empty of string
  > val ( +: ) : t -> t -> t
  > module Sub : sig type u val get : u -> t end
  > EOF
  $ cat > foo.ml <<'EOF'
  > let f (x : Bar.t) = Bar.(x +: x)
  > let g = function Bar.Leaf -> 0 | Bar.Node _ -> 1
  > let h u = ignore (Bar.Sub.get u); raise (Bar.Empty (string_of_int (g Bar.Leaf)))
  > EOF
  $ mockerface bar.mli -o from_mli
  $ ocamlc -c -I from_mli foo.ml && echo sound
  sound
  $ ocamlc -c bar.mli
  $ mkdir lib && mv bar.cmi lib/
  $ mockerface lib/bar.cmi -o from_cmi
  $ cat from_cmi/bar.mli
  type t = private int
  type 'a tree =
    | Leaf 
    | Node of 'a tree * 'a * 'a tree 
  exception Empty of string 
  val (+:) : t -> t -> t
  module Sub : sig type u val get : u -> t end
  $ ocamlc -c -I from_cmi foo.ml && echo sound
  sound

A re-export nested in a submodule keeps its qualification too.

  $ cat > nest.mli <<'EOF'
  > module M : sig
  >   type fpclass = Stdlib.fpclass =
  >     FP_normal | FP_subnormal | FP_zero | FP_infinite | FP_nan
  >   module type S = sig type nonrec fpclass = fpclass end
  > end
  > EOF
  $ ocamlc -c nest.mli && mv nest.cmi lib/
  $ mockerface lib/nest.cmi -o nest_out
  $ grep 'fpclass =' nest_out/nest.mli
    type fpclass = Stdlib.fpclass =
    module type S  = sig type nonrec fpclass = fpclass end

Shadowing found by running mockerface on compiler-libs: a type t = t whose
right-hand t is an outer type (from include S with type t := t, as in
Ident), a functor parameter T shadowed by the result's own module T (as in
Identifiable.Make), and a global unit shadowed by a local module (as in
Misc.Stdlib).

  $ cat > shadow.mli <<'EOF'
  > module type Thing = sig type t end
  > module type S = sig type t module T : Thing with type t = t end
  > type t
  > include S with type t := t
  > module Make (T : sig type t end) : S with type t := T.t
  > module Stdlib : sig val x : int end
  > type Format.stag += Mine
  > val pp : Format.formatter -> t -> unit
  > EOF
  $ ocamlc -c shadow.mli && mv shadow.cmi lib/
  $ mockerface --stubs lib/shadow.cmi -o shadow_out
  $ grep -e 'type nonrec' -e 'T.t' -e 'stag' shadow_out/shadow.mli
  module type S  = sig type t module T : sig type nonrec t = t end end
  module T : sig type nonrec t = t end
  module Make : (T : sig type t end) -> sig module T : sig type t = T.t end end
  type Stdlib__Format.stag +=  
