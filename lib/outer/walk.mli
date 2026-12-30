(** What a unit's typed trees ([.cmt], [.cmti]) say about its use of other
    modules. *)

(** The kind of a name, and what it must be declared with. *)
type space =
  | Value
  | Type
  | Module_type
  | Class
  | Class_type
  | Constructor of string  (** The path names its type. *)
  | Field of string  (** The path names its record type. *)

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
  resolved : (space * string list) list;
      (** Sorted. The names of other compilation units that the facts of
          {!fingerprint} resolve, as the unit and the components of their path
          ([(Value, ["Stdlib"; "List"; "length"])]), through the unit's own
          module aliases ([module S = Lib.Set]: [S.add] is [Lib.Set.add]), when
          no functor application or inline record is on the path: values, types,
          module types, classes, class types, and the constructors and record
          fields used, with their type, except the constructors of [exn] and of
          the other extensible types. A fact naming such a path can only come
          from a declaration at that path. Modules are not among them: under
          [-no-alias-deps], an alias names a unit that need not exist. *)
}

val read : string -> t
(** [read file] walks an implementation's [.cmt] or an interface's [.cmti]. *)

val union : t -> t -> t
(** [union ml mli]: the facts of a unit's implementation and of its interface;
    the interface's fingerprint lines are prefixed [mli:]. *)
