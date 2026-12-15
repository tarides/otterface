(** Expressions that inhabit a type, for the non-function values of a stub. No
    [Obj.magic]: either a real value of the type is built, or nothing. *)

val failing_function : Env.t -> Types.type_expr -> Parsetree.expression
(** [fun] with the labels of the (expanded) arrows of the type, whose body is
    [assert false]. *)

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
    functions. [None] when no value can be built (type variables, abstract types
    of other modules, GADTs, private or open types, objects), or when the only
    one found allocates mutable state while the type is polymorphic, so that it
    would not generalise. *)

val assert_false : Parsetree.expression
