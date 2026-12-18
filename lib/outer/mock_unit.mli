(** The mocks as members of one compilation unit ([--one-mock-unit]): each mock
    [Bar] is a member [module Bar : sig ... end] of {!name}, which a check
    opens. *)

val name : string
(** [Otterface_mocks]. *)

val rewrite :
  (string * Parsetree.signature) list -> (string * Parsetree.signature) list
(** [rewrite members]: each member's signature with every path through a
    top-level alias of another member to a member ([Mylib.Helper.t], where
    member [Mylib] holds [module Helper = Mylib__Helper]) written by its target
    ([Mylib__Helper.t]), as long as one applies. Separate units resolve such a
    path through the alias module only when it is used; in one signature, an
    alias is resolved where it is declared, so a wrapped library's alias module
    must follow its units, which name each other through it. A member that
    declares a submodule of the same name as the member holding the alias is
    left alone. *)

val text :
  (string * Parsetree.signature) list -> string * (int -> string option)
(** [text members]: the [.mli] text of the unit holding [members], in order, and
    the member at each line of it. *)

val member : Types.signature -> string -> Types.signature
(** [member sg name]: the signature of member [name] of the compiled unit's
    signature [sg], each other member it names replaced by the unit of that
    name: [Bar.t] then means the real [Bar.t], as in a separate mock. Raises
    [Not_found]. *)
