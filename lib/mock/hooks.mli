(** Hooks: implementations whose functions a test configures and whose calls
    they record.

    For a unit [Bar], {!generate} gives the text of two modules:
    - the companion [Mockerface_hooks__Bar], which owns Bar's types (an abstract
      type [t] gets [Mock_t of int [@@unboxed]] and [mock_t : int -> t]) and
      holds a hook per function and per value;
    - Bar's implementation, which re-exports the companion's types, exceptions
      and extension constructors, and whose functions record their call and run
      the behaviour their hook was given.

    The hook of a function [f] is a module [F] with a type [call] (a record of
    [seq], the call's number in the program, and the arguments: labelled ones
    under their label, optional ones as options, positional ones as [arg<i>]),
    [set], [returns], [raises], [calls] and [reset]. A function with no
    behaviour raises [Mockerface_runtime.Unconfigured] with its name. When the
    function is polymorphic, [call] is existential ([Call : { ... } -> call]),
    [set] takes a [behaviour] (a record whose [run] field has the function's
    type, quantified), and [returns] exists only when the result type has no
    type variable. The hook of a value [x] is a module [X] with
    [value : ty option ref], initialised with the dummy of {!Dummy} when there
    is one, and read when Bar is initialised: [None] then raises
    [Assert_failure].

    A hook is named after its value, capitalised; while that name is taken (by a
    module of the same signature, by a module a printed path goes through, or by
    an earlier hook), [_] is appended. Operators, names starting with [_],
    polymorphic values, functions with a polymorphic parameter, an argument
    named like a field of [call], a type named like one the hook defines, or a
    type the unit hides (a predefined [option] when the unit defines its own)
    get no hook: they are stubbed as {!Stubs} does, with a warning. Recursive
    modules are stubbed too, in the companion, with a warning, and Bar aliases
    them.

    A functor [Make] lives in the companion, which Bar aliases, with two
    siblings: [Make_types], a functor over the same parameters (unit ones left
    out) holding the result's types and [mock_<name>] functions, and [Make_],
    the hooks, outside the body so that every application shares them. A hook's
    behaviour is a first-class functor over the parameters, of module type
    [BEHAVIOUR], applied again at each call (a function) or application (a
    value), so that its body keeps no state; a call records [seq], [instance]
    (the application's number) and the arguments, existentially when their type
    depends on the functor or on a type variable. A value's hook starts with the
    dummy, if any; with none, applying the functor raises
    [Mockerface_runtime.Unconfigured] unless the hook was set. A parameter's
    module type is declared once, as [Make_param<i>], unless it names an earlier
    parameter. A functor whose result applies its own submodule to a functor,
    with a parameter whose type names both an earlier parameter and a module of
    its result, or that lies inside a functor's result, is stubbed, with a
    warning. A submodule named [Mockerface_runtime] raises {!Stubs.Unsupported}.
*)

type t = {
  companion : string;  (** The companion's [.ml] text. *)
  impl : string;  (** The unit's [.ml] text. *)
  warnings : string list;
      (** The items with no hook, and the values with no dummy. *)
}

val companion_name : string -> string
(** [companion_name "Bar"] is ["Mockerface_hooks__Bar"]. *)

val generate : Env.t -> name:string -> Types.signature -> t
(** [generate env ~name sg] implements [sg], the signature of unit [name], in
    [env] (which does not contain [sg] yet). Raises as {!Stubs.structure}. *)
