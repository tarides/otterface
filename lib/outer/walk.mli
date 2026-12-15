(** What a unit's typed tree ([.cmt]) says about its use of other modules. *)

type t = {
  fingerprint : string list;
      (** Sorted. Every resolved path of a value (with its type at that use),
          type constructor, module, module type and open; every constructor and
          record field used, with the type it belongs to; and the unit's
          inferred signature. Two builds of the unit with the same fingerprint
          resolve every name to the same item at the same type. *)
  used : (string * string) list;
      (** [(type name, constructor or field name)] of the constructors and
          fields the unit builds, matches, reads or writes. The type name is the
          last component of its path. *)
  values : string list;  (** The last component of every value path used. *)
  types : string list;
      (** The last component of every type path written in the unit or owning a
          constructor or field it uses. *)
  module_uses : string list;
      (** The compilation units used as a module expression other than an [open]
          ([include Bar], [F(Bar)], [(module Bar)], [module B = Bar]): all their
          values may be needed. *)
  imports : string list;
      (** The interfaces the unit imports, itself excluded. *)
}

val read : string -> t
(** [read cmt] walks an implementation's [.cmt]. *)
