(** A mock under pruning: the signature printed from a real [.cmi], with the
    real signature at hand for what printing loses (variance). *)

type t = private {
  name : string;  (** The compilation unit, e.g. [Stdlib__List]. *)
  cmi : string;  (** The real [.cmi]. *)
  supplied : string option;
      (** The interface written by hand that stands in for the one printed from
          [cmi] ([--interface]). *)
  real : Types.signature;
  signature : Parsetree.signature;
  text : string Lazy.t;  (** The [.mli] text of [signature], printed once. *)
}

val with_signature : t -> Parsetree.signature -> t
(** The same mock with another signature. *)

val text : t -> string
(** The [.mli] text of the mock. *)

val load : ?interface:string -> string -> t
(** [load cmi] reads a real [.cmi]; the load path must be initialised. With
    [~interface:file], a [.mli] written by hand, the signature is [file]'s
    instead of the one printed from [cmi]. Raises as
    {!Otterface_sig.Source.load}. *)

val source : t -> Otterface_sig.Source.t

val abstract :
  t -> string list -> Parsetree.type_declaration -> Parsetree.type_declaration
(** [abstract m path decl] makes [decl], found in [m] under the submodules
    [path], abstract: no definition, no manifest, public, with the variance and
    injectivity of the real declaration (printing a concrete type loses them).
*)

val strip_variance :
  variance:bool ->
  injectivity:bool ->
  Parsetree.type_declaration ->
  Parsetree.type_declaration
(** Removes the variance ([+], [-]) and injectivity ([!]) annotations of the
    parameters, as asked. *)

val sharing_aliases : Parsetree.value_description -> string list
(** The variables of the aliases that share a node of the value's type
    ([?x:(string as 'a) -> 'a list -> bool], see {!Otterface_sig.Sharing}), in
    printing order: an alias on a type constructor, a tuple, an arrow or a
    package whose variable does not occur inside it. Printtyp's own aliases (of
    an object, a variant, a cycle) are not among them. *)

val drop_aliases :
  keep:string list -> Parsetree.value_description -> Parsetree.value_description
(** [drop_aliases ~keep vd] unshares every node of {!sharing_aliases} not in
    [keep]: the alias is replaced by its type, and each occurrence of its
    variable by a copy of that type. *)

val outline : t -> t
(** Types made abstract, values, exceptions and extensions dropped, in every
    submodule: the start for a unit that the mocks mention but the unit does not
    import, whose definitions typing never looked at. *)

val seed :
  values:string list -> exceptions:string list -> types:string list -> t -> t
(** Drops, in every submodule, the values, exceptions and types whose name is
    not in [values], [exceptions] and [types]. *)

val type_names : t -> string list
(** The last component of every type constructor its signature mentions. *)

val map_signature :
  (string list -> Parsetree.signature -> Parsetree.signature) ->
  Parsetree.signature ->
  Parsetree.signature
(** [map_signature f sg] applies [f path] bottom-up to [sg] and to every
    submodule signature reachable in a covariant position (a submodule, a
    functor's result), where [path] names the submodules from [sg]. *)

val submodule_names : Parsetree.signature -> string list
(** The submodules of a signature that {!map_signature} descends into. *)

val get : string list -> Parsetree.signature -> Parsetree.signature
(** [get path sg]: the signature of submodule [path]. Raises [Not_found]. *)

val set :
  string list ->
  Parsetree.signature ->
  Parsetree.signature ->
  Parsetree.signature
(** [set path sub sg] replaces the signature of submodule [path]. *)

val merge : t -> t -> t
(** [merge a b], two mocks of the same unit: what either demands. An item of
    either is kept, in the order of the real interface (an [include] or an
    [open] of an interface written by hand too); a type declaration in both
    keeps the definition and the manifest that either has (when both are
    abstract, the variance and injectivity annotations that either has); a
    module type, the definition if either has it; a value, the aliases (see
    {!sharing_aliases}) that either keeps; a submodule or functor result in both
    is merged the same way. Reads the real [.cmi] (or the interface supplied for
    it) again: the load path must be initialised. *)
