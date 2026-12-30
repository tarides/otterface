(** Shrinking the mocks: hierarchical delta debugging, repeated until nothing
    changes (HDD*, Misherghi & Su 2006). *)

val start : ?log:(string -> unit) -> Check.t -> Mock.t list
(** The mocks pruning starts from: seeded and outlined (see {!Check.mocks}),
    except the units whose mock then fails to compile, which are taken whole;
    all are taken whole if the unit fails. Raises [Check.Error] when even the
    unpruned mocks fail the check. *)

val start_merged :
  ?log:(string -> unit) -> Check.t -> Mock.t list -> Mock.t list
(** [start_merged check mocks]: [mocks] (see {!Check.merge}), except those that
    then fail to compile, which are taken whole ({!Check.whole}); all are taken
    whole if the units fail. The units a whole mock mentions are added
    ({!Check.complete}). Raises [Check.Error] when even the unpruned mocks fail
    the check. *)

val run : ?log:(string -> unit) -> Check.t -> Mock.t list -> Mock.t list
(** [run check mocks] shrinks [mocks], which pass [check], until no single
    operation applies: removing a module; removing an item (each declaration of
    a recursive group separately); making a type abstract (with the real
    variance), dropping its manifest, dropping an abstract type's variance or
    injectivity annotations; making a module type abstract; dropping an alias
    that shares a node of a value's type ({!Mock.sharing_aliases}); then the
    same inside submodules and functor results. Functor parameters and module
    type definitions are not entered: they are contravariant or invariant, and
    shrinking them would make the real interface stop matching. Constructors and
    fields are never removed.

    Each pass removes whole modules, then shrinks each module left after the
    modules that use it: its items, the module itself if no item is left, its
    features (everything above but removals), its items again whenever the
    features changed, and its submodules. Passes repeat until one changes
    nothing. *)
