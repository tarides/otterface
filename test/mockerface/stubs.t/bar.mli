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

(* Values of many shapes. *)
val v : [ `A | `B of int ]
val w : [> `A ]
val pv : [< `A | `B ]
val lz : 'a Lazy.t
val arr : 'a array
val ex : exn
val lt : x:int * y:bool
type u = U of int [@@unboxed]
val uv : u
type _ g = GI : int g | GB : bool g
val gi : int g
type g2 = A2 : g2
val g2 : g2
class type ct = object method m : int end

(* A re-export of another unit's private type stays private. *)
type reexport = Baz.priv = private Hidden of int

(* An external of a C function is mocked as a value, so it links. *)
external fork : unit -> int = "caml_unix_fork"

(* A value through a functor application has no source form: no dummy. *)
module F (X : sig end) : sig type color = Red | Green end
module X : sig end
val c : F(X).color
val obj : < m : int >

(* A recursive module holding an alias; a [with module] constraint. *)
module rec RA : sig module L = Stdlib__List val f : unit -> int end
and RB : sig val g : unit -> int end
module type HAS = sig module M : sig type t end end
module WM : HAS with module M = Safe

(* A value inside a functor raises when the functor is applied. *)
module Make2 (Y : sig type t end) : sig val v : Y.t end
