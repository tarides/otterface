(** The compile command of the unit whose outerface is inferred. *)

type t = {
  exe : string;  (** The compiler, as an absolute path. *)
  source : string;  (** The implementation: [foo.ml], or dune's [foo.pp.ml]. *)
  impl : bool;  (** The source was given with [-impl]. *)
  mli : string option;
      (** The unit's interface source, next to [source]. The command's
          [-cmi-file] is replaced by the interface compiled from it; without
          one, the unit is checked without an interface (as for a dune
          executable, whose interface dune generates). *)
  name : string;  (** The unit name, from [-o] or else from [source]. *)
  includes : string list;  (** [-I] directories, in order. *)
  hidden : string list;  (** [-H] directories, in order. *)
  opens : string list;  (** [-open] modules, in order. *)
  nocwd : bool;
      (** The command has [-nocwd]; without it, the compiler searches the
          current directory first. *)
  flags : string list;
      (** The other flags, kept as given: they can change typing
          ([-strict-sequence], [-principal], [-rectypes], ...). *)
}

exception Error of string

val parse : string list -> t
(** [parse argv] reads a compile command such as
    [ocamlc.opt -c -I dir -open M -o lib/m.cmo -impl lib/m.ml], expanding
    [-args] and [-args0] files. Output, warning, debugging, dump and annotation
    flags are dropped. Raises [Error] for [-pp] and [-ppx] (use the preprocessed
    [.pp.ml] that dune writes), for an interface source, and unless there is
    exactly one implementation source. *)
