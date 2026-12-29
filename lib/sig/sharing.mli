(** Type sharing printed as aliases.

    Typing an implementation unifies types, and an inferred signature keeps a
    unified node once, shared between the places of a value's type: in
    [val f : ?x:string -> string list -> bool], inferred from [List.mem x xs],
    [?x] and the list's elements are one [string]. A unit that names one of them
    through an abbreviation ([Import.String.t]) names the other so too, which
    printed text loses: the two [string]s of the printed signature share
    nothing. An alias shares them again:
    [val f : ?x:(string as 'a) -> 'a list -> bool]. *)

val signature : Types.signature -> Parsetree.signature -> Parsetree.signature
(** [signature sg psg]: [psg], printed from [sg], with an alias at the first
    occurrence of each node of a value's type that [sg] shares (a type
    constructor, a tuple, an arrow or a package; Printtyp names variables and
    aliases objects and variants itself) and its variable at the others. Values
    in submodules and functor results are annotated too, not those of module
    types. A value whose printed type does not have the shape of its type is
    left as printed. *)
