(* Private row types: Shapes re-exports the companion's as abbreviations. *)
type r = private [> `A ]
type o = private < m : int; .. >
val use_r : r -> unit
val use_o : o -> int

(* Extensible types with parameters, GADT extensions. *)
type 'a ext = ..
type 'a ext += P of 'a
type _ gext = ..
type _ gext += GI : int gext
val pick : 'a ext -> 'a

(* Module types, abstract or not; a functor over one; class types. *)
module type ABS
module type S = sig type t val make : unit -> t end
module Make (X : S) : sig val get : X.t -> int end
class type ct = object method m : int end
val obj : ct -> int

(* A constrained type; a polymorphic parameter (no hook). *)
type 'a t = 'a list constraint 'a = int
val tl : int t -> int
val apply : ('a. 'a -> 'a) -> int -> int

(* Inside Inner, [call] is the outer type: the hook's own would hide it. *)
type call = A
module Inner : sig val f : call -> call end

(* A functor applied twice: Y, which holds a value, is the companion's. *)
module X : sig type t = int val compare : t -> t -> int end
module Y : sig type t = int val compare : t -> t -> int val zero : t end
module F2 (A : Set.OrderedType) (B : Set.OrderedType) : sig type t end
val use : F2(X)(Y).t -> int

(* Key is applied to a functor: the warning names it, not Key.Inner. *)
module Key : sig
  type t = int
  val compare : t -> t -> int
  module Inner : sig val zero : int end
end
val keys : Set.Make(Key).t -> int

(* A private extension constructor. *)
type pext = ..
type pext += private PP of int
val pf : pext -> unit

(* A later constructor named like a representation; a value named like the
   runtime, whose hook takes another name. *)
type v
type w = Mock_v
val mockerface_runtime : int -> int
val after : int -> int

(* Last, since it shadows option: an optional argument's type names the
   predefined option, which the hook cannot. *)
type 'a option = Foo of 'a | Nothing
val opt : ?verbose:bool -> int -> int
