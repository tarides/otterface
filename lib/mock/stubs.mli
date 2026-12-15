(** Failing-stub implementations of compiled signatures.

    The promise: a program always links against the stubs; it starts unless a
    linked module holds a value no stub can build (listed in {!t.raising}); it
    fails at the first call to a stub.

    - Types, module types, class types, extensions and externals are copied:
      their declaration is their implementation. Abstract types get a constant
      constructor [Mock_<name>] (and [private] is dropped), so that values of
      them can be built.
    - Functions become [fun] with the labels and arity of their expanded type,
      raising [Assert_failure] when called.
    - Other values get a value from {!Dummy}; when none exists they are bound to
      [assert false], which type-checks at any type but raises when the module
      is initialised, and are reported in {!t.raising}.
    - Submodules and functors get a generated [struct]; module aliases are
      copied.
    - Recursive modules made only of functions become [module rec M : S = M],
      which the runtime fills in.

    No [module rec] is used otherwise: it needs [CamlinternalMod] at run time,
    which would be inconsistent with mocks of the units it depends on ([Stdlib],
    [Int32], ...). *)

exception Unsupported of string

type t = {
  text : string;  (** The [.ml] text. *)
  raising : string list;
      (** The values bound to [assert false], as [Path : type]. *)
}

val structure : Env.t -> name:string -> Types.signature -> t
(** [structure env ~name sg] implements [sg], the signature of unit [name], in
    [env] (which does not contain [sg] yet). Raises [Unsupported] for classes
    and for recursive modules holding more than functions. *)
