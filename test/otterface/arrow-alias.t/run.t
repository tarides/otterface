An alias that is the result of an arrow keeps its parentheses in the mocks
and in the .mlo.

  $ echo "val f : 'a -> (< m : 'b > as 'b)" > a.mli
  $ ocamlc -c a.mli
  $ echo 'let g = A.f' > b.ml
  $ otterface -o b.mlo -- ocamlc -c b.ml
  $ cat b.mlo
  module A : sig val f : 'a -> ((< m: 'b   >  as 'b)) end
  $ mockerface b.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks b.ml && ocamlc -i -nostdlib -nocwd -I real -I mocks b.ml
  val g : 'a -> (< m : 'b > as 'b)
