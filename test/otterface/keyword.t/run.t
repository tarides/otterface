A keyword operator such as lsl, used by the unit. Its path prints as
Stdlib.\#lsl once the lexer's keyword table is filled, which the first mock
read back does: the facts of the unit, printed before, must be printed the
same way. The outerface is empty: Stdlib itself is not mocked.

  $ echo 'let f x = x lsl 2 + x asr 1' > kw.ml
  $ otterface -o kw.mlo -- ocamlc -c kw.ml
  $ cat kw.mlo

The first command of a library.

  $ echo 'let g = Kw.f 3 land 1' > other.ml
  $ ocamlc -c kw.ml
  $ otterface -o lib.mlo -- ocamlc -c kw.ml -- ocamlc -c -I . other.ml
  $ cat lib.mlo

A dependency whose items are named by keywords, written as raw identifiers.
The constructor A is used: the unit's facts name its type R.\#match, the
.mlo marks constructors by the Parsetree's name, match.

  $ cat > r.mli <<'EOF'
  > val \#method : int
  > type \#match = A
  > EOF
  $ ocamlc -c r.mli
  $ echo 'let x = R.\#method and y = R.A' > u.ml
  $ otterface -o u.mlo -- ocamlc -c u.ml
  $ cat u.mlo
  module R : sig val \#method : int type \#match =
                                      | A  end
  $ mockerface u.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks u.ml && echo compiles
  compiles
