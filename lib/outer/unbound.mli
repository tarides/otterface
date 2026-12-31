(** Names a candidate leaves unbound, found without compiling it.

    Most candidates of pruning fail because they remove a declaration that a
    kept item, or the unit, still names. Such a candidate is rejected here,
    before any compiler starts. Only a name that no binding the compiler could
    use declares is unbound: every item of an enclosing signature counts, before
    or after the name, and every reading of a module name (a local module, a
    compilation unit, a component of Stdlib). Whatever is not modelled (an
    [include], an [open], a functor, [module type of], a [with module]
    constraint, an abstract module type, a unit whose interface is not at hand)
    may bind the name. A candidate rejected here would fail the check: the
    compiler would not compile it, or the unit would lose a fact of its
    fingerprint. *)

type scope = {
  mocks : (string * Parsetree.signature) list;
      (** The candidate: each mock's unit and signature. *)
  real : (string * Parsetree.signature option) list;
      (** The units that stay real, with their signature when it is at hand (the
          printed [Stdlib]). *)
  opaque_units : string list;
      (** Other units that may be found, whose interface is not at hand: the
          library's own units, which the unit sees compiled. *)
  stdlib : bool;
      (** The mocks open [Stdlib], except those of [Stdlib] and
          [CamlinternalFormatBasics]. *)
}
(** What the mocks are compiled against: [-nostdlib], so that no unit but these
    can be found. *)

val find : scope -> uses:(Walk.space * string list) list -> string option
(** [find scope ~uses]: a name that a mock uses, or that the unit resolves
    ([uses], see {!Walk.t.resolved}), and that no binding declares, described
    for a log ("Parsetree: unbound type Asttypes.loc"); [None] when there is
    none. *)
