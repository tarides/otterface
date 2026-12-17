(** Source names for the [.mlo] ([--source-names]): modules named as sources
    name them, not by compilation unit. *)

val alias : Parsetree.signature_item -> (string * string) option
(** [alias item] is [Some (x, u)] when [item] is the module alias to a unit
    [module X = U]. *)

val sources :
  opened:(string * string) list ->
  (string * Parsetree.signature) list ->
  (string * Parsetree.signature) list
(** [sources ~opened units]: the top-level modules that print [units] (the
    mocks, in order, with their signatures) under source names, every path
    keeping its meaning.

    - A unit that a top-level module alias of another unit names
      ([module Helper = Mylib__Helper]) is printed in place of that alias, as
      [module Helper : sig ... end]: the first such alias, unless that would
      make a cycle.
    - A top-level unit that [opened] names ([("List", "Stdlib__List")], the
      aliases of the real [Stdlib], which every unit opens) takes that name,
      unless another top-level module has it.
    - A path to a renamed unit is rewritten to its new path, unless its root is
      bound in the unit's own signature. A path whose new root an enclosing
      signature binds (it is captured) is written [Stdlib.X] when it names a
      Stdlib module and [Stdlib] is not bound there; otherwise the unit is not
      inlined (when the capture is inside an inlined unit) or the target keeps
      its unit name.

    The modules are sorted so that each mentions only earlier ones where
    possible. *)
