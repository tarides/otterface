type cb = int -> unit
type +'a box
type !'a tag
type small [@@immediate]
type color = Red | Green of int
type point = { x : int; mutable y : float }
type priv = private Hidden of int
type ext = ..
type ext += Extended of string
exception Failed of string

val f : ?verbose:bool -> name:string -> int -> int
val g : cb
external ident : 'a -> 'a = "%identity"
val later : int Lazy.t

val zero : int
val names : string list
val default_box : int box
val color : color
val origin : point
val handle : Baz.handle
val cell : 'a option ref
val pair : int * (bool -> bool)

module Safe : sig
  type t
  val make : unit -> t
end

module Unsafe : sig
  type t
  val empty : t
  exception Stop
end

module type ORDERED = sig
  type t
  val compare : t -> t -> int
end

module type S = sig
  type key
  type 'a t
  val empty : 'a t
  val add : key -> 'a -> 'a t -> 'a t
end

module Make (Ord : ORDERED) : S with type key = Ord.t
module Gen () : sig val fresh : unit -> int end
module L = Stdlib__List
module rec Tree : sig
  type t = Leaf | Node of Forest.t
  val size : t -> int
end
and Forest : sig
  type t = Tree.t list
  val size : t -> int
end
module Log : sig
  type change
  val change_log : (change -> unit) ref
end
