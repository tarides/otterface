(** Dependencies among mocks: compilation order, the dependency graph, and the
    units they need from outside. *)

exception Cycle of string list

val order :
  ?opens:string list ->
  maps:(string * Parsetree.signature) list ->
  Source.t list ->
  string list
(** [order ~maps sources] lists the names of [sources] so that each comes after
    the mocks it depends on.

    Dependencies are found as [ocamldep -map] does: every source, and every
    [(name, signature)] of [maps] (e.g. the real [Stdlib] when it is not
    mocked), is an alias map, so [Seq.t] under the initial [open Stdlib], or
    [Stdlib.List.map], counts as a dependency on [Stdlib__Seq] or
    [Stdlib__List]; so are the modules of [opens] ([-open], applied after
    [Stdlib]). Module aliases alone are not dependencies: mocks are compiled
    with [-no-alias-deps]. Raises [Cycle] with the modules of a dependency
    cycle. *)

val externals :
  ?opens:string list ->
  maps:(string * Parsetree.signature) list ->
  Source.t list ->
  string list
(** [externals ~maps sources]: the compilation units that [sources] depend on,
    found as in {!order}, that are not among [sources]; sorted. *)

val graph :
  ?opens:string list ->
  ?aliases:bool ->
  maps:(string * Parsetree.signature) list ->
  Source.t list ->
  (string * string list) list
(** [graph ~maps sources]: each source with the sources it depends on, found as
    in {!order}. With [~aliases:true], a module alias is a dependency too, as in
    one signature, where an alias is resolved where it is declared. *)

val sort : (string * string list) list -> string list
(** [sort graph] lists the nodes of [graph] so that each comes after those it
    depends on, in the order of [graph] otherwise. Raises [Cycle]. *)
