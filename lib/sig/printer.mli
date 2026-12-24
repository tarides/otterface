(** Print compiled signatures back to source text that recompiles. *)

exception Unprintable of string
(** A compiled signature with no source form: one that refers, after a later
    declaration of the same name hides it, to a class, a class type, a [#c]
    type, a type with a constraint, or a type re-exported with its definition
    ([type u = t = A | B]). *)

val signature : ?path:string -> Env.t -> Types.signature -> string
(** Source text of a signature, as in a [.mli] file. [env] is the environment
    before the signature. Each item is printed in [env] extended with the items
    before it and itself (except a [type nonrec] group, which cannot refer to
    itself), so that re-exports such as [type fpclass = Stdlib.fpclass = ...]
    keep their qualification and later items do not shadow earlier references.
    Top-level module aliases are printed with their raw path ([Stdlib__Arg], not
    [Stdlib.Arg]). An item hidden by a later declaration of the same name but
    still referred to after it is renamed before that declaration by a
    destructive substitution ([type t_0 := t], [module M_0 := M],
    [module type T_0 := T]). [path] prefixes the names in error messages. Raises
    {!Unprintable}. *)

val aliases : ?path:string -> Env.t -> Types.signature -> Types.signature
(** The items of a signature, for a structure implementing it: an item hidden by
    a later declaration of the same name but still referred to after it is
    renamed before that declaration by an alias, a new item ([type t_0 = t],
    [module M_0 = M], [module type T_0 = T]), and the items after it refer to
    the new name. Nested signatures are left as they are. Raises {!Unprintable}
    as {!signature} does, except for a type with a constraint, which an alias
    can rename. *)

val modtype : ?path:string -> Env.t -> Types.module_type -> string
(** Source text of a module type. *)

val path : Env.t -> Path.t -> string
(** Source text of a path. *)

val type_expr : Env.t -> Types.type_expr -> string
(** Source text of a type. *)

val type_exprs : Env.t -> Types.type_expr list -> string list
(** Source text of several types, printed together: a type variable they share
    has the same name in each. *)

val unshadow : Env.t -> Types.signature -> Types.signature
(** When a module of the signature reuses the name of a global unit (as
    [Misc.Stdlib] does), replaces the aliases that global exports
    ([Stdlib.Format]) by their targets ([Stdlib__Format]), which stay reachable
    under the local name. Apply it before {!signature}. *)
