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

type t = {
  text : string;  (** The [.ml] text. *)
  raising : raising list;  (** The values bound to [assert false]. *)
}

val structure : Env.t -> name:string -> Types.signature -> t
(** [structure env ~name sg] implements [sg], the signature of unit [name], in
    [env] (which does not contain [sg] yet). Raises [Unsupported] for classes
    and for recursive modules holding more than functions, and
    [Otterface_sig.Printer.Unprintable] for types with no source form. *)
