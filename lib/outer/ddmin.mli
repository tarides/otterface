(** Delta debugging (Zeller & Hildebrandt, 2002), for shrinking. *)

val run : test:('a list -> bool) -> 'a list -> 'a list
(** [run ~test xs] is a sublist of [xs], in the same order, for which [test]
    holds, assuming it holds for [xs]. It tries removing everything first, then
    ever smaller chunks; the result is 1-minimal: removing any single element of
    it makes [test] fail. *)
