(** The reference build, the mocks, and the acceptance check. *)

type mode =
  | Default  (** [Stdlib] and [CamlinternalFormatBasics] stay real. *)
  | Full  (** They are mocked too; the unit is checked with [-nostdlib]. *)

type t

exception Error of string

val create : Command.t -> mode -> work:string -> t
(** Compiles the unit as given (its [.mli] first, if any) into [work], with
    [-bin-annot], as far as translation ([-stop-after lambda]), and walks its
    [.cmt] and [.cmti]: the reference. Raises [Error] with the compiler's output
    if it fails. *)

val reference : t -> Walk.t

val mocks :
  t -> seed:(string -> bool) -> outline:(string -> bool) -> Mock.t list
(** The mocks to start from: one per imported interface, except the real ones of
    the mode, then the units these mention, until none is missing. An imported
    unit for which [seed] holds, that the unit does not use as a module
    expression, and that is not one of the compiler's support units
    ([Camlinternal*], whose values translation looks up by name), is seeded
    ({!Mock.seed}): it keeps the values and exceptions the unit names, and the
    types named by the unit or by what is kept. A unit only the mocks mention,
    for which [outline] holds, starts as {!Mock.outline}. *)

type outcome =
  | Passes
  | Mock_fails of string * string
      (** [(unit, why)]: the mock of [unit] does not compile, or the real
          interface does not match it. *)
  | Unit_fails of string
      (** Why the unit does not compile against the mocks, or resolves names
          differently. *)

val diagnose : t -> Mock.t list -> outcome
(** A check that says why it fails; not memoized. *)

val order : t -> Mock.t list -> Mock.t list
(** In compilation order. *)

val check : t -> Mock.t list -> bool
(** Compiles the mocks, checks that each real interface matches its mock (only
    for the mocks recompiled), compiles the unit against the mocks alone, and
    compares its {!Walk.fingerprint} with the reference's. Memoized. *)

val checks : t -> int
(** The number of checks run (memoized ones excluded). *)

val contract : t -> Mock.t list -> unit
(** Checks that each real interface matches its mock: the mocks demand nothing
    the real interfaces do not provide. Raises [Error] otherwise (a bug in
    pruning). *)
