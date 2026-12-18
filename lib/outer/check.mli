(** The reference build, the mocks, and the acceptance check. *)

type mode =
  | Default  (** [Stdlib] and [CamlinternalFormatBasics] stay real. *)
  | Full  (** They are mocked too; the unit is checked with [-nostdlib]. *)

type t

exception Error of string

val create : ?one_unit:bool -> Command.t -> mode -> work:string -> t
(** Compiles the unit as given (its [.mli] first, if any) into [work], with
    [-bin-annot], as far as translation ([-stop-after lambda]), and walks its
    [.cmt] and [.cmti]: the reference. Raises [Error] with the compiler's output
    if it fails.

    With [~one_unit:true] ([--one-mock-unit]), a check compiles the mocks as
    members of one unit, {!Mock_unit.name}, which the unit opens: all but those
    of the standard library, those only [-H] provides and the mocks these
    mention, which stay units of their own. Raises [Error] if the unit is named
    {!Mock_unit.name} or imports it. *)

val library : t list -> work:string -> t
(** [library checks ~work]: the check of a library made of the units of [checks]
    (made by {!create}, whose references it reuses, and with the [one_unit] of
    the first). A check compiles the mocks, then every unit in build order
    against the mocks and the units before it, and compares each unit's
    fingerprint with its reference. The library's units are never mocked. The
    checks must be of different units, with the same compiler. Raises
    [Otterface_sig.Deps.Cycle] when the units import each other in a cycle. *)

val units : t -> string list
(** The units checked, in build order. *)

val used : t -> (string * string) list
(** The {!Walk.used} of every unit. *)

val stdlib_aliases : t -> (string * string) list
(** The module aliases of the real [Stdlib], [("List", "Stdlib__List")]... when
    it stays real ([Default]); empty with [Full]. *)

val whole : t -> Mock.t -> Mock.t
(** [whole t m]: [m] unpruned, from the real [.cmi] it was printed from (not the
    first of that name on the commands' load path, which another command may not
    see). *)

val merge : t -> Mock.t list -> Mock.t list
(** [merge t mocks]: one mock per unit of [mocks], merged ({!Mock.merge}),
    except the units of [t]; sorted by name. Raises [Error] when two mocks of
    one unit come from different interfaces. *)

val complete : t -> outline:(string -> bool) -> Mock.t list -> Mock.t list
(** [complete t ~outline mocks]: [mocks] and the units they mention, until none
    is missing, except the real units of the mode and the units of [t]; an added
    unit for which [outline] holds starts as {!Mock.outline}, any other whole.
*)

val mocks :
  t -> seed:(string -> bool) -> outline:(string -> bool) -> Mock.t list
(** The mocks to start from, for a check of one unit: one per imported
    interface, except the real ones of the mode and the imports without a CRC
    ({!Walk.t.aliases}, which the unit never read), then the units these
    mention, until none is missing. An imported unit for which [seed] holds,
    that the unit does not use as a module expression, and that is not one of
    the compiler's support units ([Camlinternal*], whose values translation
    looks up by name), is seeded ({!Mock.seed}): it keeps the values and
    exceptions the unit names, and the types named by the unit or by what is
    kept. A unit only the mocks mention, for which [outline] holds, starts as
    {!Mock.outline}. *)

type outcome =
  | Passes
  | Mock_fails of string * string
      (** [(unit, why)]: the mock of [unit] does not compile, or the real
          interface does not match it. *)
  | Unit_fails of string
      (** Why the unit does not compile against the mocks, or resolves names
          differently. *)
  | Cycle of string list
      (** With [one_unit]: the mocks name each other in this cycle (the first
          repeated last) through module aliases, which one unit cannot hold. *)

val diagnose : t -> Mock.t list -> outcome
(** A check that says why it fails; not memoized. *)

val order : t -> Mock.t list -> Mock.t list
(** In compilation order. *)

val check : t -> Mock.t list -> bool
(** Compiles the mocks, checks that each real interface matches its mock (only
    for the mocks recompiled), compiles the unit (each unit of a library, in
    build order) against the mocks alone, and compares its {!Walk.fingerprint}
    with the reference's. Memoized. *)

val checks : t -> int
(** The number of checks run (memoized ones excluded). *)

val contract : t -> Mock.t list -> unit
(** Checks that each real interface matches its mock: the mocks demand nothing
    the real interfaces do not provide. With [one_unit], the mocks are compiled
    as separate units, as mockerface compiles them, and must also pass a check
    so. Raises [Error] otherwise (a bug in pruning). *)
