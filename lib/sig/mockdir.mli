(** Directories of compiled mocks, and the helpers both tools share. *)

val write : string -> string -> unit
(** [write file text] replaces the contents of [file]. *)

val mkdir_p : string -> unit
val remove_tree : string -> unit

val init_load_path : ?nostdlib:bool -> string list -> unit
(** [init_load_path dirs] sets the compiler's load path to [dirs] (first
    searched first) and the standard library, without the [+str]-style automatic
    additions. With [~nostdlib:true], the standard library is left out, as
    [-nostdlib] leaves it out of the compiler's. *)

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

val compilation : t -> string -> int option
(** [compilation t name] identifies the compilation that made the compiled mock
    of [name]: it changes whenever {!compile} compiles it again, even in a call
    that then raises [Failed]. [None] when it is not compiled. *)

val compile :
  ?quiet:bool -> t -> (string * string * string list) list -> string list
(** [compile t mocks] makes the directories hold exactly the compiled [mocks],
    given as [(module name, .mli text, the mocks it depends on)] in dependency
    order. A module is recompiled when its text changed since it was last
    compiled, or when a module it depends on (now or then) was recompiled or
    removed; the files of modules no longer in [mocks] are removed. Returns the
    modules recompiled. Raises [Failed]; the failed module is then recompiled
    next time. *)
