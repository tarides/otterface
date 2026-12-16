Seeding drops the values the unit never names; a mock that then no longer
compiles is taken whole. Here Bar's own signature passes its submodule T to
Hashtbl.Make, which needs T.equal and T.hash.

  $ cat > bar.mli <<'EOF'
  > module T : sig
  >   type t = int
  >   val equal : t -> t -> bool
  >   val hash : t -> int
  > end
  > type 'a tbl = 'a Hashtbl.Make(T).t
  > val make : unit -> int tbl
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let t = Bar.make ()\n' > foo.ml
  $ otterface -v -o foo.mlo -- ocamlc -c -I . foo.ml 2>&1 | grep -v -e ' items ' -e 'checks in'
  otterface: taking Bar whole: its seeded or outlined mock fails
  otterface: starting from 8 mocks (seeded, outlined, except Bar)
  $ cat foo.mlo
  module Bar : sig type 'a tbl val make : unit -> int tbl end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound
