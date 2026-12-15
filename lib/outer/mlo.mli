(** The [.mlo] text. *)

val print : used:(string * string) list -> Mock.t list -> string
(** [print ~used mocks]: one [module X : sig ... end] per mock, in the given
    order. Variant constructors and record fields not in [used] (see
    {!Walk.used}) carry [[@otterface.unused]]. *)
