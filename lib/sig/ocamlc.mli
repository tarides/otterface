(** Run the compiler as a subprocess. *)

type t = {
  exe : string;
      (** The [ocamlc] to run: an executable, started without a shell, so a
          script needs a [#!] line. *)
  includes : string list;  (** Extra [-I] directories, in order. *)
  opens : string list;
      (** Modules opened in every unit ([-open]), in order; not in [Stdlib] and
          [CamlinternalFormatBasics], nor in the opened module itself. *)
  nostdlib : bool;
      (** Compile with [-nostdlib]: the standard library directory is not on the
          load path. *)
  nopervasives : bool;
      (** Compile every unit with [-nopervasives] (and no [opens]), not only
          those of {!nopervasives}. *)
}

exception Error of string
(** The compiler refused its input, or is not the one expected. *)

exception Cannot_run of string
(** The compiler could not be started, or a signal ended it: it said nothing of
    its input, which must not count as refused. *)

val check_version : tool:string -> t -> unit
(** Fails with [Error] unless [exe -version] is the version [tool] was built
    with: a [.cmi] read or written by another version would not load. *)

val nopervasives : string -> bool
(** The units compiled without the initial [open Stdlib], as in the real
    standard library: [Stdlib] and [CamlinternalFormatBasics]. *)

val run : ?quiet:bool -> string -> string list -> int
(** [run exe args] runs [exe], found on the [PATH] unless it names a file,
    without a shell, and returns its exit status. With [~quiet:true] its output
    is discarded. Raises [Cannot_run] when [exe] cannot be started, or when a
    signal ended it. *)

val capture : ?stderr:bool -> string -> string list -> int * string
(** [capture exe args] runs [exe] as {!run} does and returns its exit status and
    its output (standard output and error, interleaved). With [~stderr:false],
    the output is standard output alone, and standard error goes to this
    process's: for an answer that a warning must not mix with. *)

val compile : ?quiet:bool -> t -> dir:string -> name:string -> string -> unit
(** [compile t ~dir ~name file] compiles [file], the [.mli] or [.ml] of unit
    [name], with [-I dir] first on the load path and the current directory off
    it ([-nocwd], which the compiler would otherwise search first, before
    [dir]), [-no-alias-deps], the [-open] flags, and all warnings off. The
    [.cmi] it writes holds no locations ([-no-keep-locs]): its digest depends on
    its text, its dependencies and the compiler, not on where it was written, so
    a [.cmi] compiled against it stays consistent with it after [dir] is written
    again under another spelling of its path. The compiler's own messages go to
    stderr; with [~quiet:true] they are kept for the message of [Error], which a
    failure raises. *)
