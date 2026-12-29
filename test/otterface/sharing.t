A dependency without an interface has an inferred signature, in which
typing may have unified two places of a value's type into one node: here
List.mem x xs makes ?x and the list's elements one string. A unit naming
one of them through an abbreviation names the other so too, which printed
text loses unless an alias shares them again. The alias stays in the .mlo
only where the unit observes the sharing.

  $ mkdir lib
  $ printf 'module String = struct type t = string let compare = Stdlib.String.compare end\n' > lib/import.ml
  $ printf 'let f ?(x = "") xs = List.mem x xs\n' > lib/f.ml
  $ (cd lib && ocamlc -c import.ml f.ml)
  $ ocamlc -i lib/f.ml
  val f : ?x:string -> string list -> bool
  $ printf 'let g () =\n  let x = Sys.getenv_opt "X" in\n  F.f ?x (List.sort_uniq Import.String.compare [])\n' > user.ml
  $ otterface -o user.mlo -- ocamlc -c -I lib user.ml
  $ grep 'module F ' user.mlo
  module F : sig val f : ?x:(string as 'a) -> 'a list -> bool end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo sound
  sound

A unit that does not observe the sharing gets no alias.

  $ printf 'let g () = F.f ~x:"a" ["b"]\n' > plain.ml
  $ otterface -- ocamlc -c -I lib plain.ml
  module F : sig val f : ?x:string -> string list -> bool end

Any type can be shared, not only a predefined one: a library's own type,
named through another library's abbreviation, and a tuple.

  $ mkdir own
  $ printf 'type color = Red | Green\n' > own/colors.ml
  $ printf 'module C = struct type t = Colors.color end\n' > own/import.ml
  $ printf 'let f ?(x = Colors.Red) xs = List.mem x xs\n' > own/f.ml
  $ (cd own && ocamlc -c colors.ml import.ml f.ml)
  $ printf 'let g x = F.f ?x ([] : Import.C.t list)\n' > own.ml
  $ otterface -- ocamlc -c -I own own.ml | grep 'module F '
  module F : sig val f : ?x:(Colors.color as 'a) -> 'a list -> bool end

  $ mkdir tuple
  $ printf 'type pair = int * int\n' > tuple/import.ml
  $ printf 'let f ?(x = (0, 0)) xs = List.mem x xs\n' > tuple/f.ml
  $ (cd tuple && ocamlc -c import.ml f.ml)
  $ printf 'let g x = F.f ?x ([] : Import.pair list)\n' > tuple.ml
  $ otterface -- ocamlc -c -I tuple tuple.ml | grep 'module F '
  module F : sig val f : ?x:((int * int) as 'a) -> 'a list -> bool end

A dependency with an interface shares nothing: its .cmi is compiled from
text, with a node for each occurrence.

  $ mkdir withmli
  $ cp lib/import.ml lib/f.ml withmli/
  $ printf 'val f : ?x:string -> string list -> bool\n' > withmli/f.mli
  $ (cd withmli && ocamlc -c import.ml f.mli f.ml)
  $ otterface -- ocamlc -c -I withmli user.ml | grep 'module F '
  module F : sig val f : ?x:string -> string list -> bool end
