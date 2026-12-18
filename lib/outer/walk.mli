(** What a unit's typed trees ([.cmt], [.cmti]) say about its use of other
    modules. *)

type t = {
  fingerprint : string list;
      (** Sorted. Every resolved path of a value (with its type at that use;
          [let*] operators included), type constructor, class, module, module
          type, open and rebound exception; every constructor and record field
          used, with the type it belongs to; and the unit's inferred signature.
          Two builds of the unit with the same fingerprint resolve every name to
          the same item at the same type. *)
  used : (string * string) list;
      (** [(type, constructor or field name)] of the constructors and fields the
          unit builds, matches, reads or writes, the type given by its path
          through module aliases ([Mylib__Helper.t], not [Mylib.Helper.t]);
          [("exn", name)] for a rebound exception. *)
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
  aliases : string list;
      (** The imports only named by a module alias, whose interface was not
          loaded ([-no-alias-deps]): [Mylib__A] in [module A = Mylib__A]. *)
}

val read : string -> t
(** [read file] walks an implementation's [.cmt] or an interface's [.cmti]. *)

val union : t -> t -> t
(** [union ml mli]: the facts of a unit's implementation and of its interface;
    the interface's fingerprint lines are prefixed [mli:]. *)

val unqualify : string -> string list -> string list
(** [unqualify m fingerprint]: [fingerprint] with every path rooted at [m]
    rooted where [m] holds it: [m.Bar.x] is read [Bar.x]. For a unit checked
    against mocks that are members of [m], opened. Sorted. *)
