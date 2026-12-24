(** Dependencies among mocks: compilation order, the dependency graph, and the
    units they need from outside. *)

exception Cycle of string list

val order :
  ?nopervasives:bool ->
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
    with [-no-alias-deps]. With [~nopervasives:true], no source opens [Stdlib]
    (nor [opens]). Set it only when no [Stdlib] is on the load path the sources
    are compiled with, never from a [-nopervasives] flag: printed text names
    [Stdlib]'s units as if it were open (see [Check.init_load_path]). Raises
    [Cycle] with the modules of a dependency cycle. *)

val externals :
  ?nopervasives:bool ->
  ?opens:string list ->
  maps:(string * Parsetree.signature) list ->
  Source.t list ->
  string list
(** [externals ~maps sources]: the compilation units that [sources] depend on,
    found as in {!order}, that are not among [sources]; sorted. *)

val graph :
  ?nopervasives:bool ->
  ?opens:string list ->
  maps:(string * Parsetree.signature) list ->
  Source.t list ->
  (string * string list) list
(** [graph ~maps sources]: each source with the sources it depends on, found as
    in {!order}. *)

val sort : (string * string list) list -> string list
(** [sort graph] lists the nodes of [graph] so that each comes after those it
    depends on, in the order of [graph] otherwise. Raises [Cycle]. *)
