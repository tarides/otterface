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

(* Functors with hooks: an anonymous parameter, two parameters, a generative
   functor, a result that hides its parameter after using it (the hook of
   size applies its behaviour to the parameter, not to the result's X), a
   later type that hides an outer one, a functor inside a functor, a result applying its
   own submodule, an argument named instance, a polymorphic value. *)
module Anon (_ : S) : sig val n : unit -> int end
module Two (A : S) (B : S) : sig
  type t
  val pair : A.t -> B.t -> t
  val count : t -> int
end
module Gen () : sig type t val make : unit -> t val count : int end
module Hide (X : S) : sig
  val get : X.t -> int
  val size : int -> int
  module X : sig val h : int -> int end
end
module Later (X : S) : sig val f : v -> int type v val g : v -> int end
module Outer (X : S) : sig
  module Inner (Y : S) : sig val f : Y.t -> int end
  val o : int -> int
end
module Own (X : S) : sig
  module K : sig type t = int val compare : t -> t -> int end
  val keys : Set.Make(K).t -> int
end
module Inst (X : S) : sig val f : instance:int -> int end
module Poly (X : S) : sig type 'a t val empty : 'a t val use : 'a t -> int end
(* Its only value is in an inner functor: named in a warning. *)
module Only (X : S) : sig
  module Inner (Y : S) : sig val f : Y.t -> int end
end
(* The hook of part is Part: the names in a functor's result do not count at
   the unit's level. *)
module Deep (X : S) : sig module Part : sig val p : X.t -> int end end
val part : int -> int
(* Submodules with an exception or an external only; a value of a closed
   object type, whose hook has returns. *)
module Errs (X : S) : sig
  val g : X.t -> int
  module Errors : sig exception E end
  module Prims : sig external id : 'a -> 'a = "%identity" end
  val o : < m : int >
end
(* A parameter's type names Map, which the result defines: the parameter's
   module type is declared before the functor. One that names an earlier
   parameter is printed where it is used. *)
module Shad (X : Map.OrderedType) : sig
  module Map : sig val m : int -> int end
  val f : X.t -> int
end
module Dep (A : S) (B : S with type t = A.t) : sig val f : B.t -> int end

(* Last, since it shadows option: an optional argument's type names the
   predefined option, which the hook renames option_0. *)
type 'a option = Foo of 'a | Nothing
val opt : ?verbose:bool -> int -> int
