Abstracting a type keeps the real variance when a coercion needs it.

  $ cat > bar.mli <<'EOF'
  > type 'a t = 'a list
  > val v : < m : int ; n : int > t
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let w = (Bar.v :> < m : int > Bar.t)\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Bar : sig type +'a t val v : < m: int  ;n: int   >  t end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

Without the coercion, the annotation goes too.

  $ printf 'let w = Bar.v\n' > plain.ml
  $ otterface -- ocamlc -c -I . plain.ml
  module Bar : sig type 'a t val v : < m: int  ;n: int   >  t end
