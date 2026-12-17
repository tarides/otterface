type t
type small [@@immediate]
type +'a box
type color = Red | Green of int
type priv = private Hidden of int
type ext = ..
type ext += Extended of string
exception Failed of string

val f : ?verbose:bool -> name:string -> int -> int
val make_t : unit -> t
val g : t -> t -> bool
val id : 'a -> 'a
val first : 'a list -> 'a option
val length : 'a list -> int
val tag : ([> `A ] as 'r) -> 'r
val zero : int
val handle : Baz.handle
val default : t

module Safe : sig
  type t
  val make : unit -> t
end
val safe : Safe.t -> unit
val format : Format.formatter -> unit
val ( +! ) : int -> int -> int
type call = int
val dial : call -> unit
module Key : sig
  type t = int
  val compare : t -> t -> int
  val zero : t
end
val keys : Set.Make(Key).t -> int
module Make (X : sig end) : sig val v : int end
module type ORD = sig type t val compare : t -> t -> int val zero : t end
module Store (X : ORD) : sig
  type elt = X.t
  type t
  val zero : elt
  val empty : t
  val add : elt -> t -> t
  val size : t -> int
  val map : ('a -> 'a) -> 'a list -> 'a list
  module Sub : sig val f : ?verbose:bool -> elt -> int end
end
module rec Tree : sig
  type t = Leaf | Node of t list
  val size : t -> int
end
module Opt : sig
  val level : int
  val verbose : unit -> bool
end
