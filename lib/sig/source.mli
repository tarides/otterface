(** Signatures to mock, loaded from [.mlo], [.mli] or [.cmi] files. *)

type t = {
  name : string;  (** Module name, e.g. [Bar] or [Lib__Module]. *)
  file : string;  (** The input file it comes from. *)
  signature : Parsetree.signature;
}

exception Error of string

val load : ?keep_externals:bool -> ?sharing:bool -> string -> t list
(** [load file] reads one input:
    - a [.mlo]: one entry per top-level [module X : sig ... end] item;
    - a [.mli]: one entry, named after the file;
    - a [.cmi]: one entry, its signature printed with {!Printer} and parsed
      back. The load path must be initialised (see [Compmisc.init_path]). A
      value no source can name (a ppx's [_]) is dropped first, at any depth but
      inside module types: no unit can use it. With [~sharing:true], the nodes a
      value's type shares are printed as aliases ({!Sharing}).

    In every entry, an [external] whose primitive is a C function becomes a
    [val]: a mock must link without that function. [%] builtins stay externals.
    With [~keep_externals:true], every external stays one: otterface's mocks are
    never linked, and an [include] of the unit must copy the external itself.

    Raises [Error] for another extension, a [.mli] whose name is not a module
    name, another top-level item in a [.mlo], or a [.cmi] printed as text that
    does not parse (for example a type name a ppx forged, which no source can
    spell); syntax errors in inputs raise the parser's exceptions.
    {!Printer.Unprintable} escapes for a [.cmi] that has no source form. *)

val parse_mli : string -> Parsetree.signature
(** [parse_mli file]: the signature of a [.mli], whatever its file name. Syntax
    errors raise the parser's exceptions. *)

val parenthesize_aliases : Ast_mapper.mapper
(** Puts an alias that is the result of an arrow
    ([val f : 'a -> (< m : 'b > as 'b)]) in a tuple of one component, which
    [Pprintast] prints in the parentheses it would otherwise drop. The result is
    for printing only: the compiler rejects a tuple of one component. *)

val print_signature : Format.formatter -> Parsetree.signature -> unit
(** [Pprintast.signature], with the parentheses it drops around an alias that is
    the result of an arrow ([val f : 'a -> (< m : 'b > as 'b)]): source text
    that reads back as the same signature. Every signature printed as source
    goes through it. *)

val file_name : string -> string
(** [file_name "Lib__Module"] is ["lib__Module"]: the base name of the files of
    a compilation unit. *)
