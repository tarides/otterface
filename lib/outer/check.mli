(** The reference build, the mocks, and the acceptance check. *)

type mode =
  | Default  (** [Stdlib] and [CamlinternalFormatBasics] stay real. *)
  | Full  (** They are mocked too; the unit is checked with [-nostdlib]. *)

val real_units : mode -> string list
(** The units that stay real in [mode], never mocked. *)

type t

exception Error of string

val create :
  ?interfaces:(string * string) list -> Command.t -> mode -> work:string -> t
(** Compiles the unit as given (its [.mli] first, if any) into [work], with
    [-bin-annot], as far as translation ([-stop-after lambda]), and walks its
    [.cmt] and [.cmti]: the reference. Raises [Error] with the compiler's output
    if it fails. [interfaces] maps units to interfaces written by hand, which
    stand in for the ones printed from their [.cmi] (see {!Mock.load}); a
    library takes those of its first check. *)

val interface : t -> string -> string option
(** [interface t unit]: the interface written by hand for [unit], if any. *)

val by_hand : string -> string
(** [by_hand unit]: a sentence telling how to give [unit]'s interface written by
    hand ([--interface]). *)

val library : t list -> work:string -> t
(** [library checks ~work]: the check of a library made of the units of [checks]
    (made by {!create}, whose references it reuses). A check compiles the mocks,
    then every unit in build order against the mocks and the units before it,
    and compares each unit's fingerprint with its reference. The library's units
    are never mocked. The checks must be of different units, with the same
    compiler. Raises [Otterface_sig.Deps.Cycle] when the units import each other
    in a cycle. *)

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
    see), or from the interface supplied for it. *)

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
    interface, except the real ones of the mode, the imports without a CRC
    ({!Walk.t.aliases}) and those whose interface is not on the load path
    (copied from the imports of an interface read), which the unit never read,
    then the units these mention, until none is missing. An imported unit for
    which [seed] holds, that the unit does not use as a module expression, and
    that is not one of the compiler's support units ([Camlinternal*], whose
    values translation looks up by name), is seeded ({!Mock.seed}): it keeps the
    values and exceptions the unit names, and the types named by the unit or by
    what is kept. A unit only the mocks mention, for which [outline] holds,
    starts as {!Mock.outline}. *)

type outcome =
  | Passes
  | Mock_fails of string * string
      (** [(unit, why)]: the mock of [unit] does not compile, or the real
          interface does not match it. *)
  | Unit_fails of string * string list
      (** Why the unit does not compile against the mocks, or resolves names
          differently, and then the mocked units the paths of the differing
          names start from. *)

val diagnose : ?log:(string -> unit) -> t -> Mock.t list -> outcome
(** A check that says why it fails; not memoized, and never rejected without
    compiling. When the mocks pass although {!Unbound} finds a name they leave
    unbound, the search is wrong: {!check} no longer uses it, and [log] says so;
    with [OTTERFACE_VERIFY_UNBOUND] set, raises [Error]. *)

val order : t -> Mock.t list -> Mock.t list
(** In compilation order. *)

val check : t -> Mock.t list -> bool
(** Fails without compiling when the mocks leave a name unbound ({!Unbound}),
    unless {!diagnose} found that search wrong. Otherwise compiles the mocks,
    checks that each real interface matches its mock (unless its verdict holds
    from the mock's last compilation), compiles the unit (each unit of a
    library, in build order) against the mocks alone, and compares its
    {!Walk.fingerprint} with the reference's. Memoized. With
    [OTTERFACE_VERIFY_UNBOUND] set, a candidate that leaves a name unbound is
    compiled anyway, and raises [Error] if it passes. *)

val checks : t -> int
(** The number of checks run (memoized ones excluded). *)

val rejected : t -> int
(** The number of checks that failed on an unbound name, without compiling (with
    [OTTERFACE_VERIFY_UNBOUND], compiled anyway). *)

val contract : t -> Mock.t list -> unit
(** Checks that each real interface matches its mock: the mocks demand nothing
    the real interfaces do not provide. Raises [Error] otherwise (a bug in
    pruning). *)
