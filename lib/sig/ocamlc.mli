(** Run the compiler as a subprocess. *)

type t = {
  exe : string;  (** The [ocamlc] to run. *)
  includes : string list;  (** Extra [-I] directories, in order. *)
  opens : string list;
      (** Modules opened in every unit ([-open]), in order; not in [Stdlib] and
          [CamlinternalFormatBasics], nor in the opened module itself. *)
}

exception Error of string

val check_version : t -> unit
(** Fails with [Error] unless [exe -version] is the version mockerface was built
    with: a [.cmi] read or written by another version would not load. *)

val nopervasives : string -> bool
(** The units compiled without the initial [open Stdlib], as in the real
    standard library: [Stdlib] and [CamlinternalFormatBasics]. *)

val compile : t -> dir:string -> name:string -> string -> unit
(** [compile t ~dir ~name file] compiles [file], the [.mli] or [.ml] of unit
    [name], with [-I dir] first on the load path and the current directory
    off it ([-nocwd], which the compiler would otherwise search first, before
    [dir]), [-no-alias-deps], the [-open] flags, and all warnings off. The compiler's own messages go to stderr; a
    failure raises [Error]. *)
