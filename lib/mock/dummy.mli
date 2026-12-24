(** Expressions that inhabit a type, for the non-function values of a stub. No
    [Obj.magic]: either a real value of the type is built, or nothing. *)

val failing_function : Env.t -> Types.type_expr -> Parsetree.expression
(** [fun] with the labels of the (expanded) arrows of the type, whose body is
    [assert false]. *)

val polymorphic_parameter : Env.t -> Types.type_expr -> bool
(** Whether the type has a function with a polymorphic parameter
    ([('a. 'a -> 'a) -> int]). A [fun] stub of it type-checks only against the
    declared type, given as an annotation. *)

type value = {
  expr : Parsetree.expression;
  mutable_state : bool;
      (** The value allocates mutable state, so its type is weak until fixed:
          the binding needs the declared type as an annotation, or the weak
          variables can escape the scope of local types. *)
}

val value : Env.t -> Types.type_expr -> value option
(** A value of the type that can stand for a [val] of that type: built from
    constants, constructors, records, tuples, polymorphic variants and failing
    functions; a GADT constructor is used when its result type unifies with the
    type. [None] when no value can be built (type variables, abstract types of
    other modules, GADT constructors that do not fit, private or open types,
    objects, types reached through a functor application such as [F(X).t], whose
    constructors have no source form, constructors and fields whose name no
    longer reaches them in [env], as [M.A] after another [module M], unless a
    type that re-exports them names them, as [A] in [type u = M.t = A | B]), or
    when the only one found allocates mutable state while the type is
    polymorphic, so that it would not generalise. *)

val assert_false : Parsetree.expression
