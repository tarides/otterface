(** Directories of compiled mocks, and the helpers both tools share. *)

val write : string -> string -> unit
(** [write file text] replaces the contents of [file]. *)

val mkdir_p : string -> unit
val remove_tree : string -> unit

val init_load_path : string list -> unit
(** [init_load_path dirs] sets the compiler's load path to [dirs] (first
    searched first) and the standard library, without the [+str]-style automatic
    additions. *)

val real_maps :
  string list -> Source.t list -> (string * Parsetree.signature) list
(** [real_maps opens sources]: the real [Stdlib] and [opens] modules, as alias
    maps for {!Deps}, unless they are among [sources]. Needs the load path. *)

val text : Source.t -> string
(** The [.mli] text of a source. *)

type t

exception Failed of string * string
(** [Failed (module, message)]: the mock of [module] does not compile. *)

val create : Ocamlc.t -> place:(string -> string) -> t
(** A mock directory, or several: [place name] is the directory (created when
    needed) that holds the mock of [name]. *)

val cmi : t -> string -> string
(** [cmi t name]: the compiled mock of [name]. *)

val outdated :
  ?changed:string list ->
  (string, string * string list) Hashtbl.t ->
  (string * string * string list) list ->
  string list
(** [outdated ~changed compiled mocks]: the modules of [mocks], given as for
    {!compile} in dependency order, that must be compiled again, in that order,
    when [compiled] maps each module compiled last to its [(text, deps)]: those
    whose text changed, and those depending (now or then) on a module of
    [changed], on an outdated module, or on a module of [compiled] no longer in
    [mocks]. *)

val compile :
  ?quiet:bool -> t -> (string * string * string list) list -> string list
(** [compile t mocks] makes the directories hold exactly the compiled [mocks],
    given as [(module name, .mli text, the mocks it depends on)] in dependency
    order. A module is recompiled when its text changed since it was last
    compiled, or when a module it depends on (now or then) was recompiled or
    removed; the files of modules no longer in [mocks] are removed. Returns the
    modules recompiled. Raises [Failed]; the failed module is then recompiled
    next time. *)
