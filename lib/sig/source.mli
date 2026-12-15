(** Signatures to mock, loaded from [.mlo], [.mli] or [.cmi] files. *)

type t = {
  name : string;  (** Module name, e.g. [Bar] or [Lib__Module]. *)
  file : string;  (** The input file it comes from. *)
  signature : Parsetree.signature;
}

exception Error of string

val load : string -> t list
(** [load file] reads one input:
    - a [.mlo]: one entry per top-level [module X : sig ... end] item;
    - a [.mli]: one entry, named after the file;
    - a [.cmi]: one entry, its signature printed with {!Printer} and parsed
      back. The load path must be initialised (see [Compmisc.init_path]).

    In every entry, an [external] whose primitive is a C function becomes a
    [val]: a mock must link without that function. [%] builtins stay externals.

    Raises [Error] for another extension, a [.mli] whose name is not a module
    name, another top-level item in a [.mlo], or a [.cmi] printed as text that
    does not parse; syntax errors in inputs raise the parser's exceptions.
    {!Printer.Unprintable} escapes for a [.cmi] that has no source form. *)

val file_name : string -> string
(** [file_name "Lib__Module"] is ["lib__Module"]: the base name of the files of
    a compilation unit. *)
