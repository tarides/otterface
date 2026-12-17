(** Failing-stub implementations of compiled signatures.

    The promise: a program always links against the stubs; it starts unless a
    linked module holds a value no stub can build (listed in {!t.raising}); it
    fails at the first call to a stub, with [Assert_failure], or
    [Undefined_recursive_module] for a function of a recursive module.

    - Types, module types, class types, extensions and [%] externals are copied:
      their declaration is their implementation. (Externals of a C function were
      already turned into [val] by [Source].) Abstract types get a constant
      constructor [Mock_<name>], and [private] is dropped from types defined
      here, so that values of them can be built.
    - Functions become [fun] with the labels and arity of their expanded type,
      raising [Assert_failure] when called.
    - Other values get a value from {!Dummy}; when none exists they are bound to
      [assert false], which type-checks at any type but raises when the module
      is initialised (when the functor is applied, inside a functor), and are
      reported in {!t.raising}.
    - Submodules and functors get a generated [struct]; module aliases are
      copied.
    - Recursive modules made only of functions (and types, module types,
      aliases) become [module rec M : S = M], which the runtime fills in. This
      needs [CamlinternalMod] at run time: a program linking such a stub against
      a stub of [CamlinternalMod] fails at initialisation.

    No [module rec] is used otherwise, for the same reason: [CamlinternalMod]
    depends on [Stdlib], [Int32], ..., so mocks of those units could not use it.
*)

exception Unsupported of string

type raising = {
  path : string;  (** The value, e.g. [Bar.Sub.x] or [Bar.Make(X).empty]. *)
  ty : string;  (** Its type. *)
  functor_ : string option;
      (** The functor whose application evaluates it, if any. *)
}

val message : unit:string -> raising -> string
(** [message ~unit v]: the warning for [v], a value of unit [unit]. *)

type t = {
  text : string;  (** The [.ml] text. *)
  raising : raising list;  (** The values bound to [assert false]. *)
}

val structure : Env.t -> name:string -> Types.signature -> t
(** [structure env ~name sg] implements [sg], the signature of unit [name], in
    [env] (which does not contain [sg] yet). Raises [Unsupported] for classes
    and for recursive modules holding more than functions, and
    [Otterface_sig.Printer.Unprintable] for types with no source form. *)

(** {1 Parts reused by {!Hooks}} *)

(** The representation given to an abstract type defined here: a constant
    constructor [Mock_<name>], or [Mock_<name> of int [@@unboxed]]. *)
type repr = Constant | Int

val transform :
  ?repr:repr -> Env.t -> Types.signature_item -> Types.signature_item
(** [transform env item]: [item] as its implementation declares it: abstract
    types defined here get a representation ([Constant] by default) and types
    defined here lose [private], also inside submodules. *)

val value_binding :
  Env.t -> string -> Types.type_expr -> Dummy.value option -> string
(** [value_binding env name ty dummy]: the [let] of the stub of the value
    [name : ty], [dummy] (from {!Dummy.value}) or [assert false] when there is
    none, annotated with [ty] when the dummy needs it (mutable state, a
    polymorphic parameter). *)

val is_row : Env.t -> Types.type_expr -> bool
(** Whether the type is a polymorphic variant or an object type: a private one
    is a private row type, which keeps its definition. *)

val module_ :
  Env.t ->
  path:string ->
  Types.module_type ->
  string * Types.module_type * raising list
(** [module_ env ~path mty]: a module expression of failing stubs implementing
    [mty], the type of the module [path] (e.g. [Bar.Make]), the module type it
    actually has, and its values bound to [assert false]. Raises as
    {!structure}. *)

val rec_modules : Env.t -> prefix:string -> Types.signature_item list -> string
(** [rec_modules env ~prefix items]: the [module rec] implementing the recursive
    group [items], whose path is [prefix] (e.g. [Bar.]). Raises [Unsupported]
    unless the group holds only functions (and types, module types, aliases). *)
