The unit's own interface makes demands too: here, Bar.t.

  $ cat > bar.mli <<'EOF'
  > type t = int
  > val make : int -> t
  > val unused : t
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'val n : Bar.t\n' > foo.mli
  $ printf 'let n = Bar.make 3\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Bar : sig type t val make : int -> t end
  $ mockerface foo.mlo -o mocks
  $ mkdir out
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -o out/foo.cmi foo.mli
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -cmi-file out/foo.cmi -o out/foo.cmo foo.ml && echo sound
  sound

The interface is found next to the source, and -cmi-file in the command is
replaced, as dune passes it.

  $ ocamlc -c -I . foo.mli
  $ otterface -- ocamlc -c -I . -cmi-file foo.cmi -o foo.cmo foo.ml
  module Bar : sig type t val make : int -> t end
