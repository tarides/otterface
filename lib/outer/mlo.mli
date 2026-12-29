(** The [.mlo] text. *)

val print :
  ?source_names:(string * string) list ->
  used:(string * string) list ->
  Mock.t list ->
  string
(** [print ~used mocks]: one [module X : sig ... end] per mock, in the given
    order. Variant constructors and record fields that no entry of [used] (see
    {!Walk.used}) can be are marked [[@otterface.unused]]: an entry whose path
    names a mock's type is matched by that path, any other by the type's last
    name. The signature of a mock whose interface was written by hand
    ({!Mock.t.supplied}) starts with [[@@@otterface.supplied]]. Empty when
    [mocks] is.

    With [~source_names:opened], the marked mocks are printed under source names
    instead of unit names ({!Names.sources}), [opened] being the aliases of the
    real [Stdlib] ({!Check.stdlib_aliases}). *)
